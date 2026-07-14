import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ussd_channel_platform_interface.dart';

/// An implementation of [UssdChannelPlatform] that uses method channels.
class MethodChannelUssdChannel extends UssdChannelPlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('ussd_channel');

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>('getPlatformVersion');
    return version;
  }
}
