import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart' show tr;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/providers.dart' show shopConfigProvider;
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/models/home_shop.dart' show HomeShop;

import 'install_env.dart';

/// How this browser puts the app on the device.
enum InstallWay {
  /// Chrome / Edge / Samsung Internet offered their own install: one tap.
  prompt,

  /// Android browser with no offer (yet): ⋮ → «تثبيت التطبيق».
  androidMenu,

  /// Chrome / Edge on a computer with no offer: the icon in the address bar.
  desktopBar,

  /// iPhone Safari up to 18: Share at the bottom.
  iphoneShare,

  /// iPhone Safari 26: ⋯ at the bottom, then Share.
  iphoneMore,

  /// iPad Safari (reads as a Mac): Share at the top.
  ipadShare,

  /// Chrome on iPhone / iPad: Share in the address bar, at the top.
  iosChrome,

  /// Firefox / Edge on iPhone / iPad: their menu at the bottom, then Share.
  iosMenu,

  /// Safari on a Mac (17+): File → Add to Dock.
  macDock,

  /// No way to install from here (Firefox on a computer, an old Safari…).
  none;

  bool get computer => this == desktopBar || this == macDock;
}

/// Reads the user agent (and the touch points, for an iPad that asks for the
/// desktop site) into an [InstallWay].
InstallWay installWayOf(String userAgent, {int touchPoints = 0, bool canPrompt = false}) {
  final ua = userAgent.toLowerCase();
  final phone = ua.contains('iphone') || ua.contains('ipod');
  final tablet = ua.contains('ipad') || (ua.contains('macintosh') && touchPoints > 1);
  if (phone || tablet) {
    if (ua.contains('crios')) return InstallWay.iosChrome;
    if (ua.contains('fxios') || ua.contains('edgios') || ua.contains('opios')) return InstallWay.iosMenu;
    if (tablet) return InstallWay.ipadShare;
    return _safariVersion(ua) >= 26 ? InstallWay.iphoneMore : InstallWay.iphoneShare;
  }
  if (canPrompt) return InstallWay.prompt;
  if (ua.contains('android')) return InstallWay.androidMenu;
  final chromium = ua.contains('chrome/') || ua.contains('chromium/') || ua.contains('edg/');
  if (ua.contains('macintosh') && !chromium && !ua.contains('firefox/') && ua.contains('safari/')) {
    return _safariVersion(ua) >= 17 ? InstallWay.macDock : InstallWay.none;
  }
  if (chromium && !ua.contains('firefox/')) return InstallWay.desktopBar;
  return InstallWay.none;
}

int _safariVersion(String ua) => int.tryParse(RegExp(r'version/(\d+)').firstMatch(ua)?.group(1) ?? '') ?? 0;

/// The «ثبّت التطبيق» button's state: shown only in the Saudi base app opened
/// in a browser tab, never in the installed app nor in the Android / Windows
/// builds (they are apps already).
abstract final class InstallButtons {
  /// Pictures and tests: this way, shown wherever the app runs.
  @visibleForTesting
  static InstallWay? debugWay;

  static InstallWay get way => debugWay ?? installWayOf(InstallEnv.userAgent, touchPoints: InstallEnv.maxTouchPoints, canPrompt: InstallEnv.promptReady.value);

  static bool get visible {
    if (debugWay != null) return debugWay != InstallWay.none;
    return HomeShop.saudi && InstallEnv.inBrowser && !InstallEnv.installed.value && way != InstallWay.none;
  }

  /// The words under «ثبّت التطبيق» in Settings.
  static String subtitle(InstallWay w) => switch (w) {
    InstallWay.prompt => tr('تثبيت بضغطة واحدة'),
    InstallWay.iphoneShare || InstallWay.iphoneMore => tr('على الشاشة الرئيسية للآيفون'),
    InstallWay.ipadShare => tr('على الشاشة الرئيسية للآيباد'),
    InstallWay.iosChrome || InstallWay.iosMenu || InstallWay.androidMenu => tr('على الشاشة الرئيسية لجهازك'),
    InstallWay.macDock => tr('في Dock على الماك'),
    InstallWay.desktopBar => tr('على جهاز الكمبيوتر'),
    InstallWay.none => '',
  };

  /// The tap: the browser's own install where it offers one, otherwise the
  /// short steps for this device.
  static Future<void> start(BuildContext context) async {
    final w = way;
    if (w == InstallWay.prompt) {
      final outcome = await InstallEnv.prompt();
      if (!context.mounted) return;
      if (outcome == 'accepted') {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tr('تم تثبيت التطبيق على جهازك'))));
        return;
      }
      if (outcome == 'dismissed') return;
      // Nothing offered after all: the steps of this browser.
      return showInstallGuide(context, installWayOf(InstallEnv.userAgent, touchPoints: InstallEnv.maxTouchPoints));
    }
    return showInstallGuide(context, w);
  }
}

/// The small pill under the sign-in buttons.
class InstallPill extends StatelessWidget {
  const InstallPill({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([InstallEnv.promptReady, InstallEnv.installed]),
    builder: (context, _) {
      if (!InstallButtons.visible) return const SizedBox.shrink();
      final c = context.shop;
      final w = InstallButtons.way;
      return Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const ValueKey('installPill'),
              borderRadius: BorderRadius.circular(999),
              onTap: () => InstallButtons.start(context),
              child: Ink(
                height: 40,
                padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 18, 0),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.primary.withValues(alpha: .75), width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: c.primary.withValues(alpha: .16), shape: BoxShape.circle),
                      child: Icon(w.computer ? Icons.install_desktop_rounded : Icons.install_mobile_rounded, size: 16, color: c.primaryPress),
                    ),
                    const SizedBox(width: 10),
                    Text(tr('ثبّت التطبيق على جهازك'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.value)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// One step of the guide: its words, and the small mark of the browser's
/// button drawn inline after them (not a button itself).
typedef InstallGuideStep = (String text, IconData? glyph);

List<InstallGuideStep> installGuideSteps(InstallWay w) {
  final add = (tr('اختر «إضافة إلى الشاشة الرئيسية»'), Icons.add_box_outlined);
  return switch (w) {
    InstallWay.iphoneShare => [(tr('اضغط زر المشاركة (أعلى الشاشة أو أسفلها)'), Icons.ios_share_rounded), add],
    InstallWay.iphoneMore => [(tr('اضغط زر المشاركة (أعلى الشاشة أو أسفلها)، أو زر «المزيد» ثم «مشاركة»'), Icons.ios_share_rounded), add],
    InstallWay.ipadShare => [(tr('اضغط زر المشاركة أعلى الشاشة'), Icons.ios_share_rounded), add],
    InstallWay.iosChrome => [(tr('اضغط زر المشاركة في شريط العنوان'), Icons.ios_share_rounded), add],
    InstallWay.iosMenu => [(tr('افتح قائمة المتصفح، ثم «مشاركة»'), Icons.ios_share_rounded), add],
    InstallWay.androidMenu || InstallWay.prompt => [
      (tr('افتح قائمة المتصفح'), Icons.more_vert_rounded),
      (tr('اختر «تثبيت التطبيق» أو «إضافة إلى الشاشة الرئيسية»'), null),
    ],
    InstallWay.desktopBar => [
      (tr('اضغط أيقونة التثبيت في شريط العنوان'), Icons.install_desktop_rounded),
      (tr('اضغط «تثبيت»، وسيفتح التطبيق في نافذته الخاصة'), null),
    ],
    InstallWay.macDock => [
      (tr('من شريط القوائم اختر «ملف»'), null),
      (tr('ثم «إضافة إلى Dock»'), null),
    ],
    InstallWay.none => const [],
  };
}

/// The steps for this device in a calm sheet: no arrows, nothing moving
/// (Safari's Share can sit at the top or at the bottom). A dialog on a
/// computer, a sheet from the bottom on a phone or tablet.
Future<void> showInstallGuide(BuildContext context, InstallWay w) {
  if (w.computer) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: .45),
      builder: (_) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: InstallGuide(way: w, inSheet: false)),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: .45),
    constraints: const BoxConstraints(maxWidth: 460),
    builder: (_) => InstallGuide(way: w),
  );
}

class InstallGuide extends ConsumerWidget {
  const InstallGuide({super.key, required this.way, this.inSheet = true});
  final InstallWay way;

  /// Rounded at the top only (a sheet from the bottom), else all round.
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    final steps = installGuideSteps(way);
    final device = switch (way) {
      InstallWay.iphoneShare || InstallWay.iphoneMore => tr('على الآيفون'),
      InstallWay.ipadShare => tr('على الآيباد'),
      InstallWay.macDock => tr('على الماك'),
      InstallWay.desktopBar => tr('على الكمبيوتر'),
      _ => tr('على جهازك'),
    };
    final text = TextStyle(fontSize: 14.5, height: 1.55, color: c.text);
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: inSheet ? const BorderRadius.vertical(top: Radius.circular(24)) : BorderRadius.circular(22),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, inSheet ? 10 : 20, 20, 16 + (inSheet ? MediaQuery.paddingOf(context).bottom : 0)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (inSheet)
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(color: c.line, borderRadius: BorderRadius.circular(2)),
                ),
              ),
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: c.dark ? c.bg : c.value, borderRadius: BorderRadius.circular(13)),
                  child: Image.asset(shop.logoAsset, fit: BoxFit.contain, errorBuilder: (_, _, _) => Icon(Icons.diamond_outlined, color: c.primary)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('ثبّت التطبيق {0}', [device]), style: TextStyle(fontFamily: AppFonts.heading, fontSize: 17, fontWeight: FontWeight.w700, color: c.value)),
                      const SizedBox(height: 2),
                      Text(tr('يفتح بعدها بشاشة كاملة مثل أي تطبيق'), style: TextStyle(fontSize: 12, height: 1.4, color: c.label)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            for (final (i, (words, glyph)) in steps.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 22,
                      child: Text('${i + 1}', style: numberStyle(c, size: 14.5, weight: FontWeight.w600).copyWith(color: c.label, height: 1.55)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          style: text,
                          children: [
                            TextSpan(text: words),
                            if (glyph != null) ...[
                              const TextSpan(text: '  '),
                              WidgetSpan(alignment: PlaceholderAlignment.middle, child: Icon(glyph, size: 17, color: c.label)),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 22),
            FilledButton(key: const ValueKey('installGuideOk'), onPressed: () => Navigator.of(context).maybePop(), child: Text(tr('حسناً'))),
          ],
        ),
      ),
    );
  }
}
