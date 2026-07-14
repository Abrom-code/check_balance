import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:ui';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:check_balance/models/ussd_log.dart';
import 'package:check_balance/services/ussd_channel.dart';

@pragma('vm:entry-point')
void startCallback() {
  DartPluginRegistrant.ensureInitialized();
  FlutterForegroundTask.setTaskHandler(UssdTaskHandler());
}

class UssdTaskHandler extends TaskHandler {
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _wasOnline = true;

  @override
  void onStart(DateTime timestamp, SendPort? sendPort) {
    _connectivitySubscription =
        Connectivity().onConnectivityChanged.listen((_) => _runCheck());
    _runCheck();
  }

  @override
  void onRepeatEvent(DateTime timestamp, SendPort? sendPort) {
    _runCheck();
  }

  @override
  void onDestroy(DateTime timestamp, SendPort? sendPort) {
    _connectivitySubscription?.cancel();
  }

  Future<void> _runCheck() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      if (!(prefs.getBool('auto_recovery_enabled') ?? true)) return;

      if (prefs.getBool('is_recovery_failed_completely') ?? false) {
        FlutterForegroundTask.updateService(
          notificationTitle: 'Auto-Recovery Alert',
          notificationText: 'Recovery failed 3 times. Check data plan manually.',
        );
        return;
      }

      final results = await Connectivity().checkConnectivity();
      final isConnected = results.any(
        (r) => r == ConnectivityResult.mobile || r == ConnectivityResult.wifi,
      );

      if (!isConnected) {
        _wasOnline = false;
        FlutterForegroundTask.updateService(
          notificationTitle: 'USSD Connection Monitor',
          notificationText: 'Offline - No Wi-Fi or Cellular network.',
        );
        return;
      }

      final hasInternet = await _hasRealInternet();
      if (hasInternet) {
        _wasOnline = true;
        FlutterForegroundTask.updateService(
          notificationTitle: 'USSD Connection Monitor',
          notificationText: 'Online - Internet working correctly.',
        );
        final failures = prefs.getInt('consecutive_failures') ?? 0;
        if (failures > 0) await prefs.setInt('consecutive_failures', 0);
        return;
      }

      FlutterForegroundTask.updateService(
        notificationTitle: 'USSD Connection Monitor',
        notificationText: 'Connected, but no internet. Recovering...',
      );

      // First moment we detect loss — bypass cooldown
      if (_wasOnline) {
        await prefs.setInt('last_attempt_timestamp', 0);
      }
      _wasOnline = false;

      await _triggerRecovery(prefs);
    } catch (_) {}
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

  Future<void> _triggerRecovery(SharedPreferences prefs) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    final lastAttempt = prefs.getInt('last_attempt_timestamp') ?? 0;
    final cooldownSecs = prefs.getInt('cooldown_seconds') ?? 15;
    if (nowMs - lastAttempt < cooldownSecs * 1000) return;

    final selectedSubId = prefs.getInt('selected_subscription_id') ?? -1;
    final ussdCode = prefs.getString('ussd_code') ?? '*804#';

    // Stamp immediately to prevent double-triggering
    await prefs.setInt('last_attempt_timestamp', nowMs);

    final useNormalCall = prefs.getBool('use_normal_call') ?? false;

    String carrier = 'Unknown';
    int? finalSubId;
    try {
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
    } catch (_) {}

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

    final logsStr = prefs.getString('logs') ?? '[]';
    final List<dynamic> jsonList = jsonDecode(logsStr);
    jsonList.insert(0, log.toJson());
    if (jsonList.length > 50) jsonList.removeRange(50, jsonList.length);
    await prefs.setString('logs', jsonEncode(jsonList));

    int failures = prefs.getInt('consecutive_failures') ?? 0;
    if (success) {
      await prefs.setInt('consecutive_failures', 0);
      await prefs.setBool('is_recovery_failed_completely', false);
    } else {
      failures++;
      await prefs.setInt('consecutive_failures', failures);
      if (failures >= 3) {
        await prefs.setBool('is_recovery_failed_completely', true);
        FlutterForegroundTask.updateService(
          notificationTitle: 'Auto-Recovery Alert',
          notificationText: 'Recovery failed 3 times. Check data plan manually.',
        );
      }
    }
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
        interval: 5000,
        autoRunOnBoot: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  static Future<bool> startService() async {
    if (await FlutterForegroundTask.isRunningService) return true;
    final result = await FlutterForegroundTask.startService(
      notificationTitle: 'USSD Connection Monitor',
      notificationText: 'Monitoring internet connectivity...',
      callback: startCallback,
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
    return FlutterForegroundTask.isRunningService;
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

    final logsStr = prefs.getString('logs') ?? '[]';
    final List<dynamic> jsonList = jsonDecode(logsStr);
    jsonList.insert(0, log.toJson());
    if (jsonList.length > 50) jsonList.removeRange(50, jsonList.length);
    await prefs.setString('logs', jsonEncode(jsonList));

    if (success) {
      await prefs.setInt('consecutive_failures', 0);
      await prefs.setBool('is_recovery_failed_completely', false);
    }

    return {'success': success, 'message': responseMsg};
  }
}
