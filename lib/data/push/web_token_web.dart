import 'dart:js_interop';

@JS('shopPush.supported')
external bool _supported();
@JS('shopPush.permission')
external String _permission();
@JS('shopPush.autoAsk')
external JSPromise<JSString> _autoAsk();
@JS('shopPush.token')
external JSPromise<JSString> _token(bool ask);

bool webPushSupported() {
  try {
    return _supported();
  } catch (_) {
    return false;
  }
}

/// FCM token of this browser ('' when permission was not given and [ask] is false).
Future<String> webPushToken({required bool ask}) async => (await _token(ask).toDart).toDart;

String webPushPermission() {
  try {
    return _permission();
  } catch (_) {
    return 'unsupported';
  }
}

/// Asks once by itself on the first tap; the permission after that tap.
Future<String> webPushAutoAsk() async {
  try {
    return (await _autoAsk().toDart).toDart;
  } catch (_) {
    return 'unsupported';
  }
}
