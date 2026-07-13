import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:check_balance/models/ussd_log.dart';
import 'package:check_balance/services/ussd_channel.dart';

// The top-level entry point callback for the background task
@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(UssdTaskHandler());
}

class UssdTaskHandler extends TaskHandler {
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  SendPort? _sendPort;

  @override
  Future<void> onStart(DateTime timestamp, SendPort? sendPort) async {
    _sendPort = sendPort;
    // Listen for connectivity changes
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      results,
    ) {
      _runCheck(_sendPort);
    });

    // Run initial check
    _runCheck(_sendPort);
  }

  @override
  void onRepeatEvent(DateTime timestamp, SendPort? sendPort) {
    _sendPort = sendPort;
    _runCheck(_sendPort);
  }

  @override
  Future<void> onDestroy(DateTime timestamp, SendPort? sendPort) async {
    await _connectivitySubscription?.cancel();
  }

  Future<void> _runCheck(SendPort? sendPort) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      final enabled = prefs.getBool('auto_recovery_enabled') ?? true;
      if (!enabled) return;

      final failedCompletely =
          prefs.getBool('is_recovery_failed_completely') ?? false;
      if (failedCompletely) {
        // Already flagged 3 consecutive failures. Update the service notification text.
        FlutterForegroundTask.updateService(
          notificationTitle: 'Auto-Recovery Alert',
          notificationText:
              'Recovery failed 3 times. Check data plan manually.',
        );
        return;
      }

      // Check OS connectivity status
      final results = await Connectivity().checkConnectivity();
      final isConnectedToNetwork = results.any(
        (res) =>
            res == ConnectivityResult.mobile || res == ConnectivityResult.wifi,
      );

      if (!isConnectedToNetwork) {
        // Device is in airplane mode or disconnected from both mobile and wifi
        FlutterForegroundTask.updateService(
          notificationTitle: 'USSD Connection Monitor',
          notificationText: 'Offline - No Wi-Fi or Cellular network.',
        );
        return;
      }

      // If connected to network, run an active probe check
      final hasInternet = await _hasRealInternet();
      if (hasInternet) {
        // Real internet is working! Update notification and clear flags
        FlutterForegroundTask.updateService(
          notificationTitle: 'USSD Connection Monitor',
          notificationText: 'Online - Internet working correctly.',
        );

        final currentFailures = prefs.getInt('consecutive_failures') ?? 0;
        if (currentFailures > 0) {
          await prefs.setInt('consecutive_failures', 0);
        }
        return;
      }

      // Connected but no internet - Trigger recovery check
      FlutterForegroundTask.updateService(
        notificationTitle: 'USSD Connection Monitor',
        notificationText: 'Connected, but no internet. Recovery checking...',
      );

      await _triggerRecovery(prefs, sendPort);
    } catch (_) {
      // Catch exceptions silently in background task to avoid crashing the service
    }
  }

  Future<bool> _hasRealInternet() async {
    try {
      final response = await http
          .get(Uri.parse('https://connectivitycheck.gstatic.com/generate_204'))
          .timeout(const Duration(seconds: 5));
      return response.statusCode == 204;
    } catch (_) {
      return false;
    }
  }

  Future<void> _triggerRecovery(
    SharedPreferences prefs,
    SendPort? sendPort,
  ) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    // Check if phone call is active
    final isCallActive = await UssdChannel.isPhoneCallActive();
    if (isCallActive) {
      await _appendLog(
        prefs,
        UssdLog(
          timestamp: DateTime.now(),
          ussdCode: '',
          carrierName: 'System',
          success: false,
          message: 'Recovery skipped: active phone call in progress.',
        ),
      );
      return;
    }

    // Cooldown constraint
    final lastAttempt = prefs.getInt('last_attempt_timestamp') ?? 0;
    final cooldownMins = prefs.getInt('cooldown_minutes') ?? 5;
    if (nowMs - lastAttempt < cooldownMins * 60 * 1000) {
      return;
    }

    // Hourly attempts limit constraint
    final hourlyStr = prefs.getString('hourly_attempts') ?? '[]';
    List<int> hourlyTimestamps = List<int>.from(jsonDecode(hourlyStr));
    final oneHourAgo = nowMs - (60 * 60 * 1000);
    hourlyTimestamps = hourlyTimestamps.where((ts) => ts > oneHourAgo).toList();

    if (hourlyTimestamps.length >= 3) {
      return;
    }

    // Fetch config and run USSD dial
    final selectedSubId = prefs.getInt('selected_subscription_id') ?? -1;
    final ussdCode = prefs.getString('ussd_code') ?? '*804#';

    String carrier = 'Unknown';
    int? finalSubId;

    final subs = await UssdChannel.getActiveSubscriptions();
    if (selectedSubId == -1) {
      // Pick default data subscription
      final defaultSub = subs.firstWhere(
        (s) => s['isDefaultData'] == true,
        orElse: () => <String, dynamic>{},
      );
      if (defaultSub.isNotEmpty) {
        carrier = defaultSub['carrierName'] ?? 'Unknown';
        finalSubId = defaultSub['subscriptionId'];
      } else if (subs.isNotEmpty) {
        carrier = subs.first['carrierName'] ?? 'Unknown';
        finalSubId = subs.first['subscriptionId'];
      }
    } else {
      final configuredSub = subs.firstWhere(
        (s) => s['subscriptionId'] == selectedSubId,
        orElse: () => <String, dynamic>{},
      );
      if (configuredSub.isNotEmpty) {
        carrier = configuredSub['carrierName'] ?? 'Unknown';
        finalSubId = selectedSubId;
      }
    }

    final useNormalCall = prefs.getBool('use_normal_call') ?? false;

    // Call platform method channel
    final result = await UssdChannel.sendUssd(
      ussdCode,
      subscriptionId: finalSubId,
      useNormalCall: useNormalCall,
    );
    final success = result['success'] ?? false;
    final responseMsg = result['message'] ?? 'Unknown response';

    // Log the event
    final log = UssdLog(
      timestamp: DateTime.now(),
      ussdCode: ussdCode,
      subscriptionId: finalSubId,
      carrierName: carrier,
      success: success,
      message: responseMsg,
    );
    await _appendLog(prefs, log);

    // Save attempt timestamps
    hourlyTimestamps.add(nowMs);
    await prefs.setString('hourly_attempts', jsonEncode(hourlyTimestamps));
    await prefs.setInt('last_attempt_timestamp', nowMs);

    // Handle consecutive failure count
    int consecutiveFailures = prefs.getInt('consecutive_failures') ?? 0;
    if (!success) {
      consecutiveFailures++;
      await prefs.setInt('consecutive_failures', consecutiveFailures);
      if (consecutiveFailures >= 3) {
        await prefs.setBool('is_recovery_failed_completely', true);
        FlutterForegroundTask.updateService(
          notificationTitle: 'Auto-Recovery Alert',
          notificationText:
              'Recovery failed 3 times. Check data plan manually.',
        );
      }
    } else {
      await prefs.setInt('consecutive_failures', 0);
    }

    // Notify main application ui via port send
    sendPort?.send({
      'type': 'recovery_attempt',
      'success': success,
      'message': responseMsg,
      'timestamp': nowMs,
      'carrier': carrier,
    });
  }

  Future<void> _appendLog(SharedPreferences prefs, UssdLog log) async {
    final logsStr = prefs.getString('logs') ?? '[]';
    final List<dynamic> jsonList = jsonDecode(logsStr);
    jsonList.insert(0, log.toJson());
    if (jsonList.length > 50) {
      jsonList.removeRange(50, jsonList.length);
    }
    await prefs.setString('logs', jsonEncode(jsonList));
  }
}

class UssdService {
  static Future<void> initService() async {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'ussd_recovery_channel',
        channelName: 'Auto-USSD Connection Monitor',
        channelDescription:
            'Monitors internet connectivity and performs USSD recovery.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        interval: 30000, // Check every 30 seconds
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  static Future<bool> startService() async {
    if (await FlutterForegroundTask.isRunningService) {
      return true;
    }

    final result = await FlutterForegroundTask.startService(
      notificationTitle: 'USSD Connection Monitor',
      notificationText: 'Monitoring internet connectivity...',
      callback: startCallback,
      notificationIcon: const NotificationIconData(
        resType: ResourceType.mipmap,
        resPrefix: ResourcePrefix.ic,
        name: 'launcher',
      ),
    );
    return result.success;
  }

  static Future<bool> stopService() async {
    if (await FlutterForegroundTask.isRunningService) {
      final result = await FlutterForegroundTask.stopService();
      return result.success;
    }
    return true;
  }

  static Future<bool> isServiceRunning() async {
    return await FlutterForegroundTask.isRunningService;
  }

  static Future<List<UssdLog>> getLogs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final logsStr = prefs.getString('logs') ?? '[]';
    final List<dynamic> jsonList = jsonDecode(logsStr);
    return jsonList
        .map((item) => UssdLog.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  static Future<void> clearLogs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('logs', '[]');
  }

  static Future<void> resetFailureState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('consecutive_failures', 0);
    await prefs.setBool('is_recovery_failed_completely', false);
    // Force immediate notification update
    if (await isServiceRunning()) {
      FlutterForegroundTask.updateService(
        notificationTitle: 'USSD Connection Monitor',
        notificationText: 'Monitoring internet connectivity...',
      );
    }
  }

  static Future<Map<String, dynamic>> performManualTrigger() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final selectedSubId = prefs.getInt('selected_subscription_id') ?? -1;
    final ussdCode = prefs.getString('ussd_code') ?? '*804#';

    String carrier = 'Unknown';
    int? finalSubId;

    final subs = await UssdChannel.getActiveSubscriptions();
    if (selectedSubId == -1) {
      final defaultSub = subs.firstWhere(
        (s) => s['isDefaultData'] == true,
        orElse: () => <String, dynamic>{},
      );
      if (defaultSub.isNotEmpty) {
        carrier = defaultSub['carrierName'] ?? 'Unknown';
        finalSubId = defaultSub['subscriptionId'];
      } else if (subs.isNotEmpty) {
        carrier = subs.first['carrierName'] ?? 'Unknown';
        finalSubId = subs.first['subscriptionId'];
      }
    } else {
      final configuredSub = subs.firstWhere(
        (s) => s['subscriptionId'] == selectedSubId,
        orElse: () => <String, dynamic>{},
      );
      if (configuredSub.isNotEmpty) {
        carrier = configuredSub['carrierName'] ?? 'Unknown';
        finalSubId = selectedSubId;
      }
    }

    final useNormalCall = prefs.getBool('use_normal_call') ?? false;

    final result = await UssdChannel.sendUssd(
      ussdCode,
      subscriptionId: finalSubId,
      useNormalCall: useNormalCall,
    );
    final success = result['success'] ?? false;
    final responseMsg = result['message'] ?? 'Unknown response';

    final log = UssdLog(
      timestamp: DateTime.now(),
      ussdCode: ussdCode,
      subscriptionId: finalSubId,
      carrierName: carrier,
      success: success,
      message: responseMsg,
    );

    // Save to logs
    final logsStr = prefs.getString('logs') ?? '[]';
    final List<dynamic> jsonList = jsonDecode(logsStr);
    jsonList.insert(0, log.toJson());
    if (jsonList.length > 50) {
      jsonList.removeRange(50, jsonList.length);
    }
    await prefs.setString('logs', jsonEncode(jsonList));

    if (success) {
      await prefs.setInt('consecutive_failures', 0);
      await prefs.setBool('is_recovery_failed_completely', false);
    }

    return {'success': success, 'message': responseMsg};
  }
}
