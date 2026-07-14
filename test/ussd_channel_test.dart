import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:check_balance/services/ussd_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('ussd_channel');
  final List<MethodCall> log = <MethodCall>[];

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
      log.add(methodCall);
      if (methodCall.method == 'sendUssd') {
        return {'success': true, 'message': 'Mock USSD dial initiated.'};
      }
      if (methodCall.method == 'getActiveSubscriptions') {
        return [
          {
            'subscriptionId': 1,
            'simSlotIndex': 0,
            'displayName': 'SIM 1',
            'carrierName': 'Mock Telecom',
            'isDefaultData': true,
          }
        ];
      }
      return null;
    });
  });

  tearDown(() {
    log.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('sendUssd triggers MethodChannel sendUssd with parameters', () async {
    final result = await UssdChannel.sendUssd('*804#', subscriptionId: 1, useNormalCall: true);

    expect(log, hasLength(1));
    expect(log.first.method, 'sendUssd');
    expect(log.first.arguments, {
      'code': '*804#',
      'subscriptionId': 1,
      'useNormalCall': true,
    });
    expect(result['success'], true);
    expect(result['message'], 'Mock USSD dial initiated.');
  });

  test('getActiveSubscriptions invokes platform channel', () async {
    final subs = await UssdChannel.getActiveSubscriptions();

    expect(log, hasLength(1));
    expect(log.first.method, 'getActiveSubscriptions');
    expect(subs, isNotEmpty);
    expect(subs.first['carrierName'], 'Mock Telecom');
  });
}
