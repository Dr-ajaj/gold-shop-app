/// Not a browser: no web push here (native Android push comes with a later build).
bool webPushSupported() => false;
String webPushPermission() => 'unsupported';
Future<String> webPushToken({required bool ask}) async => '';
Future<String> webPushAutoAsk() async => 'unsupported';
