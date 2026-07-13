class UssdLog {
  final DateTime timestamp;
  final String ussdCode;
  final int? subscriptionId;
  final String carrierName;
  final bool success;
  final String message;

  UssdLog({
    required this.timestamp,
    required this.ussdCode,
    this.subscriptionId,
    required this.carrierName,
    required this.success,
    required this.message,
  });

  Map<String, dynamic> toJson() => {
    'timestamp': timestamp.toIso8601String(),
    'ussdCode': ussdCode,
    'subscriptionId': subscriptionId,
    'carrierName': carrierName,
    'success': success,
    'message': message,
  };

  factory UssdLog.fromJson(Map<String, dynamic> json) => UssdLog(
    timestamp: DateTime.parse(json['timestamp']),
    ussdCode: json['ussdCode'] ?? '',
    subscriptionId: json['subscriptionId'],
    carrierName: json['carrierName'] ?? 'Unknown',
    success: json['success'] ?? false,
    message: json['message'] ?? '',
  );
}
