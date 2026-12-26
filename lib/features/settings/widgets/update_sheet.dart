import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart' show tx, tr;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';

import '../data/app_updater.dart';
import '../data/update_service.dart';
import '../settings_providers.dart';
import '../updater_providers.dart';
import 'kit.dart';

/// «تحديث جديد» sheet (dialog on desktop): version and the one-tap flow.
/// Closing it never stops a download.
Future<void> showUpdateSheet(BuildContext context, UpdateInfo info) => showShopSheet<void>(context, (_) => UpdateSheet(info: info));

class UpdateSheet extends ConsumerWidget {
  const UpdateSheet({super.key, required this.info});
  final UpdateInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final current = ref.watch(appVersionProvider);
    return Column(
      key: const ValueKey('updateSheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tr('تحديث جديد')),
        Text(
          'v$current  $towards  v${info.version}',
          key: const ValueKey('updateSheetVersions'),
          textAlign: TextAlign.center,
          textDirection: appDirection,
          style: numberStyle(c, size: 15),
        ),
        const SizedBox(height: 18),
        UpdateFlowPanel(info: info, idleLabel: tr('حدّث'), onLater: () => Navigator.of(context).maybePop()),
      ],
    );
  }
}

/// Button(s) + progress of one update, shared by the sheet and the forced
/// «تحديث مطلوب» page.
class UpdateFlowPanel extends ConsumerStatefulWidget {
  const UpdateFlowPanel({super.key, required this.info, required this.idleLabel, this.autoInstall = false, this.onLater});
  final UpdateInfo info;
  final String idleLabel;

  /// Install as soon as the download finishes (forced gate).
  final bool autoInstall;

  /// «لاحقاً» next to the first button (sheet only; the gate has none).
  final VoidCallback? onLater;

  @override
  ConsumerState<UpdateFlowPanel> createState() => _UpdateFlowPanelState();
}

class _UpdateFlowPanelState extends ConsumerState<UpdateFlowPanel> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from «install unknown apps»: continue by itself when allowed now.
    if (state == AppLifecycleState.resumed) ref.read(appUpdaterProvider.notifier).recheckPermission();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final ctl = ref.read(appUpdaterProvider.notifier);
    final platform = ref.watch(updatePlatformProvider);
    final info = widget.info;
    var flow = ref.watch(appUpdaterProvider);
    // A flow for another (older) release counts as not started.
    if (flow.info != null && (flow.info!.build != info.build || flow.info!.downloadUrl != info.downloadUrl)) flow = const UpdateIdle();
    final route = updateRouteFor(platform, info);

    Widget hint(String text, {Color? color, Key? key}) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Text(
        text,
        key: key,
        textAlign: TextAlign.center,
        style: TextStyle(fontFamily: AppFonts.body, fontSize: 13.5, height: 1.6, color: color ?? c.label),
      ),
    );
    Widget later() => widget.onLater == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PillButton(tr('لاحقاً'), kind: BtnKind.ghost, block: true, onPressed: widget.onLater),
          );
    void startIt() => ctl.start(info, autoInstall: widget.autoInstall);

    final children = <Widget>[
      if (route == UpdateRoute.openPage) ...[
        if (platform == UpdatePlatform.ios)
          hint(tx('على الآيفون يتم التحديث من SideStore: افتح صفحة التحديث واتبع الخطوات.', 'على الآيفون يتم التحديث من SideStore: افتح صفحة التحديث واتبع الخطوات.'), key: const ValueKey('updateIosHint')),
        PillButton(widget.idleLabel, key: const ValueKey('updateGo'), block: true, onPressed: startIt),
        later(),
      ] else
        switch (flow) {
          UpdateIdle() => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              hint(tx('يُنزَّل التحديث في الخلفية ويمكنك متابعة عملك. لن تتأثر بياناتك.', 'يُنزَّل التحديث في الخلفية ويمكنك متابعة عملك. لن تتأثر بياناتك.')),
              PillButton(widget.idleLabel, key: const ValueKey('updateGo'), block: true, onPressed: startIt),
              later(),
            ],
          ),
          UpdateDownloading(:final received, :final total, :final fraction) => Column(
            key: const ValueKey('updateProgress'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    tx('جارٍ تنزيل التحديث…', 'جارٍ تنزيل التحديث…'),
                    style: TextStyle(fontFamily: AppFonts.body, fontSize: 14, color: c.value, fontWeight: FontWeight.w500),
                  ),
                  const Spacer(),
                  if (fraction != null) Text('${(fraction * 100).floor()}%', textDirection: TextDirection.ltr, style: numberStyle(c, size: 14)),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(value: fraction, minHeight: 8, color: c.primary, backgroundColor: c.soft),
              ),
              const SizedBox(height: 8),
              Text(
                total == null ? formatMb(received) : tr('{0} من {1}', [formatMb(received), formatMb(total)]),
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: AppFonts.body, fontSize: 12.5, color: c.label),
              ),
              const SizedBox(height: 12),
              hint(widget.onLater == null ? tx('أبقِ التطبيق مفتوحاً حتى يكتمل التنزيل.', 'أبقِ التطبيق مفتوحاً حتى يكتمل التنزيل.') : tx('يمكنك إغلاق هذه النافذة ومتابعة عملك — سنخبرك عند الجاهزية.', 'يمكنك إغلاق هذه النافذة ومتابعة عملك — سنخبرك عند الجاهزية.')),
              if (widget.onLater != null) PillButton(tr('إخفاء'), kind: BtnKind.ghost, block: true, onPressed: widget.onLater),
            ],
          ),
          UpdateReady() || UpdateInstalling() => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              hint(
                platform == UpdatePlatform.windows
                    ? tx('سيُغلق التطبيق ويُثبَّت التحديث ثم يُعاد فتحه تلقائياً. لن تتأثر بياناتك.', 'سيُغلق التطبيق ويُثبَّت التحديث ثم يُعاد فتحه تلقائياً. لن تتأثر بياناتك.')
                    : tx('ستظهر شاشة التثبيت — اضغط «تثبيت». لن تتأثر بياناتك.', 'ستظهر شاشة التثبيت — اضغط «تثبيت». لن تتأثر بياناتك.'),
              ),
              PillButton(
                platform == UpdatePlatform.windows ? tr('التحديث جاهز — إعادة التشغيل') : tr('التحديث جاهز — تثبيت'),
                key: const ValueKey('updateInstall'),
                block: true,
                onPressed: flow is UpdateInstalling ? null : ctl.install,
              ),
              later(),
            ],
          ),
          UpdateNeedsPermission() => Column(
            key: const ValueKey('updatePermission'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              hint(
                tx('يجب السماح لـ «${ref.watch(shopConfigProvider).nameAr}» بتثبيت التحديثات مرة واحدة:\n'
                'افتح الإعدادات ← فعّل «السماح من هذا المصدر» ← ثم عُد إلى هنا.', tr('يجب السماح لـ «{0}» بتثبيت التحديثات مرة واحدة:\n' 'افتح الإعدادات ← فعّل «السماح من هذا المصدر» ← ارجع إلى هنا.', [ref.watch(shopConfigProvider).nameAr])),
                color: c.value,
              ),
              PillButton(tr('فتح الإعدادات'), key: const ValueKey('updateOpenSettings'), block: true, onPressed: ctl.openPermissionSettings),
              const SizedBox(height: 8),
              PillButton(tr('تثبيت'), kind: BtnKind.ghost, block: true, onPressed: ctl.install),
            ],
          ),
          UpdateFailed(:final messageAr) => Column(
            key: const ValueKey('updateFailed'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              hint(messageAr, color: c.danger),
              PillButton(tr('إعادة المحاولة'), block: true, onPressed: startIt),
              const SizedBox(height: 8),
              PillButton(tr('فتح صفحة التنزيل'), kind: BtnKind.ghost, block: true, onPressed: () => ctl.openPage(info)),
            ],
          ),
        },
    ];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

/// Small dot over an icon (settings tab) while [updateBadgeProvider] is on.
class UpdateBadgeDot extends ConsumerWidget {
  const UpdateBadgeDot({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(updateBadgeProvider)) return child;
    final c = context.shop;
    return Badge(key: const ValueKey('updateBadgeDot'), smallSize: 9, backgroundColor: c.danger, label: null, child: child);
  }
}

/// Header chip «تحديث جديد» / «عم ينزّل 45%» / «التحديث جاهز»; opens the sheet.
class UpdateChip extends ConsumerWidget {
  const UpdateChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(updateBadgeProvider)) return const SizedBox.shrink();
    final info = ref.watch(knownUpdateProvider);
    if (info == null) return const SizedBox.shrink();
    final c = context.shop;
    final flow = ref.watch(appUpdaterProvider);
    final mine = flow.info?.build == info.build;
    final text = switch (flow) {
      UpdateDownloading(:final fraction) when mine => fraction == null ? tx('جارٍ التنزيل…', 'جارٍ التنزيل…') : tx('جارٍ التنزيل \u2066${(fraction * 100).floor()}%\u2069', tr('جارٍ التنزيل \u2066{0}%\u2069', [(fraction * 100).floor()])),
      UpdateReady() || UpdateInstalling() when mine => tr('التحديث جاهز'),
      _ => tr('تحديث جديد'),
    };
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Semantics(
        button: true,
        label: text,
        excludeSemantics: true,
        child: Material(
          key: const ValueKey('updateChip'),
          color: c.soft,
          shape: StadiumBorder(side: BorderSide(color: c.line, width: .5)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showUpdateSheet(context, info),
            child: SizedBox(
              height: 30,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 10, end: 12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: c.danger),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          text,
                          textDirection: appDirection,
                          style: TextStyle(fontFamily: AppFonts.body, fontSize: 12, color: c.value, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
