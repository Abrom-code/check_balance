import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'ussd_channel_method_channel.dart';

abstract class UssdChannelPlatform extends PlatformInterface {
  /// Constructs a UssdChannelPlatform.
  UssdChannelPlatform() : super(token: _token);

  static final Object _token = Object();

  static UssdChannelPlatform _instance = MethodChannelUssdChannel();

  /// The default instance of [UssdChannelPlatform] to use.
  ///
  /// Defaults to [MethodChannelUssdChannel].
  static UssdChannelPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [UssdChannelPlatform] when
  /// they register themselves.
  static set instance(UssdChannelPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
}
