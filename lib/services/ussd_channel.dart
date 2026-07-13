import 'package:flutter/services.dart';

class UssdChannel {
  static const MethodChannel _channel = MethodChannel('ussd_channel');

  /// Sends a USSD request.
  /// Returns a map with { 'success': bool, 'message': String }
  static Future<Map<String, dynamic>> sendUssd(String code, {int? subscriptionId, bool useNormalCall = false}) async {
    try {
      final Map<dynamic, dynamic>? result = await _channel.invokeMethod('sendUssd', {
        'code': code,
        'subscriptionId': subscriptionId,
        'useNormalCall': useNormalCall,
      });
      if (result != null) {
        return Map<String, dynamic>.from(result);
      }
      return {'success': false, 'message': 'Null response from native side'};
    } on PlatformException catch (e) {
      return {'success': false, 'message': 'PlatformException: ${e.message}'};
    } catch (e) {
      return {'success': false, 'message': 'Exception: $e'};
    }
  }

  /// Fetches active subscriptions (SIM cards).
  /// Returns a list of maps containing subscriptionId, simSlotIndex, displayName, carrierName, isDefaultData
  static Future<List<Map<String, dynamic>>> getActiveSubscriptions() async {
    try {
      final List<dynamic>? result = await _channel.invokeMethod('getActiveSubscriptions');
      if (result != null) {
        return result.map((item) => Map<String, dynamic>.from(item)).toList();
      }
      return [];
    } on PlatformException catch (_) {
      return [];
    } catch (_) {
      return [];
    }
  }

  /// Checks if there is an active phone call on the device.
  static Future<bool> isPhoneCallActive() async {
    try {
      final bool? isActive = await _channel.invokeMethod('isPhoneCallActive');
      return isActive ?? false;
    } on PlatformException catch (_) {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Programmatically end an active voice/MMI call.
  static Future<bool> endCall() async {
    try {
      final bool? result = await _channel.invokeMethod('endCall');
      return result ?? false;
    } on PlatformException catch (_) {
      return false;
    } catch (_) {
      return false;
    }
  }
}
