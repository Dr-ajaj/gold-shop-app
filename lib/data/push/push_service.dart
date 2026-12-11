/// «فعّل الإشعارات» (v143/v144): this device's notification switch.
abstract interface class PushService {
  /// 'granted' | 'default' | 'denied' | 'unsupported'.
  String get permission;

  /// Asks the browser (from a tap), then saves this device's token on the
  /// shop server. True when notifications are on.
  Future<bool> enable();
}
