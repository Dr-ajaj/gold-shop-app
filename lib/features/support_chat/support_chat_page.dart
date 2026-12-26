/// «راسل الدعم» (2026-12-10): the shop owner's thread with the developer.
/// Online only; the developer answers from «قاعدة البيانات».
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:gold_shop_app/data/support_chat/mic_recorder.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/domain/dates.dart';
import '../settings/widgets/kit.dart';

class SupportChatPage extends ConsumerStatefulWidget {
  const SupportChatPage({super.key});

  @override
  ConsumerState<SupportChatPage> createState() => _SupportChatPageState();
}

class _SupportChatPageState extends ConsumerState<SupportChatPage> {
  final _text = TextEditingController();
  List<SupportMessage>? _msgs;
  String? _error;
  bool _busy = false;
  SupportMedia? _photo;

  /// The recorder while recording.
  VoiceRecorder? _rec;
  Timer? _tick;
  Duration _length = Duration.zero;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _rec?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final svc = ref.read(supportChatProvider);
    if (svc == null) {
      setState(() => _error = tx('الميزة غير متوفرة في هذه النسخة', 'الميزة غير متوفرة في هذه النسخة'));
      return;
    }
    try {
      final m = await svc.thread();
      if (mounted) setState(() => (_msgs = m, _error = null));
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if ((body.isEmpty && _photo == null) || _busy) return;
    if (body.length > supportMaxLength) {
      showToast(context, tx('الرسالة طويلة جداً (الحد ${fCount(supportMaxLength)} حرف)', tr('الرسالة طويلة جداً (الحد {0} حرف)', [fCount(supportMaxLength)])));
      return;
    }
    if (await _deliver(body, _photo)) {
      _text.clear();
      if (mounted) setState(() => _photo = null);
    }
  }

  Future<bool> _deliver(String body, SupportMedia? media) async {
    setState(() => _busy = true);
    try {
      await ref.read(supportChatProvider)!.send(body, media: media);
      await _load();
      return true;
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPhoto() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (mounted) setState(() => _photo = SupportMedia.image(bytes));
  }

  Future<void> _record(VoiceRecorder rec) async {
    try {
      await rec.start();
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
      return;
    }
    if (!mounted) return rec.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _length += const Duration(seconds: 1)));
    setState(() => (_rec = rec, _length = Duration.zero));
  }

  Future<void> _endRecording({required bool send}) async {
    final rec = _rec;
    if (rec == null) return;
    _tick?.cancel();
    setState(() => _rec = null);
    if (!send) return rec.cancel();
    try {
      final voice = await rec.stop();
      // As in WhatsApp: the picture with its words, then the recording.
      if (_photo != null || _text.text.trim().isNotEmpty) await _send();
      await _deliver('', voice);
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  /// The bar at the bottom: a rounded field and one round button. The
  /// microphone is that button while there is nothing to send, and moves into
  /// the field next to the picture button once there is.
  Widget _composer(BuildContext context) {
    final c = context.shop;
    final rec = ref.watch(supportChatProvider)?.recorder;
    final empty = _text.text.trim().isEmpty && _photo == null;
    Widget round(String key, IconData icon, VoidCallback? onTap) => Material(
      key: ValueKey(key),
      color: c.primary,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: SizedBox.square(dimension: 48, child: Icon(icon, size: 22, color: Theme.of(context).colorScheme.onPrimary))),
    );
    final pill = BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(26), border: Border.all(color: c.line, width: .5));
    if (_rec != null) {
      return Row(
        children: [
          Expanded(
            child: Container(
              height: 48,
              decoration: pill,
              child: Row(
                children: [
                  IconButton(key: const ValueKey('supRecCancel'), onPressed: () => _endRecording(send: false), icon: Icon(Icons.delete_outline_rounded, color: c.danger)),
                  Icon(Icons.circle, size: 9, color: c.danger),
                  const SizedBox(width: 8),
                  Text(clockOf(_length), style: TextStyle(color: c.value, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 14),
                  Expanded(child: _Wave(color: c.line)),
                  const SizedBox(width: 16),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          round('supRecSend', Icons.send_rounded, _busy ? null : () => _endRecording(send: true)),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: pill,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const SizedBox(width: 18),
                Expanded(
                  child: TextField(
                    key: const ValueKey('supText'),
                    controller: _text,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: supportMaxLength,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: _photo == null ? tr('رسالة…') : tr('أضف تعليقاً…'),
                      counterText: '',
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
                if (rec != null && !empty)
                  IconButton(key: const ValueKey('supMicInField'), tooltip: tr('رسالة صوتية'), onPressed: _busy ? null : () => _record(rec), icon: Icon(Icons.mic_none_rounded, color: c.label)),
                if (rec != null)
                  IconButton(key: const ValueKey('supPhoto'), onPressed: _busy ? null : _pickPhoto, icon: Icon(Icons.photo_outlined, color: c.label))
                else
                  const SizedBox(width: 18),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (rec != null && empty)
          round('supMic', Icons.mic_rounded, _busy ? null : () => _record(rec))
        else
          round('supSend', Icons.send_rounded, _busy ? null : _send),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final msgs = _msgs;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: true,
        toolbarHeight: 60,
        scrolledUnderElevation: 0,
        shape: Border(bottom: BorderSide(color: c.line, width: .5)),
        leading: IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.chevron_left, color: c.primaryPress)),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(radius: 17, backgroundColor: c.soft, child: Icon(Icons.support_agent_rounded, size: 20, color: c.primaryPress)),
            const SizedBox(width: 10),
            Text(tr('الدعم الفني'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [IconButton(key: const ValueKey('supReload'), onPressed: _busy ? null : _load, icon: Icon(Icons.refresh_rounded, color: c.label))],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Expanded(
                  child: _error != null
                      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: c.danger))))
                      : msgs == null
                      ? const Center(child: CircularProgressIndicator())
                      : msgs.isEmpty
                      ? Center(child: Icon(Icons.forum_outlined, size: 56, color: c.line))
                      // Newest at the bottom, where the list opens.
                      : ListView.builder(
                          reverse: true,
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                          itemCount: msgs.length,
                          itemBuilder: (context, i) {
                            final n = msgs.length - 1 - i;
                            final day = ymdOf(msgs[n].at);
                            final first = n == 0 || ymdOf(msgs[n - 1].at) != day;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (first)
                                  Center(
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(vertical: 10),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                      decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(12)),
                                      child: Text(day, style: TextStyle(color: c.label, fontSize: 11)),
                                    ),
                                  ),
                                _Bubble(msgs[n]),
                              ],
                            );
                          },
                        ),
                ),
                if (_photo case final p?)
                  PendingPhoto(p.bytes, key: const ValueKey('supPending'), onRemove: () => setState(() => _photo = null)),
                Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 10), child: _composer(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The picture waiting above the field until it is sent with its words.
class PendingPhoto extends StatelessWidget {
  const PendingPhoto(this.bytes, {super.key, required this.onRemove});
  final Uint8List bytes;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
        child: Stack(
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(bytes, width: 76, height: 104, fit: BoxFit.cover, alignment: Alignment.topCenter)),
            PositionedDirectional(
              top: 4,
              end: 4,
              child: GestureDetector(
                key: const ValueKey('supPhotoRemove'),
                onTap: onRemove,
                child: CircleAvatar(radius: 10, backgroundColor: c.value, child: Icon(Icons.close, size: 13, color: c.bg)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m);
  final SupportMessage m;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final mine = !m.fromDeveloper;
    final ink = mine ? Theme.of(context).colorScheme.onPrimary : c.value;
    final faint = ink.withValues(alpha: .7);
    const big = Radius.circular(20), tail = Radius.circular(5);
    return Align(
      // RTL: the owner's own messages on the start (right) side.
      alignment: mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 290),
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 7),
        decoration: BoxDecoration(
          color: mine ? c.primary : c.card,
          border: mine ? null : Border.all(color: c.line, width: .5),
          borderRadius: BorderRadiusDirectional.only(topStart: big, topEnd: big, bottomStart: mine ? tail : big, bottomEnd: mine ? big : tail),
        ),
        child: IntrinsicWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (m.media case final a?) ...[
                if (a.kind == SupportMediaKind.image)
                  ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(a.bytes, height: 180, fit: BoxFit.cover))
                else
                  VoiceBar(a, ink: ink),
              ],
              if (m.body.isNotEmpty) Text(m.body, style: TextStyle(color: ink, height: 1.5)),
              const SizedBox(height: 2),
              Text(hmOf(m.at), textAlign: TextAlign.end, style: TextStyle(color: faint, fontSize: 10.5)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A recording in a bubble: tap to hear it, tap again to pause.
class VoiceBar extends StatefulWidget {
  const VoiceBar(this.media, {super.key, required this.ink});
  final SupportMedia media;
  final Color ink;

  @override
  State<VoiceBar> createState() => _VoiceBarState();
}

class _VoiceBarState extends State<VoiceBar> {
  AudioPlayer? _player;
  bool _playing = false;

  Future<void> _toggle() async {
    var p = _player;
    if (p == null) {
      p = _player = AudioPlayer();
      p.onPlayerStateChanged.listen((s) {
        if (mounted) setState(() => _playing = s == PlayerState.playing);
      });
    }
    try {
      if (_playing) {
        await p.pause();
      } else if (p.state == PlayerState.paused) {
        await p.resume();
      } else {
        await p.play(BytesSource(widget.media.bytes, mimeType: voiceMime(widget.media.bytes)));
      }
    } catch (_) {
      if (mounted) showToast(context, tx('تعذّر تشغيل التسجيل', 'تعذّر تشغيل التسجيل'));
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = widget.ink;
    return Row(
      children: [
        GestureDetector(
          onTap: _toggle,
          child: CircleAvatar(radius: 17, backgroundColor: ink.withValues(alpha: .16), child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: ink)),
        ),
        const SizedBox(width: 10),
        SizedBox(width: 130, child: _Wave(color: ink.withValues(alpha: .7))),
        const SizedBox(width: 10),
        Text(clockOf(widget.media.length), style: TextStyle(color: ink, fontSize: 12)),
      ],
    );
  }
}

/// The bars of a recording.
class _Wave extends StatelessWidget {
  const _Wave({required this.color});
  final Color color;

  static const _heights = [6.0, 12.0, 9.0, 18.0, 14.0, 8.0, 20.0, 11.0, 16.0, 7.0, 13.0, 19.0, 10.0, 15.0, 8.0, 12.0, 6.0, 14.0, 9.0, 7.0];

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 22,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [for (final h in _heights) Container(width: 2.5, height: h, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)))],
    ),
  );
}

/// «0:07», «12:40».
String clockOf(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
