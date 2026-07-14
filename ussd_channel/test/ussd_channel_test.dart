import 'package:flutter_test/flutter_test.dart';
import 'package:ussd_channel/ussd_channel.dart';
import 'package:ussd_channel/ussd_channel_platform_interface.dart';
import 'package:ussd_channel/ussd_channel_method_channel.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockUssdChannelPlatform
    with MockPlatformInterfaceMixin
    implements UssdChannelPlatform {

  @override
  Future<String?> getPlatformVersion() => Future.value('42');
}

void main() {
  final UssdChannelPlatform initialPlatform = UssdChannelPlatform.instance;

  test('$MethodChannelUssdChannel is the default instance', () {
    expect(initialPlatform, isInstanceOf<MethodChannelUssdChannel>());
  });

  test('getPlatformVersion', () async {
    UssdChannel ussdChannelPlugin = UssdChannel();
    MockUssdChannelPlatform fakePlatform = MockUssdChannelPlatform();
    UssdChannelPlatform.instance = fakePlatform;

    expect(await ussdChannelPlugin.getPlatformVersion(), '42');
  });
}
