/// «المراسلة» (2026-12-26): the owner and a branch manager with their staff.
/// Staff never message each other. A conversation, photos included, is
/// deleted [chatLifetime] after its last message.
library;

import 'dart:typed_data';

import '../models/records.dart';

const chatLifetime = Duration(hours: 24);

/// Longest voice message.
const chatMaxVoice = Duration(minutes: 2);

/// Longest text of one message.
const chatMaxLength = 2000;

/// The owner writes to everyone; a manager to the owner and to the staff of
/// their own branch; staff only to those two.
bool canChat(Role a, Role b, {required bool sameBranch}) {
  if (a == Role.owner || b == Role.owner) return a != b;
  return sameBranch && (a == Role.manager) != (b == Role.manager);
}

class ChatMessage {
  const ChatMessage({required this.id, required this.mine, required this.at, this.text = '', this.photo, this.voice, this.seen = false});
  final String id;
  final bool mine;
  final DateTime at;
  final String text;
  final Uint8List? photo;

  /// Length of a voice message; null = not one. The demo keeps no sound.
  final Duration? voice;

  /// Of my messages: the other side has read it.
  final bool seen;

  /// What the list shows under the name.
  String get summary => voice != null ? 'رسالة صوتية' : (text.isEmpty ? 'صورة' : text);
}

/// One person I may write to, with what is open between us.
class ChatContact {
  const ChatContact({required this.id, required this.name, required this.role, this.branch = '', this.messages = const [], this.unread = 0, this.typing = false});
  final String id;
  final String name;
  final Role role;

  /// Branch name; empty for the owner or a shop without branches.
  final String branch;

  /// Oldest first.
  final List<ChatMessage> messages;
  final int unread;

  /// They are writing to me now.
  final bool typing;

  ChatMessage? get last => messages.isEmpty ? null : messages.last;

  /// When the conversation is deleted; null = nothing open.
  DateTime? get closesAt => last?.at.add(chatLifetime);
}

abstract interface class ChatService {
  Stream<List<ChatContact>> watch();

  /// Throws [DataException] when empty, too long or not allowed.
  Future<void> send(String to, {String text = '', Uint8List? photo, Duration? voice});

  Future<void> markRead(String peer);

  /// Deletes the conversations whose time is over.
  void purge();
}
