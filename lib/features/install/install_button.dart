import 'dart:math' as math;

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

  /// Where the browser's button sits: the guide's arrow points there.
  bool get pointsDown => this == iphoneShare || this == iphoneMore || this == iosMenu;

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
  /// animated steps for this device.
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

/// One step of the guide: what to tap (drawn) and its words.
typedef InstallGuideStep = (IconData icon, String text);

List<InstallGuideStep> installGuideSteps(InstallWay w) {
  final add = (Icons.add_box_outlined, tr('اختر «إضافة إلى الشاشة الرئيسية»'));
  return switch (w) {
    InstallWay.iphoneShare => [(Icons.ios_share_rounded, tr('اضغط زر المشاركة في أسفل الشاشة')), add],
    InstallWay.iphoneMore => [(Icons.more_horiz_rounded, tr('اضغط ⋯ في أسفل الشاشة، ثم «مشاركة»')), add],
    InstallWay.ipadShare => [(Icons.ios_share_rounded, tr('اضغط زر المشاركة في أعلى الشاشة')), add],
    InstallWay.iosChrome => [(Icons.ios_share_rounded, tr('اضغط زر المشاركة في شريط العنوان أعلى الشاشة')), add],
    InstallWay.iosMenu => [(Icons.menu_rounded, tr('افتح قائمة المتصفح في الأسفل، ثم «مشاركة»')), add],
    InstallWay.androidMenu || InstallWay.prompt => [
      (Icons.more_vert_rounded, tr('اضغط على قائمة المتصفح ⋮ في الأعلى')),
      (Icons.add_to_home_screen_rounded, tr('اختر «تثبيت التطبيق» أو «إضافة إلى الشاشة الرئيسية»')),
    ],
    InstallWay.desktopBar => [
      (Icons.install_desktop_rounded, tr('اضغط أيقونة التثبيت في شريط العنوان')),
      (Icons.check_circle_outline_rounded, tr('اضغط «تثبيت»، وسيفتح التطبيق في نافذته الخاصة')),
    ],
    InstallWay.macDock => [
      (Icons.web_asset_rounded, tr('من شريط القوائم في الأعلى اختر «ملف»')),
      (Icons.add_to_queue_rounded, tr('اختر «إضافة إلى Dock»، ثم «إضافة»')),
    ],
    InstallWay.none => const [],
  };
}

/// The guide over the page: dimmed screen, the card, and a gold arrow that
/// moves toward the browser's own button (Share at the bottom of an iPhone,
/// at the top of an iPad, the menu bar of a Mac).
Future<void> showInstallGuide(BuildContext context, InstallWay w) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: tr('إغلاق'),
  barrierColor: Colors.black.withValues(alpha: .55),
  transitionDuration: const Duration(milliseconds: 320),
  pageBuilder: (_, _, _) => InstallGuide(way: w),
  transitionBuilder: (_, a, _, child) {
    final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(position: Tween(begin: Offset(0, w.pointsDown ? .08 : -.08), end: Offset.zero).animate(curved), child: child),
    );
  },
);

class InstallGuide extends StatefulWidget {
  const InstallGuide({super.key, required this.way, this.phase});
  final InstallWay way;

  /// A still of the moving arrow (0…1), for pictures; null = it moves.
  final double? phase;

  @override
  State<InstallGuide> createState() => _InstallGuideState();
}

class _InstallGuideState extends State<InstallGuide> with SingleTickerProviderStateMixin {
  late final AnimationController _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = widget.phase != null || MediaQuery.disableAnimationsOf(context);
    if (still) {
      _move.stop();
      _move.value = widget.phase ?? .5;
    } else if (!_move.isAnimating) {
      _move.repeat();
    }
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final down = widget.way.pointsDown;
    final pad = MediaQuery.paddingOf(context);
    final arrow = AnimatedBuilder(animation: _move, builder: (_, _) => _GuideArrow(t: _move.value, down: down));
    final card = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: AnimatedBuilder(animation: _move, builder: (_, _) => _GuideCard(way: widget.way, t: _move.value)),
    );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, down ? 14 : 4, 14, down ? math.max(4, 10 - pad.bottom) : 14),
        child: Column(
          mainAxisAlignment: down ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: down ? [card, const SizedBox(height: 10), arrow] : [arrow, const SizedBox(height: 10), card],
        ),
      ),
    );
  }
}

/// Three gold chevrons lighting up one after the other toward the button,
/// the whole group drifting a few pixels the same way.
class _GuideArrow extends StatelessWidget {
  const _GuideArrow({required this.t, required this.down});
  final double t;
  final bool down;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final drift = math.sin(t * 2 * math.pi) * 5;
    final chevrons = [
      for (var i = 0; i < 3; i++)
        Builder(builder: (_) {
          // Each chevron peaks a third of a cycle after the one before it.
          final k = ((t - i / 3) % 1 + 1) % 1;
          final glow = math.max(0.0, 1 - (k * 3 - 1).abs()); // 0…1…0 over the first two thirds
          return Transform.translate(
            offset: Offset(0, (down ? 1 : -1) * 17.0 * i),
            child: Icon(down ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_up_rounded, size: 42, color: c.primary.withValues(alpha: .25 + .75 * glow)),
          );
        }),
    ];
    return Transform.translate(
      offset: Offset(0, down ? drift : -drift),
      child: SizedBox(
        height: 80,
        width: 56,
        child: Stack(
          alignment: down ? Alignment.topCenter : Alignment.bottomCenter,
          children: chevrons,
        ),
      ),
    );
  }
}

class _GuideCard extends ConsumerWidget {
  const _GuideCard({required this.way, required this.t});
  final InstallWay way;
  final double t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    final steps = installGuideSteps(way);
    // The ring round the first step's button breathes with the arrow.
    final pulse = (math.sin(t * 2 * math.pi - math.pi / 2) + 1) / 2;
    final device = switch (way) {
      InstallWay.iphoneShare || InstallWay.iphoneMore => tr('على الآيفون'),
      InstallWay.ipadShare => tr('على الآيباد'),
      InstallWay.macDock => tr('على الماك'),
      InstallWay.desktopBar => tr('على الكمبيوتر'),
      _ => tr('على جهازك'),
    };
    return Material(
      color: c.card,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26), side: BorderSide(color: c.line, width: .5)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: c.dark ? c.bg : c.value, borderRadius: BorderRadius.circular(15)),
                  child: Image.asset(shop.logoAsset, fit: BoxFit.contain, errorBuilder: (_, _, _) => Icon(Icons.diamond_outlined, color: c.primary)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('ثبّت التطبيق {0}', [device]), style: TextStyle(fontFamily: AppFonts.heading, fontSize: 17, fontWeight: FontWeight.w700, color: c.value)),
                      const SizedBox(height: 2),
                      Text(tr('خطوتان فقط، ويفتح بعدها بشاشة كاملة مثل أي تطبيق'), style: TextStyle(fontSize: 12, height: 1.4, color: c.label)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            for (final (i, (icon, text)) in steps.indexed) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 11),
                  child: Align(alignment: AlignmentDirectional.centerStart, child: Container(width: 1, height: 12, color: c.line)),
                ),
              Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: i == 0 ? c.primary : c.soft, shape: BoxShape.circle),
                    child: Text('${i + 1}', style: numberStyle(c, size: 12).copyWith(color: i == 0 ? c.onPrimary : c.value)),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: i == 0 ? Color.lerp(c.line, c.primary, pulse)! : c.line, width: i == 0 ? 1 + pulse : .5),
                    ),
                    child: Icon(icon, size: 22, color: c.primaryPress),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(text, style: TextStyle(fontSize: 14, height: 1.45, color: c.text, fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w400))),
                ],
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(key: const ValueKey('installGuideOk'), onPressed: () => Navigator.of(context).maybePop(), child: Text(tr('حسناً'))),
          ],
        ),
      ),
    );
  }
}
