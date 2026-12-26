/// «المراسلة» (2026-12-26): the owner and a branch manager with their staff.
/// Staff never message each other. A conversation, photos included, is
/// deleted [chatLifetime] after its last message.
library;

import 'package:gold_core/gold_core.dart' show tr;
import 'dart:typed_data';

import '../models/records.dart';
import '../support_chat/support_chat.dart' show SupportMedia, SupportMediaKind;

const chatLifetime = Duration(hours: 24);

/// Longest text of one message.
const chatMaxLength = 2000;

/// The owner writes to everyone; a manager to the owner and to the staff of
/// their own branch; staff only to those two.
bool canChat(Role a, Role b, {required bool sameBranch}) {
  if (a == Role.owner || b == Role.owner) return a != b;
  return sameBranch && (a == Role.manager) != (b == Role.manager);
}

class ChatMessage {
  const ChatMessage({required this.id, required this.mine, required this.at, this.text = '', this.photo, this.voice, this.seen = false, this.kind, this.length = Duration.zero, this.replyTo});
  final String id;
  final bool mine;
  final DateTime at;
  final String text;
  final Uint8List? photo;

  /// A recording; null = not a voice message.
  final SupportMedia? voice;

  /// 'image' or 'voice' of a message whose file is still on the server.
  final String? kind;

  /// Length of that recording.
  final Duration length;

  bool get isVoice => voice != null || kind == 'voice';
  bool get loading => kind != null && photo == null && voice == null;

  /// Of my messages: the other side has read it.
  final bool seen;

  /// The message this one answers.
  final String? replyTo;

  /// What the list shows under the name.
  String get summary => isVoice ? tr('رسالة صوتية') : (text.isEmpty ? tr('صورة') : text);
}

/// One person I may write to, with what is open between us.
class ChatContact {
  const ChatContact({required this.id, required this.name, required this.role, this.branch = '', this.messages = const [], this.unread = 0, this.typing = false, this.support = false});
  final String id;
  final String name;
  final Role role;

  /// «الدعم الفني»: the developer wrote to this employee (v182). Opens
  /// SupportChatPage and is not deleted after [chatLifetime].
  final bool support;

  /// Branch name; empty for the owner or a shop without branches.
  final String branch;

  /// Oldest first.
  final List<ChatMessage> messages;
  final int unread;

  /// They are writing to me now.
  final bool typing;

  ChatMessage? get last => messages.isEmpty ? null : messages.last;

  /// When the conversation is deleted; null = nothing open.
  DateTime? get closesAt => support ? null : last?.at.add(chatLifetime);
}

abstract interface class ChatService {
  Stream<List<ChatContact>> watch();

  /// Throws [DataException] when empty, too long or not allowed.
  Future<void> send(String to, {String text = '', Uint8List? photo, SupportMedia? voice, String? replyTo});

  Future<void> markRead(String peer);

  /// I am writing to [peer] now.
  void typing(String peer);

  /// The conversation on screen; null = none.
  void focus(String? peer);

  /// Deletes the conversations whose time is over.
  void purge();
}

/// The answer of `chat_state` (v179). Times move to this device's clock
/// ([now]), so a wrong phone clock does not change the countdown.
List<ChatContact> parseChatState(Map<String, Object?> r, {required DateTime now, Map<String, SupportMedia> files = const {}}) {
  final shift = now.difference(DateTime.parse(r['now'] as String));
  return [
    for (final p in (r['people'] as List).cast<Map>())
      () {
        final messages = [
          for (final m in (p['messages'] as List).cast<Map>())
            () {
              final file = files[m['id']];
              return ChatMessage(
                id: m['id'] as String,
                mine: m['mine'] == true,
                at: DateTime.parse(m['at'] as String).add(shift).toLocal(),
                text: '${m['body'] ?? ''}',
                kind: m['kind'] as String?,
                length: Duration(seconds: (m['seconds'] as num? ?? 0).toInt()),
                photo: file?.kind == SupportMediaKind.image ? file!.bytes : null,
                voice: file?.kind == SupportMediaKind.voice ? file : null,
                seen: m['read'] == true,
                replyTo: m['reply'] as String?,
              );
            }(),
        ];
        return ChatContact(
          id: p['id'] as String,
          name: '${p['name']}',
          role: Role.fromKey('${p['role']}'),
          typing: p['typing'] == true,
          messages: messages,
          unread: messages.where((m) => !m.mine && !m.seen).length,
        );
      }(),
  ];
}
