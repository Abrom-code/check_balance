import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:check_balance/models/ussd_log.dart';
import 'package:check_balance/screens/status_screen.dart';
import 'package:check_balance/screens/history_screen.dart';
import 'package:check_balance/screens/settings_screen.dart';
import 'package:check_balance/services/ussd_channel.dart';
import 'package:check_balance/services/ussd_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF0F1322),
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  await UssdService.initService();

  runApp(const MyApp());
}class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Auto-USSD Data Recovery',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0A0D1A),
        colorScheme: const ColorScheme.dark(
          primary: Colors.cyanAccent,
          onPrimary: Colors.black,
          secondary: Color(0xFF7C4DFF),
          surface: Color(0xFF141A2E),
          error: Colors.redAccent,
        ),
        fontFamily: 'Roboto',
      ),
      home: const MainLayout(),
    );
  }
}

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  int _currentIndex = 0;
  bool _phonePermissionDenied = false;
  StreamSubscription? _receivePortSubscription;

  final List<Widget> _screens = const [
    StatusScreen(),
    HistoryScreen(),
    SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    // Re-register the receive port every time the app starts so the running
    // background task's SendPort always points to this fresh listener.
    // receivePort getter calls _registerPort() which removes the old mapping
    // and creates a new one — the task will find it via IsolateNameServer.
    _receivePortSubscription =
        FlutterForegroundTask.receivePort?.listen(_onTaskData);
    _checkPermissionsFlow();
  }

  @override
  void dispose() {
    _receivePortSubscription?.cancel();
    super.dispose();
  }

  // Called when background task sends data via sendPort.send({...})
  void _onTaskData(dynamic data) {
    if (data is! Map) return;
    final map = Map<String, dynamic>.from(data);
    if (map['type'] == 'dial_ussd') {
      _handleDialUssd(
        code: map['code'] as String? ?? '*804#',
        subscriptionId: map['subscriptionId'] as int?,
      );
    }
  }

  Future<void> _handleDialUssd({
    required String code,
    required int? subscriptionId,
  }) async {
    // Platform channel calls only work on the main isolate
    final result = await UssdChannel.sendUssd(code, subscriptionId: subscriptionId);
    final success = result['success'] as bool? ?? false;
    final message = result['message'] as String? ?? 'Unknown response';

    String carrier = 'Unknown';
    try {
      final subs = await UssdChannel.getActiveSubscriptions();
      if (subscriptionId != null) {
        final match = subs.firstWhere(
          (s) => s['subscriptionId'] == subscriptionId,
          orElse: () => <String, dynamic>{},
        );
        if (match.isNotEmpty) carrier = match['carrierName'] ?? 'Unknown';
      } else if (subs.isNotEmpty) {
        final def = subs.firstWhere(
          (s) => s['isDefaultData'] == true,
          orElse: () => subs.first,
        );
        carrier = def['carrierName'] ?? 'Unknown';
      }
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    final log = UssdLog(
      timestamp: DateTime.now(),
      ussdCode: code,
      subscriptionId: subscriptionId,
      carrierName: carrier,
      success: success,
      message: message,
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

  Future<void> _checkPermissionsFlow() async {
    var phoneStatus = await Permission.phone.status;
    if (!phoneStatus.isGranted) {
      phoneStatus = await Permission.phone.request();
    }

    if (mounted) {
      setState(() => _phonePermissionDenied = !phoneStatus.isGranted);
    }

    var notificationStatus = await Permission.notification.status;
    if (!notificationStatus.isGranted) {
      await Permission.notification.request();
    }

    final isIgnoringBattery =
        await FlutterForegroundTask.isIgnoringBatteryOptimizations;
    if (!isIgnoringBattery && mounted) {
      _showBatteryOptimizationDialog();
    }

    if (phoneStatus.isGranted) {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool('auto_recovery_enabled') ?? true;
      if (enabled) await UssdService.startService();
    }
  }

  Future<void> _showBatteryOptimizationDialog() async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF141A2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.battery_alert, color: Colors.cyanAccent),
            SizedBox(width: 12),
            Text('Battery Optimization',
                style: TextStyle(color: Colors.white)),
          ],
        ),
        content: const Text(
          'To ensure connection monitoring remains active in the background, '
          'you must disable battery optimizations for this app.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Later', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              await FlutterForegroundTask.requestIgnoreBatteryOptimization();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.cyan,
              foregroundColor: Colors.black,
            ),
            child: const Text('Exempt App'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return WithForegroundTask(
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0A0D1A), Color(0xFF0F1322)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                if (_phonePermissionDenied)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    color: Colors.redAccent.withValues(alpha: 0.9),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded,
                            color: Colors.white, size: 24),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Phone permission is required to trigger USSD recovery code dialing. Auto-recovery is disabled.',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w500),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            final status = await Permission.phone.request();
                            if (status.isGranted) {
                              setState(() => _phonePermissionDenied = false);
                              await UssdService.startService();
                            }
                          },
                          child: const Text(
                            'GRANT',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: _screens[_currentIndex],
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0F1322),
            border: Border(
              top: BorderSide(
                  color: Colors.white.withValues(alpha: 0.04), width: 1),
            ),
          ),
          child: BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: (index) => setState(() => _currentIndex = index),
            backgroundColor: Colors.transparent,
            elevation: 0,
            selectedItemColor: Colors.cyanAccent,
            unselectedItemColor: Colors.grey,
            selectedFontSize: 12,
            unselectedFontSize: 12,
            type: BottomNavigationBarType.fixed,
            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.dashboard_outlined),
                activeIcon:
                    Icon(Icons.dashboard, color: Colors.cyanAccent),
                label: 'Status',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.history_outlined),
                activeIcon:
                    Icon(Icons.history, color: Colors.cyanAccent),
                label: 'History',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.settings_outlined),
                activeIcon:
                    Icon(Icons.settings, color: Colors.cyanAccent),
                label: 'Settings',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
