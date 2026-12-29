/// «تم قبول طلبك، تفضل إلى المحادثة» (Saudi base, 2026-12-30): when the
/// developer presses «قبول» while the user is elsewhere in the app, a dot and
/// that line show on «راسل الدعم» / «مراسلة الدعم», the account chip and its
/// sheet, until the chat is opened. The server also rings the phone (v202).
///
/// Light on the server: one look at start and on coming back to the app; then
/// every 20 seconds only while a request waits, every 2 minutes while a chat
/// is open, nothing otherwise. Nothing runs while the app is in the background,
/// and a look never starts while another is on its way.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

class SupportWatch extends Notifier<SupportSession?> {
  Timer? _next;
  AppLifecycleListener? _life;
  bool _asking = false;

  static const waiting = Duration(seconds: 20), open = Duration(minutes: 2);

  @override
  SupportSession? build() {
    final svc = ref.watch(supportSessionsProvider), u = ref.watch(currentUserProvider);
    ref.onDispose(() {
      _next?.cancel();
      _life?.dispose();
    });
    if (svc == null || u == null || u.isDeveloper) return null;
    _life = AppLifecycleListener(onResume: () => unawaited(look()));
    scheduleMicrotask(() => unawaited(look()));
    return null;
  }

  static bool get _away => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.paused || AppLifecycleState.hidden || AppLifecycleState.detached => true,
    _ => false,
  };

  Future<void> look() async {
    final svc = ref.read(supportSessionsProvider);
    if (svc == null || _asking) return;
    if (_away) return _next?.cancel(); // back on resume
    _asking = true;
    try {
      put(await svc.state());
    } on DataException catch (_) {
      _plan(); // asked again on the same beat
    } catch (_) {
      // The provider went away meanwhile.
    } finally {
      _asking = false;
    }
  }

  /// What the support page saw; keeps the beat in step with it.
  void put(SupportSession s) {
    state = s;
    _plan();
  }

  void _plan() {
    _next?.cancel();
    final beat = switch (state?.status) {
      SupportSessionStatus.pending => waiting,
      SupportSessionStatus.active => open,
      _ => null,
    };
    if (beat != null) _next = Timer(beat, () => unawaited(look()));
  }
}

final supportWatchProvider = NotifierProvider<SupportWatch, SupportSession?>(SupportWatch.new);

/// The open chat the user has seen, by its id.
class SupportOpened extends Notifier<String?> {
  @override
  String? build() => null;

  void seen(String? id) => state = id;
}

final supportOpenedProvider = NotifierProvider<SupportOpened, String?>(SupportOpened.new);

/// True while an accepted chat waits for the user to open it.
final supportAcceptedProvider = Provider<bool>((ref) {
  final s = ref.watch(supportWatchProvider);
  return s != null && s.status == SupportSessionStatus.active && s.id != null && s.id != ref.watch(supportOpenedProvider);
});

/// The line of the notice.
String get supportAcceptedText => tr('تم قبول طلبك، تفضل إلى المحادثة');
