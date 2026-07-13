import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:check_balance/models/ussd_log.dart';
import 'package:check_balance/services/ussd_service.dart';
import 'package:check_balance/services/ussd_channel.dart';
import 'package:http/http.dart' as http;

class StatusScreen extends StatefulWidget {
  const StatusScreen({super.key});

  @override
  State<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends State<StatusScreen> with SingleTickerProviderStateMixin {
  bool _isServiceRunning = false;
  List<ConnectivityResult> _connectivityResults = [ConnectivityResult.none];
  bool _hasInternet = false;
  bool _checkingInternet = false;
  UssdLog? _lastAttempt;
  bool _isCallActive = false;
  bool _isManualTriggering = false;
  String _selectedSimInfo = 'Detecting SIM...';
  int _consecutiveFailures = 0;
  bool _failedCompletely = false;

  late AnimationController _pulseController;
  late StreamSubscription<List<ConnectivityResult>> _connectivitySubscription;
  Timer? _statusTimer;

  @override
  void initState() {
    super.initState();
    // Pulse animation for status indicator glow
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    // Initial checks
    _checkServiceStatus();
    _loadStateData();
    _checkInternetConnection();
    _checkActiveCall();

    // Listen for connectivity changes
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((results) {
      if (mounted) {
        setState(() {
          _connectivityResults = results;
        });
        _checkInternetConnection();
      }
    });

    // Periodic poll for updates from the background task writes
    _statusTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (mounted) {
        _checkServiceStatus();
        _loadStateData();
        _checkActiveCall();
      }
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _connectivitySubscription.cancel();
    _statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkServiceStatus() async {
    final running = await UssdService.isServiceRunning();
    if (mounted && running != _isServiceRunning) {
      setState(() {
        _isServiceRunning = running;
      });
    }
  }

  Future<void> _checkActiveCall() async {
    final active = await UssdChannel.isPhoneCallActive();
    if (mounted && active != _isCallActive) {
      setState(() {
        _isCallActive = active;
      });
    }
  }

  Future<void> _loadStateData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      final logs = await UssdService.getLogs();
      final lastUssd = logs.isNotEmpty ? logs.first : null;

      final failures = prefs.getInt('consecutive_failures') ?? 0;
      final failedMax = prefs.getBool('is_recovery_failed_completely') ?? false;

      // Identify SIM being used
      final selectedSubId = prefs.getInt('selected_subscription_id') ?? -1;
      final subs = await UssdChannel.getActiveSubscriptions();

      String simText = 'No Active SIM Detected';
      if (subs.isNotEmpty) {
        if (selectedSubId == -1) {
          final defaultSub = subs.firstWhere((s) => s['isDefaultData'] == true, orElse: () => <String, dynamic>{});
          if (defaultSub.isNotEmpty) {
            simText = 'Default Data SIM: ${defaultSub['carrierName']} (Slot ${defaultSub['simSlotIndex'] + 1})';
          } else {
            simText = 'SIM 1: ${subs.first['carrierName']} (Slot ${subs.first['simSlotIndex'] + 1})';
          }
        } else {
          final configuredSub = subs.firstWhere((s) => s['subscriptionId'] == selectedSubId, orElse: () => <String, dynamic>{});
          if (configuredSub.isNotEmpty) {
            simText = '${configuredSub['carrierName']} (Slot ${configuredSub['simSlotIndex'] + 1})';
          } else {
            simText = 'Configured SIM Missing';
          }
        }
      }

      if (mounted) {
        setState(() {
          _lastAttempt = lastUssd;
          _consecutiveFailures = failures;
          _failedCompletely = failedMax;
          _selectedSimInfo = simText;
        });
      }
    } catch (_) {}
  }

  Future<void> _checkInternetConnection() async {
    if (mounted) {
      setState(() {
        _checkingInternet = true;
      });
    }

    bool hasInternet = false;
    try {
      final response = await http
          .get(Uri.parse('https://connectivitycheck.gstatic.com/generate_204'))
          .timeout(const Duration(seconds: 4));
      hasInternet = response.statusCode == 204;
    } catch (_) {
      hasInternet = false;
    }

    if (mounted) {
      setState(() {
        _hasInternet = hasInternet;
        _checkingInternet = false;
      });
    }
  }

  Future<void> _toggleService(bool value) async {
    if (value) {
      final started = await UssdService.startService();
      if (started) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('auto_recovery_enabled', true);
      }
    } else {
      await UssdService.stopService();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('auto_recovery_enabled', false);
    }
    _checkServiceStatus();
  }

  Future<void> _triggerManualRecovery() async {
    final prefs = await SharedPreferences.getInstance();
    final ussdCode = prefs.getString('ussd_code') ?? '*804#';
    final targetSIM = _selectedSimInfo;

    setState(() {
      _isManualTriggering = true;
    });

    bool hasStarted = false;
    String status = 'Dialing...';
    bool isCallRunning = true;
    String resultMsg = '';
    bool success = false;

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: const Color(0xFF141A2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            if (!hasStarted) {
              hasStarted = true;
              UssdService.performManualTrigger().then((res) {
                if (mounted) {
                  setModalState(() {
                    isCallRunning = false;
                    success = res['success'] ?? false;
                    resultMsg = res['message'] ?? 'Unknown response';
                    status = success ? 'Completed' : 'Failed';
                  });
                  _loadStateData();
                  _checkInternetConnection();
                }
              }).catchError((err) {
                if (mounted) {
                  setModalState(() {
                    isCallRunning = false;
                    success = false;
                    resultMsg = err.toString();
                    status = 'Error';
                  });
                  _loadStateData();
                  _checkInternetConnection();
                }
              });
            }

            return Container(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Drag Handle
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 24),
                  
                  // Pulse Status Indicator
                  if (isCallRunning)
                    const Center(
                      child: SizedBox(
                        width: 60,
                        height: 60,
                        child: CircularProgressIndicator(
                          strokeWidth: 4,
                          valueColor: AlwaysStoppedAnimation<Color>(Colors.cyanAccent),
                        ),
                      ),
                    )
                  else
                    Icon(
                      status == 'Completed'
                          ? Icons.check_circle
                          : (status == 'Call Ended' ? Icons.info_outline : Icons.error_outline),
                      color: status == 'Completed'
                          ? Colors.tealAccent
                          : (status == 'Call Ended' ? Colors.orangeAccent : Colors.redAccent),
                      size: 64,
                    ),
                  const SizedBox(height: 20),

                  // Call Metadata Details
                  Text(
                    isCallRunning ? 'USSD Session Active' : 'Session $status',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Dialing $ussdCode via $targetSIM',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.white.withValues(alpha: 0.6),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),

                  // Response Details
                  if (!isCallRunning && resultMsg.isNotEmpty) ...[
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Response / Status Details:',
                        style: TextStyle(color: Colors.grey, fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 120),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.black38,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: SingleChildScrollView(
                        child: Text(
                          resultMsg,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            color: Colors.greenAccent,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],

                  // Action Buttons
                  if (isCallRunning)
                    ElevatedButton.icon(
                      onPressed: () async {
                        await UssdChannel.endCall();
                        if (mounted) {
                          setModalState(() {
                            isCallRunning = false;
                            status = 'Call Ended';
                            resultMsg = 'The USSD call was ended programmatically.';
                          });
                          _loadStateData();
                          _checkInternetConnection();
                        }
                      },
                      icon: const Icon(Icons.call_end, size: 18),
                      label: const Text('End Call'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 4,
                      ),
                    )
                  else
                    ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.cyan,
                        foregroundColor: Colors.black,
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 4,
                      ),
                      child: const Text('Dismiss'),
                    ),
                ],
              ),
            );
          },
        );
      },
    ).then((_) {
      if (mounted) {
        setState(() {
          _isManualTriggering = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasMobile = _connectivityResults.contains(ConnectivityResult.mobile);
    final hasWifi = _connectivityResults.contains(ConnectivityResult.wifi);
    final isConnectedToNetwork = hasMobile || hasWifi;

    Color statusColor;
    String statusTitle;
    String statusDesc;

    if (_failedCompletely) {
      statusColor = Colors.redAccent;
      statusTitle = 'Auto-Recovery Halted';
      statusDesc = '3 consecutive attempts failed. Check data plan manually.';
    } else if (_isCallActive) {
      statusColor = Colors.orangeAccent;
      statusTitle = 'Phone Call Active';
      statusDesc = 'USSD recovery paused until call completes.';
    } else if (!isConnectedToNetwork) {
      statusColor = Colors.blueGrey;
      statusTitle = 'Disconnected';
      statusDesc = 'No cellular or Wi-Fi network detected.';
    } else if (!_hasInternet) {
      statusColor = Colors.amber;
      statusTitle = 'No Real Internet';
      statusDesc = 'Connected to network, but no data flow. Recovering...';
    } else {
      statusColor = Colors.tealAccent;
      statusTitle = 'System Fully Recovered';
      statusDesc = 'Real internet connection verified and active.';
    }

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Auto-Recovery',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _isServiceRunning ? 'Monitoring Active' : 'Monitoring Disabled',
                      style: TextStyle(
                        fontSize: 14,
                        color: _isServiceRunning ? Colors.cyanAccent : Colors.grey,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                Switch(
                  value: _isServiceRunning,
                  onChanged: _toggleService,
                  activeThumbColor: Colors.cyanAccent,
                  activeTrackColor: Colors.cyan.withValues(alpha: 0.3),
                  inactiveThumbColor: Colors.grey,
                  inactiveTrackColor: Colors.white12,
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Pulsing Glow Status Display
            AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141A2E).withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: statusColor.withValues(alpha: 0.3 + 0.3 * _pulseController.value),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: statusColor.withValues(alpha: 0.1 + 0.1 * _pulseController.value),
                        blurRadius: 15,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: statusColor,
                              boxShadow: [
                                BoxShadow(
                                  color: statusColor,
                                  blurRadius: 8,
                                  spreadRadius: 1 + 2 * _pulseController.value,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  statusTitle,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  statusDesc,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.white.withValues(alpha: 0.7),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (_failedCompletely) ...[
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: () async {
                            await UssdService.resetFailureState();
                            _loadStateData();
                          },
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('Reset Alert & Resume Monitoring'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent.withValues(alpha: 0.2),
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.redAccent, width: 1),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 24),

            // Connection Layers Cards
            const Text(
              'Connection Checks',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                // OS Connection Status Card
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    height: 130,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white12, width: 1),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Icon(
                              hasWifi
                                  ? Icons.wifi
                                  : (hasMobile
                                      ? Icons.signal_cellular_4_bar
                                      : Icons.signal_cellular_off),
                              color: isConnectedToNetwork ? Colors.cyanAccent : Colors.grey,
                              size: 24,
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: isConnectedToNetwork
                                    ? Colors.cyanAccent.withValues(alpha: 0.1)
                                    : Colors.white10,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                isConnectedToNetwork ? 'ACTIVE' : 'OFFLINE',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: isConnectedToNetwork ? Colors.cyanAccent : Colors.grey,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        const Text(
                          'OS Network',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hasWifi ? 'Wi-Fi Network' : (hasMobile ? 'Mobile Data' : 'No Network'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                // Real Internet Validation Card
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    height: 130,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white12, width: 1),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Icon(
                              _hasInternet ? Icons.language : Icons.cloud_off,
                              color: _hasInternet ? Colors.tealAccent : Colors.redAccent,
                              size: 24,
                            ),
                            _checkingInternet
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      valueColor: AlwaysStoppedAnimation<Color>(Colors.tealAccent),
                                    ),
                                  )
                                : InkWell(
                                    onTap: _checkInternetConnection,
                                    child: const Icon(Icons.sync, color: Colors.grey, size: 20),
                                  ),
                          ],
                        ),
                        const Spacer(),
                        const Text(
                          'Data Flow',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _hasInternet ? 'Online (Real)' : 'No Internet',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: _hasInternet ? Colors.tealAccent : Colors.redAccent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // SIM Info & Manual Recovery Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white10, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Active SIM Profile',
                    style: TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _selectedSimInfo,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Consecutive Failures: $_consecutiveFailures / 3',
                          style: TextStyle(
                            fontSize: 13,
                            color: _consecutiveFailures > 0 ? Colors.amberAccent : Colors.grey,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _isManualTriggering ? null : _triggerManualRecovery,
                        icon: _isManualTriggering
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              )
                            : const Icon(Icons.flash_on, size: 16),
                        label: const Text('Dial Now'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.cyan,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 4,
                          shadowColor: Colors.cyan.withValues(alpha: 0.4),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Last Attempt Event Log Card
            const Text(
              'Last Recovery Event',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white12, width: 1),
              ),
              child: _lastAttempt == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          'No recovery triggers recorded yet.',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.4), fontSize: 14),
                        ),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _lastAttempt!.success ? Icons.check_circle : Icons.error_outline,
                              color: _lastAttempt!.success ? Colors.tealAccent : Colors.redAccent,
                              size: 24,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _lastAttempt!.success ? 'Dial Succeeded' : 'Dial Failed',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            Text(
                              _formatTime(_lastAttempt!.timestamp),
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 12),
                            ),
                          ],
                        ),
                        const Divider(color: Colors.white10, height: 24),
                        Row(
                          children: [
                            const Text('USSD Sent: ', style: TextStyle(color: Colors.grey, fontSize: 13)),
                            Text(
                              _lastAttempt!.ussdCode.isEmpty ? 'N/A' : _lastAttempt!.ussdCode,
                              style: const TextStyle(
                                color: Colors.cyanAccent,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(width: 20),
                            const Text('Carrier: ', style: TextStyle(color: Colors.grey, fontSize: 13)),
                            Text(
                              _lastAttempt!.carrierName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text('Raw Response:', style: TextStyle(color: Colors.grey, fontSize: 13)),
                        const SizedBox(height: 4),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.black26,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white10, width: 1),
                          ),
                          child: Text(
                            _lastAttempt!.message,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: Colors.greenAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(DateTime time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    final second = time.second.toString().padLeft(2, '0');
    return '$hour:$minute:$second';
  }
}
