import 'dart:async';

import 'package:gold_core/gold_core.dart' show tr;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/models/home_shop.dart' show HomeShop;

import 'install_env.dart';

/// Where the page is open, for the matching install steps.
enum InstallTarget {
  android,
  iphone,
  desktop;

  static InstallTarget of(String userAgent) {
    final ua = userAgent.toLowerCase();
    if (ua.contains('iphone') || ua.contains('ipad') || ua.contains('ipod')) return iphone;
    if (ua.contains('android')) return android;
    return desktop;
  }
}

/// One step: a drawn icon (what to tap) and its words.
typedef InstallStep = (IconData icon, String text);

List<InstallStep> installSteps(InstallTarget t) => switch (t) {
  InstallTarget.android => [
    (Icons.more_vert_rounded, tr('اضغط على قائمة المتصفح ⋮ في الأعلى')),
    (Icons.add_to_home_screen_rounded, tr('اختر «تثبيت التطبيق» أو «إضافة إلى الشاشة الرئيسية»')),
    (Icons.check_circle_outline_rounded, tr('اضغط «تثبيت»، وسيظهر التطبيق بين تطبيقاتك')),
  ],
  InstallTarget.iphone => [
    (Icons.ios_share_rounded, tr('اضغط زر المشاركة في أسفل Safari')),
    (Icons.add_box_outlined, tr('اختر «إضافة إلى الشاشة الرئيسية»')),
    (Icons.check_circle_outline_rounded, tr('اضغط «إضافة»، وسيظهر التطبيق بين تطبيقاتك')),
  ],
  InstallTarget.desktop => [
    (Icons.install_desktop_rounded, tr('اضغط أيقونة التثبيت في شريط العنوان')),
    (Icons.check_circle_outline_rounded, tr('اضغط «تثبيت»، وسيفتح التطبيق في نافذته الخاصة')),
  ],
};

/// The notice itself: title, the 2–3 steps with their icons, «فتح» and
/// «لا تظهر مجدداً».
class InstallHintCard extends StatelessWidget {
  const InstallHintCard({super.key, required this.target, required this.onOpen, required this.onNever});
  final InstallTarget target;
  final VoidCallback onOpen, onNever;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final steps = installSteps(target);
    return Material(
      color: c.card,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: c.line, width: .5)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(13)),
                  child: Icon(target == InstallTarget.desktop ? Icons.laptop_mac_rounded : Icons.phone_iphone_rounded, size: 22, color: c.onInk),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('ثبّت التطبيق على جهازك'), style: TextStyle(fontFamily: AppFonts.heading, fontSize: 17, fontWeight: FontWeight.w700, color: c.value)),
                      Text(tr('يفتح أسرع وبشاشة كاملة، مثل أي تطبيق'), style: TextStyle(fontSize: 12, color: c.label)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            for (final (i, (icon, text)) in steps.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: c.soft, shape: BoxShape.circle),
                      child: Text('${i + 1}', style: numberStyle(c, size: 12).copyWith(color: c.value)),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(11), border: Border.all(color: c.line, width: .5)),
                      child: Icon(icon, size: 21, color: c.primaryPress),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(text, style: TextStyle(fontSize: 13.5, height: 1.4, color: c.text))),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: FilledButton(key: const ValueKey('installOpen'), onPressed: onOpen, child: Text(tr('فتح'))),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('installNever'),
                    onPressed: onNever,
                    child: Text(tr('لا تظهر مجدداً'), style: TextStyle(fontWeight: FontWeight.w700, color: c.value)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows [InstallHintCard] once per visit over the app opened in a browser
/// tab (the Saudi base app; never inside the installed app), until «لا تظهر
/// مجدداً».
class InstallHint extends StatefulWidget {
  const InstallHint({super.key, required this.child});
  final Widget child;

  @override
  State<InstallHint> createState() => _InstallHintState();
}

class _InstallHintState extends State<InstallHint> {
  bool _show = false;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    if (!HomeShop.saudi || !InstallEnv.inBrowser || InstallEnv.dismissedForever || InstallEnv.shownThisVisit) return;
    InstallEnv.markShown();
    // After the first screen has settled.
    _wait = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned(
          left: 12,
          right: 12,
          bottom: 12 + pad.bottom,
          child: IgnorePointer(
            ignoring: !_show,
            child: AnimatedSlide(
              offset: _show ? Offset.zero : const Offset(0, 1.3),
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: _show ? 1 : 0,
                duration: const Duration(milliseconds: 280),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: InstallHintCard(
                      target: InstallTarget.of(InstallEnv.userAgent),
                      onOpen: () => setState(() => _show = false),
                      onNever: () {
                        InstallEnv.dismissForever();
                        setState(() => _show = false);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
