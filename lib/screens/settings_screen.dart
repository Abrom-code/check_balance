import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:check_balance/services/ussd_channel.dart';
import 'package:check_balance/services/ussd_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _ussdController = TextEditingController();
  final _cooldownController = TextEditingController();

  bool _isAutoRecoveryEnabled = true;
  int _selectedSimId = -1; // -1 means Default Data SIM
  List<Map<String, dynamic>> _activeSubscriptions = [];

  bool _isBatteryOptimizing = true;
  bool _phonePermissionGranted = false;
  bool _notificationPermissionGranted = false;
  bool _useNormalCall = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _checkSystemStatus();
  }

  @override
  void dispose() {
    _ussdController.dispose();
    _cooldownController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      final activeSubscriptions = await UssdChannel.getActiveSubscriptions();

      if (mounted) {
        setState(() {
          _isAutoRecoveryEnabled = prefs.getBool('auto_recovery_enabled') ?? true;
          _selectedSimId = prefs.getInt('selected_subscription_id') ?? -1;
          _ussdController.text = prefs.getString('ussd_code') ?? '*804#';
          _cooldownController.text = (prefs.getInt('cooldown_seconds') ?? 15).toString();
          _activeSubscriptions = activeSubscriptions;
          _useNormalCall = prefs.getBool('use_normal_call') ?? false;
        });
      }
    } catch (_) {}
  }

  Future<void> _checkSystemStatus() async {
    try {
      final isIgnoringBattery = await FlutterForegroundTask.isIgnoringBatteryOptimizations;
      final phoneStatus = await Permission.phone.status;
      final notificationStatus = await Permission.notification.status;

      if (mounted) {
        setState(() {
          _isBatteryOptimizing = !isIgnoringBattery;
          _phonePermissionGranted = phoneStatus.isGranted;
          _notificationPermissionGranted = notificationStatus.isGranted;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('auto_recovery_enabled', _isAutoRecoveryEnabled);
      await prefs.setInt('selected_subscription_id', _selectedSimId);
      await prefs.setString('ussd_code', _ussdController.text.trim());
      await prefs.setBool('use_normal_call', _useNormalCall);

      final cooldownValue = int.tryParse(_cooldownController.text.trim()) ?? 15;
      await prefs.setInt('cooldown_seconds', cooldownValue);

      // Force background service reload if it's currently running
      final isRunning = await UssdService.isServiceRunning();
      if (isRunning) {
        // Restarting service to load new task config options (interval etc.) if cooldown changed
        await UssdService.stopService();
        await UssdService.startService();
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Settings saved successfully!'),
            backgroundColor: Colors.teal,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save settings: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _requestPhonePermission() async {
    final status = await Permission.phone.request();
    setState(() {
      _phonePermissionGranted = status.isGranted;
    });
    _checkSystemStatus();
  }

  Future<void> _requestNotificationPermission() async {
    final status = await Permission.notification.request();
    setState(() {
      _notificationPermissionGranted = status.isGranted;
    });
    _checkSystemStatus();
  }

  Future<void> _requestIgnoreBattery() async {
    // Show a dialog explaining battery whitelist requirement
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF141A2E),
        title: const Text('Battery Optimization', style: TextStyle(color: Colors.white)),
        content: const Text(
          'To ensure connectivity checks run uninterrupted in the background, '
          'you must exclude this app from system battery optimization.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              await FlutterForegroundTask.requestIgnoreBatteryOptimization();
              _checkSystemStatus();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.cyan),
            child: const Text('Open Settings', style: TextStyle(color: Colors.black)),
          ),
        ],
      ),
    );
    _checkSystemStatus();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Configuration',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 24),

            // Toggle Panel
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: 0.05), width: 1),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Auto-Recovery Action',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Automatically trigger recovery USSD',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                  Switch(
                    value: _isAutoRecoveryEnabled,
                    onChanged: (val) {
                      setState(() {
                        _isAutoRecoveryEnabled = val;
                      });
                    },
                    activeThumbColor: Colors.cyanAccent,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // USSD Mode Toggle Panel
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: 0.05), width: 1),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Dial via Normal Voice Call',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Forces dialing via normal call',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _useNormalCall,
                    onChanged: (val) {
                      setState(() {
                        _useNormalCall = val;
                      });
                    },
                    activeThumbColor: Colors.cyanAccent,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Form Inputs Panel
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white.withValues(alpha: 0.05), width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // USSD Code Field
                  const Text('USSD Dial Target', style: TextStyle(color: Colors.grey, fontSize: 13)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _ussdController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'e.g. *804#',
                      filled: true,
                      fillColor: Colors.black12,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.white10),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.white10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Cooldown Field
                  const Text('Cooldown Interval (seconds)', style: TextStyle(color: Colors.grey, fontSize: 13)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _cooldownController,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'e.g. 15',
                      filled: true,
                      fillColor: Colors.black12,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.white10),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.white10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Subscription SIM slot Selector
                  const Text('Preferred Recovery SIM Slot', style: TextStyle(color: Colors.grey, fontSize: 13)),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.black12,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _selectedSimId,
                        dropdownColor: const Color(0xFF141A2E),
                        style: const TextStyle(color: Colors.white),
                        isExpanded: true,
                        items: [
                          const DropdownMenuItem<int>(
                            value: -1,
                            child: Text('Auto (Default Data SIM)'),
                          ),
                          ..._activeSubscriptions.map((sub) {
                            return DropdownMenuItem<int>(
                              value: sub['subscriptionId'] as int,
                              child: Text('Slot ${sub['simSlotIndex'] + 1}: ${sub['displayName']} (${sub['carrierName']})'),
                            );
                          }),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _selectedSimId = val;
                            });
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Save Action
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _saveSettings,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.cyan,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('Save Configuration', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // System Permissions Panel
            const Text(
              'Required Authorizations',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.02),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white.withValues(alpha: 0.04), width: 1),
              ),
              child: Column(
                children: [
                  // Phone Permission Status
                  _buildPermissionTile(
                    icon: Icons.phone_android,
                    title: 'Phone Permissions',
                    description: 'Required to dial carrier USSD codes & inspect phone calls.',
                    granted: _phonePermissionGranted,
                    onRequest: _requestPhonePermission,
                  ),
                  const Divider(color: Colors.white10, height: 24),

                  // Notification Permission Status
                  _buildPermissionTile(
                    icon: Icons.notifications_active,
                    title: 'Notification Alert',
                    description: 'Allows background status updates & failure notifications.',
                    granted: _notificationPermissionGranted,
                    onRequest: _requestNotificationPermission,
                  ),
                  const Divider(color: Colors.white10, height: 24),

                  // Battery Optimization Exemption
                  _buildPermissionTile(
                    icon: Icons.battery_alert,
                    title: 'Battery Whitelist',
                    description: 'Prevents system from shutting down the monitor service.',
                    granted: !_isBatteryOptimizing,
                    onRequest: _requestIgnoreBattery,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionTile({
    required IconData icon,
    required String title,
    required String description,
    required bool granted,
    required VoidCallback onRequest,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: granted ? Colors.tealAccent : Colors.grey, size: 24),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.white),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.6)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        TextButton(
          onPressed: granted ? null : onRequest,
          style: TextButton.styleFrom(
            foregroundColor: Colors.cyanAccent,
            disabledForegroundColor: Colors.tealAccent,
          ),
          child: Text(granted ? 'AUTHORIZED' : 'GRANT'),
        ),
      ],
    );
  }
}
