
import 'ussd_channel_platform_interface.dart';

class UssdChannel {
  Future<String?> getPlatformVersion() {
    return UssdChannelPlatform.instance.getPlatformVersion();
  }
}
