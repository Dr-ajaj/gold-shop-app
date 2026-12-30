import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/features/install/install_button.dart';

void main() {
  const iphone18 = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1';
  const iphone26 = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1';
  const macSafari = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15';
  const chromeIos = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/131.0 Mobile/15E148 Safari/604.1';
  const firefoxIos = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) FxiOS/133.0 Mobile/15E148 Safari/605.1.15';
  const android = 'Mozilla/5.0 (Linux; Android 14; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';
  const macChrome = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36';
  const winFirefox = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:133.0) Gecko/20100101 Firefox/133.0';

  test('iPhone Safari: Share at the bottom; Safari 26: ⋯ first', () {
    expect(installWayOf(iphone18), InstallWay.iphoneShare);
    expect(installWayOf(iphone26), InstallWay.iphoneMore);
    expect(InstallWay.iphoneShare.pointsDown, isTrue);
  });
  test('an iPad reads as a Mac: told apart by its touch points', () {
    expect(installWayOf(macSafari, touchPoints: 5), InstallWay.ipadShare);
    expect(installWayOf(macSafari), InstallWay.macDock);
    expect(InstallWay.ipadShare.pointsDown, isFalse);
  });
  test('Chrome and Firefox on iOS: their own Share', () {
    expect(installWayOf(chromeIos, canPrompt: true), InstallWay.iosChrome);
    expect(installWayOf(firefoxIos), InstallWay.iosMenu);
  });
  test('Chromium: the one-tap install when offered, else its steps', () {
    expect(installWayOf(android, canPrompt: true), InstallWay.prompt);
    expect(installWayOf(macChrome, canPrompt: true), InstallWay.prompt);
    expect(installWayOf(android), InstallWay.androidMenu);
    expect(installWayOf(macChrome), InstallWay.desktopBar);
  });
  test('no way to install: no button', () {
    expect(installWayOf(winFirefox), InstallWay.none);
    expect(installWayOf(macSafari.replaceFirst('Version/18.2', 'Version/16.6')), InstallWay.none);
    expect(installGuideSteps(InstallWay.none), isEmpty);
  });
  test('outside a browser tab (tests, the APK / EXE): hidden', () {
    expect(InstallButtons.visible, isFalse);
  });
}
