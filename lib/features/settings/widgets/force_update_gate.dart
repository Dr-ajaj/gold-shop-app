import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart' show tx, tr;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/providers.dart';
import '../data/update_service.dart';
import '../settings_providers.dart';
import '../updater_providers.dart';
import 'update_sheet.dart';

/// Forced update: when `latest.json`'s `min_build` (a REQUIRED «إجباري»
/// release; manifests without it use `build`) is above the running build
/// (pubspec `+N`), the whole app is covered by «تحديث مطلوب» and cannot be
/// used until the update is installed. The server refuses writes from builds
/// below `app_config.min_build` as well (see the v1.0.0 migration; pg_cron
/// copies `min_build` from latest.json). A newer but OPTIONAL «عادي» build
/// only shows the update dot / «تحديث جديد» sheet.
///
/// Checked at start and every time the app returns to the foreground. Fails
/// open: offline / unreadable `latest.json` never blocks. The result goes to
/// [knownUpdateProvider] (shared with the settings check and the update
/// badge); [forcedUpdateProvider] decides whether it blocks.
class ForceUpdateGate extends ConsumerStatefulWidget {
  const ForceUpdateGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<ForceUpdateGate> createState() => _ForceUpdateGateState();
}

class _ForceUpdateGateState extends ConsumerState<ForceUpdateGate> with WidgetsBindingObserver {
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (_checking) return;
    _checking = true;
    try {
      final shop = ref.read(shopConfigProvider);
      final r = await ref.read(updateCheckerProvider).check(shopId: shop.shopId, currentVersion: ref.read(appVersionProvider), currentBuild: ref.read(appBuildProvider));
      // Local write lock: up to date / optional update = verified; a
      // required build locks data entry, offline too, until this one is
      // updated.
      await ref.read(writeLockProvider)?.noteUpdateResult(r);
      if (!mounted) return;
      // Offline / nothing published (UpdateUnknown) changes nothing: never
      // block on a failed check.
      ref.read(knownUpdateProvider.notifier).note(r);
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Developer «مهلة» running: never block (the shop keeps working on this
    // build; the update badge shows instead).
    final info = ref.watch(forcedUpdateProvider);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(excluding: info != null, child: IgnorePointer(ignoring: info != null, child: widget.child)),
        if (info != null) Positioned.fill(child: UpdateRequiredPage(info: info)),
      ],
    );
  }
}

/// Where the «تحديث» button goes: the download page on iOS (SideStore
/// source / install steps live there), the direct file elsewhere.
String updateTarget(UpdateInfo info, String shopId, {required bool ios}) =>
    ios ? (info.pageUrl ?? downloadPageUrl(shopId)) : (info.downloadUrl ?? info.pageUrl ?? downloadPageUrl(shopId));

/// Full-screen, non-dismissible «تحديث مطلوب» page. Its button runs the
/// same one-tap flow as the update sheet (download + install; iOS opens the
/// SideStore page).
class UpdateRequiredPage extends ConsumerWidget {
  const UpdateRequiredPage({super.key, required this.info});
  final UpdateInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final current = ref.watch(appVersionProvider);
    return PopScope(
      canPop: false,
      child: Material(
        key: const ValueKey('updateRequired'),
        color: Theme.of(context).scaffoldBackgroundColor,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.system_update_alt_rounded, size: 56, color: c.primaryPress),
                    const SizedBox(height: 16),
                    Text(
                      tr('تحديث مطلوب'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontFamily: AppFonts.heading, color: c.value, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tx('يتوفر إصدار جديد من التطبيق، حدّثه لمتابعة العمل.', 'يتوفر إصدار جديد من التطبيق، ويجب التحديث لمتابعة العمل.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: c.label, height: 1.5),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'v$current  $towards  v${info.version}',
                      key: const ValueKey('updateRequiredVersions'),
                      textAlign: TextAlign.center,
                      textDirection: appDirection,
                      style: numberStyle(c, size: 15),
                    ),
                    const SizedBox(height: 24),
                    UpdateFlowPanel(info: info, idleLabel: tr('تحديث التطبيق'), autoInstall: true),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
