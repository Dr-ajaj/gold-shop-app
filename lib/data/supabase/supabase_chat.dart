import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../chat/chat.dart';
import '../contracts.dart';
import '../support_chat/support_chat.dart';
import 'supabase_backend.dart';

/// «المراسلة» through the `chat_*` functions (v179). Online only. Asks the
/// server now and then while someone listens, and often while a conversation
/// is on screen. Pictures and recordings are fetched when it is opened, and
/// dropped from the device when the server no longer has them.
class SupabaseChat implements ChatService {
  SupabaseChat(this.b);
  final SupabaseBackend b;

  static const _idle = Duration(minutes: 1);
  static const _open = Duration(seconds: 4);

  final _files = <String, SupportMedia>{};
  Map<String, String> _waves = const {};
  List<ChatContact> _people = const [];
  String? _focus;
  Timer? _timer;
  bool _asking = false, _again = false;
  DateTime? _typed;

  late final _out = StreamController<List<ChatContact>>.broadcast(onListen: _schedule, onCancel: _stop);

  @override
  Stream<List<ChatContact>> watch() async* {
    unawaited(_ask());
    yield* _out.stream;
  }

  void _schedule() {
    _timer?.cancel();
    if (_out.hasListener) _timer = Timer.periodic(_focus == null ? _idle : _open, (_) => _ask());
  }

  void _stop() {
    _timer?.cancel();
    _files.clear();
    _people = const [];
  }

  @override
  void focus(String? peer) {
    _focus = peer;
    _schedule();
    if (peer != null) unawaited(_ask());
  }

  Map<String, Object?> _shop([Map<String, Object?> more = const {}]) {
    final shop = b.shopId;
    if (shop == null) throw DataException.permission;
    return {'p_shop': shop, ...more};
  }

  /// One request at a time; a call during one runs another after it. Failures
  /// leave what is shown as it is.
  Future<void> _ask() async {
    if (_asking) {
      _again = true;
      return;
    }
    _asking = true;
    try {
      do {
        _again = false;
        final user = b.client.auth.currentUser?.id;
        final r = (await b.client.rpc('chat_state', params: _shop()) as Map).cast<String, Object?>();
        // An answer meant for whoever just signed out.
        if (b.client.auth.currentUser?.id != user) {
          _again = true;
          continue;
        }
        _show(r);
        await _fetchFiles(r);
      } while (_again);
    } on sb.PostgrestException catch (e) {
      // Closed from the hub, or a server before v179: nothing to show.
      if (const {'42501', 'PGRST202', '42883'}.contains(e.code)) _emit(const []);
    } catch (_) {
    } finally {
      _asking = false;
    }
  }

  void _emit(List<ChatContact> people) {
    _people = people;
    if (!_out.isClosed) _out.add(people);
  }

  void _show(Map<String, Object?> r) {
    _waves = {
      for (final p in (r['people'] as List).cast<Map>())
        for (final m in (p['messages'] as List).cast<Map>())
          if (m['wave'] != null) '${m['id']}': '${m['wave']}',
    };
    final people = parseChatState(r, now: DateTime.now(), files: _files);
    final live = {for (final p in people) for (final m in p.messages) m.id};
    _files.removeWhere((id, _) => !live.contains(id));
    _emit(people);
  }

  Future<void> _fetchFiles(Map<String, Object?> r) async {
    final peer = _people.where((p) => p.id == _focus).firstOrNull;
    if (peer == null) return;
    var got = false;
    for (final m in peer.messages.where((m) => m.loading)) {
      final bytes = base64Decode(await b.client.rpc('chat_media', params: {'p_id': m.id}) as String);
      _files[m.id] = m.isVoice ? SupportMedia.voice(bytes, m.length, wave: _waves[m.id] ?? '') : SupportMedia.image(bytes);
      got = true;
    }
    if (got) _show(r);
  }

  @override
  Future<void> send(String to, {String text = '', Uint8List? photo, SupportMedia? voice, String? replyTo}) async {
    final t = text.trim();
    if ((t.isEmpty && photo == null && voice == null) || t.length > chatMaxLength) throw const DataException('invalid', 'الرسالة فارغة أو طويلة جداً');
    unawaited(b.registerPush(ask: true)); // so the answer can notify
    final bytes = photo ?? voice?.bytes;
    try {
      // Servers before v182 keep neither the shape of the sound nor the reply.
      final v182 = await b.serverVersion() >= 182;
      await b.client.rpc(v182 ? 'chat_write' : 'chat_send', params: _shop({
        'p_to': to,
        'p_body': t,
        if (bytes != null) ...{
          'p_kind': photo != null ? 'image' : 'voice',
          'p_data': base64Encode(bytes),
          'p_seconds': voice?.length.inSeconds ?? 0,
        },
        if (v182) ...{'p_wave': voice?.wave, 'p_reply': replyTo},
      }));
    } on sb.PostgrestException catch (e) {
      throw switch (e.code) {
        '42501' => DataException.permission,
        '54000' => const DataException('rate', 'أرسلت رسائل كثيرة، حاول بعد قليل'),
        'PGRST202' || '42883' => const DataException('server', 'الخدمة لم تُفعَّل على الخادم بعد'),
        _ => DataException('server', e.message),
      };
    } on DataException {
      rethrow;
    } catch (_) {
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل');
    }
    _typed = null;
    await _ask();
  }

  @override
  Future<void> markRead(String peer) async {
    try {
      await b.client.rpc('chat_read', params: _shop({'p_from': peer}));
      await _ask();
    } catch (_) {} // tried again with the next refresh
  }

  @override
  void typing(String peer) {
    final now = DateTime.now();
    if (_typed != null && now.difference(_typed!) < const Duration(seconds: 4)) return;
    _typed = now;
    unawaited(() async {
      try {
        await b.client.rpc('chat_typing', params: _shop({'p_to': peer}));
      } catch (_) {}
    }());
  }

  @override
  void purge() => unawaited(_ask());
}
