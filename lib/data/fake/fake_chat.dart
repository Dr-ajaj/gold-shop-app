import 'dart:async';
import 'dart:typed_data';

import '../chat/chat.dart';
import '../contracts.dart';
import '../support_chat/support_chat.dart';
import 'fake_backend.dart';
import 'fake_branches.dart';

class _Row {
  _Row(this.id, this.from, this.to, this.at, this.text, this.photo, {this.read = false, this.voice, this.replyTo});
  final String id, from, to, text;
  final DateTime at;
  final Uint8List? photo;
  final SupportMedia? voice;
  final String? replyTo;
  bool read;
}

/// «المراسلة» of the showcase account; real shops get it with the server.
class FakeChat implements ChatService {
  FakeChat(this.b);
  final FakeBackend b;
  final List<_Row> _rows = [];
  int _next = 0;

  /// The sample other side starts «يكتب الآن» and answers after this long;
  /// null = stays silent (tests).
  Duration? replyAfter = const Duration(seconds: 4);
  final Set<String> _typing = {};

  Member? get _me {
    final u = b.auth.current.user;
    if (u == null || u.isDeveloper) return null;
    final all = b.membersT.values;
    return all.where((m) => m.userId == u.id || m.email.toLowerCase() == u.email.toLowerCase()).firstOrNull ??
        all.where((m) => m.role == u.role).firstOrNull;
  }

  bool _allowed(Member a, Member c) =>
      a.id != c.id && a.active && c.active && canChat(a.role, c.role, sameBranch: b.branches == null || b.branches!.of(a.id) == b.branches!.of(c.id));

  static bool _between(_Row r, String a, String c) => (r.from == a && r.to == c) || (r.from == c && r.to == a);

  /// Conversations whose last message is older than [chatLifetime] go whole.
  bool _drop() {
    final now = b.clock.now();
    String key(_Row r) => r.from.compareTo(r.to) < 0 ? '${r.from}|${r.to}' : '${r.to}|${r.from}';
    final last = <String, DateTime>{};
    for (final r in _rows) {
      final t = last[key(r)];
      if (t == null || r.at.isAfter(t)) last[key(r)] = r.at;
    }
    final before = _rows.length;
    _rows.removeWhere((r) => !now.isBefore(last[key(r)]!.add(chatLifetime)));
    return _rows.length != before;
  }

  List<ChatContact> _contacts() {
    final me = _me;
    if (me == null) return const [];
    _drop();
    return [
      for (final m in b.membersT.values)
        if (_allowed(me, m))
          ChatContact(
            id: m.id,
            name: m.displayName.isEmpty ? m.email : m.displayName,
            role: m.role,
            branch: m.role == Role.owner || b.branches == null ? '' : BranchStore.names[b.branches!.of(m.id)] ?? '',
            messages: [
              for (final r in _rows)
                if (_between(r, me.id, m.id)) ChatMessage(id: r.id, mine: r.from == me.id, at: r.at, text: r.text, photo: r.photo, voice: r.voice, seen: r.read, replyTo: r.replyTo),
            ],
            unread: _rows.where((r) => r.from == m.id && r.to == me.id && !r.read).length,
            typing: _typing.contains('${m.id}|${me.id}'),
          ),
    ];
  }

  @override
  Stream<List<ChatContact>> watch() => b.hub.watch(_contacts);

  @override
  Future<void> send(String to, {String text = '', Uint8List? photo, SupportMedia? voice, String? replyTo}) async {
    final me = _me, peer = b.membersT[to];
    if (me == null || peer == null || !_allowed(me, peer)) throw DataException.permission;
    final t = text.trim();
    if ((t.isEmpty && photo == null && voice == null) || t.length > chatMaxLength) throw const DataException('invalid', 'الرسالة فارغة أو طويلة جداً');
    _drop();
    _rows.add(_Row('c${_next++}', me.id, to, b.clock.now(), t, photo, voice: voice, replyTo: replyTo));
    b.changed();
    _answerLater(me.id, to);
  }

  void _answerLater(String me, String peer) {
    final after = replyAfter;
    if (after == null || !_typing.add('$peer|$me')) return;
    for (final r in _rows) {
      if (r.from == me && r.to == peer) r.read = true;
    }
    b.changed();
    Timer(after, () {
      _typing.remove('$peer|$me');
      _rows.add(_Row('c${_next++}', peer, me, b.clock.now(), 'تمام، وصلت.', null));
      b.changed();
    });
  }

  @override
  Future<void> markRead(String peer) async {
    final me = _me;
    if (me == null) return;
    var changed = false;
    for (final r in _rows) {
      if (!r.read && r.from == peer && r.to == me.id) r.read = changed = true;
    }
    if (changed) b.changed();
  }

  @override
  void typing(String peer) {}

  @override
  void focus(String? peer) {}

  @override
  void purge() {
    if (_drop()) b.changed();
  }

  /// Sample conversations between the owner and two of the staff.
  void seed() {
    final owner = b.membersT.values.where((m) => m.role == Role.owner).firstOrNull;
    if (owner == null) return;
    final now = b.clock.now();
    void add(String from, String to, int minutes, String text, {bool read = true}) =>
        _rows.add(_Row('c${_next++}', from, to, now.subtract(Duration(minutes: minutes)), text, null, read: read));
    add(owner.id, 'm-mgr1', 70, 'هل وصلت البضاعة؟');
    add('m-mgr1', owner.id, 55, 'وصلت البضاعة.');
    add('m1', owner.id, 12, 'وصل زبون يريد هذا الموديل، هل هو متوفر؟', read: false);
  }
}
