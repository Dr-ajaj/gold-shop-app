/// Not a browser: no web push here (native Android push comes with a later build).
bool webPushSupported() => false;
Future<String> webPushToken({required bool ask}) async => '';
