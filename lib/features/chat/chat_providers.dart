import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:gold_shop_app/data/support_chat/mic_recorder.dart';

/// Who I may write to; empty while the shop has no «المراسلة».
final chatContactsProvider = StreamProvider<List<ChatContact>>((ref) {
  ref.watch(currentUserProvider);
  if (!ref.watch(isShowcaseProvider) && !ref.watch(featureOpenProvider(Features.staffChat))) return Stream.value(const []);
  return ref.watch(chatProvider)?.watch() ?? Stream.value(const []);
});

final chatUnreadProvider = Provider<int>((ref) => (ref.watch(chatContactsProvider).value ?? const []).fold(0, (n, c) => n + c.unread));

/// The microphone (tests put a stand-in here).
final chatRecorderProvider = Provider<VoiceRecorder>((ref) => MicRecorder());
