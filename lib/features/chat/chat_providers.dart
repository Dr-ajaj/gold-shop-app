import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:gold_shop_app/data/support_chat/mic_recorder.dart';

final _staffContactsProvider = StreamProvider<List<ChatContact>>((ref) {
  ref.watch(currentUserProvider);
  if (!ref.watch(isShowcaseProvider) && !ref.watch(featureOpenProvider(Features.staffChat))) return Stream.value(const []);
  return ref.watch(chatProvider)?.watch() ?? Stream.value(const []);
});

/// «الدعم الفني» of an employee the developer wrote to (v182); null = nothing
/// open. The owner has it in the settings instead.
final supportContactProvider = StreamProvider<ChatContact?>((ref) {
  final user = ref.watch(currentUserProvider), service = ref.watch(supportChatProvider);
  if (service == null || user == null || user.isDeveloper || user.role == Role.owner || !ref.watch(featureOpenProvider(Features.supportStaff))) {
    return Stream.value(null);
  }
  final out = StreamController<ChatContact?>();
  Future<void> ask() async {
    try {
      final p = await service.peek();
      final m = p?.last;
      if (out.isClosed) return;
      out.add(
        m == null
            ? null
            : ChatContact(
                id: 'support',
                name: tr('الدعم الفني'),
                role: Role.owner,
                support: true,
                unread: p!.unread,
                messages: [ChatMessage(id: 'support', mine: !m.fromDeveloper, at: m.at, text: m.body)],
              ),
      );
    } on DataException catch (_) {
      // Closed meanwhile or no connection: asked again.
    }
  }

  unawaited(ask());
  final timer = Timer.periodic(const Duration(minutes: 1), (_) => ask());
  ref.onDispose(() {
    timer.cancel();
    out.close();
  });
  return out.stream;
});

/// Who I may write to; empty while the shop has no «المراسلة» and the support
/// has not written.
final chatContactsProvider = Provider<AsyncValue<List<ChatContact>>>((ref) {
  final staff = ref.watch(_staffContactsProvider), support = ref.watch(supportContactProvider).value;
  return support == null ? staff : AsyncData([support, ...?staff.value]);
});

final chatUnreadProvider = Provider<int>((ref) => (ref.watch(chatContactsProvider).value ?? const []).fold(0, (n, c) => n + c.unread));

/// Null until the shop has its own translation account and the switch is open.
final translatorProvider = Provider<Translator?>((ref) => ref.watch(featureOpenProvider(Features.chatTranslate)) ? ref.watch(dataBackendProvider).translator : null);

/// The microphone (tests put a stand-in here).
final chatRecorderProvider = Provider<VoiceRecorder>((ref) => MicRecorder());
