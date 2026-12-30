/// What the chat of «الدعم الفني» is made of: a bubble that opens its picture
/// and is pulled aside to answer it, the bars of a recording and the bar one
/// writes in.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/support_chat/mic_recorder.dart' show voiceMime;
import 'package:material_ui/material_ui.dart';

import '../settings/widgets/kit.dart' show showToast;

/// One message as a bubble shows it.
class ChatItem {
  const ChatItem({required this.id, required this.mine, required this.time, this.text = '', this.photo, this.voice, this.loading = false, this.seen, this.replyTo});
  final String id;
  final bool mine;
  final String time;
  final String text;
  final Uint8List? photo;
  final SupportMedia? voice;

  /// Its picture or recording is still on the way.
  final bool loading;

  /// Of my messages: read by the other side; null = no mark.
  final bool? seen;
  final String? replyTo;

  String get summary => voice != null ? 'رسالة صوتية' : (text.isEmpty ? 'صورة' : text);
}

// ---------------------------------------------------------------- picture

/// The picture over the whole screen: pinch to zoom, pull down or ✕ to close.
Future<void> openPhoto(BuildContext context, Uint8List bytes) => Navigator.of(context, rootNavigator: true).push(
  PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.black,
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 140),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    pageBuilder: (_, _, _) => _PhotoPage(bytes),
  ),
);

class _PhotoPage extends StatefulWidget {
  const _PhotoPage(this.bytes);
  final Uint8List bytes;
  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> {
  final _zoom = TransformationController();
  double _down = 0;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picture = InteractiveViewer(
      transformationController: _zoom,
      maxScale: 5,
      onInteractionEnd: (_) => setState(() {}),
      child: SizedBox.expand(child: Image.memory(widget.bytes, fit: BoxFit.contain, gaplessPlayback: true)),
    );
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
    return Material(
      key: const ValueKey('photoPage'),
      color: Colors.black,
      child: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              // A zoomed picture is moved around instead.
              onVerticalDragUpdate: zoomed ? null : (d) => setState(() => _down = math.max(0, _down + d.delta.dy)),
              onVerticalDragEnd: zoomed ? null : (d) => _down > 90 || (d.primaryVelocity ?? 0) > 700 ? Navigator.of(context).maybePop() : setState(() => _down = 0),
              child: Transform.translate(offset: Offset(0, _down), child: picture),
            ),
            PositionedDirectional(
              top: 6,
              start: 6,
              child: IconButton(
                key: const ValueKey('photoClose'),
                tooltip: 'إغلاق',
                style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white, fixedSize: const Size(46, 46)),
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- sound

/// «0:07», «12:40».
String clockOf(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Bars of these heights (0..1), those before [played] in [on].
class WaveBars extends StatelessWidget {
  const WaveBars(this.levels, {super.key, required this.color, Color? on, this.played = 0}) : on = on ?? color;
  final List<double> levels;
  final Color color, on;

  /// How much was heard, 0..1.
  final double played;

  /// For a recording with no shape kept.
  static const _plain = [6, 12, 9, 18, 14, 8, 20, 11, 16, 7, 13, 19, 10, 15, 8, 12, 6, 14, 9, 7];

  static List<double> of(SupportMedia m) => m.wave.isEmpty ? [for (final h in _plain) h / 20] : [for (final c in m.wave.split('')) int.parse(c, radix: 16) / 15];

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 24,
    child: CustomPaint(painter: _WavePainter(levels, color, on, played, Directionality.of(context) == TextDirection.rtl), size: Size.infinite),
  );
}

class _WavePainter extends CustomPainter {
  const _WavePainter(this.levels, this.color, this.on, this.played, this.rtl);
  final List<double> levels;
  final Color color, on;
  final double played;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (levels.isEmpty) return;
    final step = size.width / levels.length, w = math.min(3.0, step * .62);
    for (var i = 0; i < levels.length; i++) {
      final h = 3 + levels[i].clamp(0, 1) * (size.height - 3);
      final x = (rtl ? levels.length - 1 - i : i) * step + step / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, size.height / 2), width: w, height: h), Radius.circular(w / 2)),
        Paint()..color = (i + .5) / levels.length <= played ? on : color,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter o) => o.levels != levels || o.played != played || o.color != color || o.on != on || o.rtl != rtl;
}

/// The last few seconds of the voice while it is recorded.
class LiveWave extends StatefulWidget {
  const LiveWave(this.levels, {super.key, required this.color});
  final Stream<double> levels;
  final Color color;
  @override
  State<LiveWave> createState() => _LiveWaveState();
}

class _LiveWaveState extends State<LiveWave> {
  static const _bars = 36;
  List<double> _heard = List.filled(_bars, 0);
  StreamSubscription<double>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.levels.listen((v) => setState(() => _heard = [..._heard.skip(1), v]));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WaveBars(_heard, color: widget.color);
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
  double _played = 0;
  late final _levels = WaveBars.of(widget.media);

  Future<void> _toggle() async {
    var p = _player;
    if (p == null) {
      p = _player = AudioPlayer();
      p.onPlayerStateChanged.listen((s) {
        if (mounted) setState(() => (_playing = s == PlayerState.playing, _played = s == PlayerState.completed ? 0 : _played));
      });
      p.onPositionChanged.listen((at) {
        final all = widget.media.length.inMilliseconds;
        if (mounted && _playing && all > 0) setState(() => _played = (at.inMilliseconds / all).clamp(0, 1));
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
      if (mounted) showToast(context, 'تعذّر تشغيل التسجيل');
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
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: _toggle,
          child: CircleAvatar(radius: 17, backgroundColor: ink.withValues(alpha: .16), child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: ink)),
        ),
        const SizedBox(width: 10),
        SizedBox(width: 140, child: WaveBars(_levels, color: ink.withValues(alpha: _played > 0 ? .35 : .7), on: ink, played: _played)),
        const SizedBox(width: 10),
        Text(clockOf(widget.media.length), style: TextStyle(color: ink, fontSize: 12)),
      ],
    );
  }
}

// ---------------------------------------------------------------- bubbles

/// The words, picture or recording being answered, inside a bubble or above
/// the field.
class QuoteBox extends StatelessWidget {
  const QuoteBox(this.text, {super.key, required this.ink, required this.bar, this.photo});
  final String text;
  final Color ink, bar;
  final Uint8List? photo;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: Container(
      color: ink.withValues(alpha: .08),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3, color: bar),
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: .8), fontSize: 12.5, height: 1.4)),
              ),
            ),
            const SizedBox(width: 8),
            if (photo case final p?) Image.memory(p, width: 40, fit: BoxFit.cover, gaplessPlayback: true),
          ],
        ),
      ),
    ),
  );
}

/// Pulls a bubble one way only; the other way is left to the page under it.
class _ReplyDrag extends HorizontalDragGestureRecognizer {
  double way = 1;

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      super.hasSufficientGlobalDistanceToAccept(pointerDeviceKind, deviceTouchSlop) && globalDistanceMoved * way > 0;
}

/// How wide a bubble may grow: more on a tablet or a computer.
double _bubbleWidth(BuildContext context) => MediaQuery.sizeOf(context).width >= 900 ? 420 : 290;

/// A computer's keyboard: Enter sends, Shift+Enter makes a new line.
bool get _enterSends => const {TargetPlatform.windows, TargetPlatform.macOS, TargetPlatform.linux}.contains(defaultTargetPlatform);

class ChatBubble extends StatefulWidget {
  const ChatBubble(this.m, {super.key, required this.color, required this.ink, this.border, this.answered, this.onReply, this.selected = false, this.onSelect});
  final ChatItem m;
  final Color color, ink;
  final Color? border;

  /// The message this one answers, when it is still there.
  final ChatItem? answered;

  /// Null = answering is not offered here.
  final VoidCallback? onReply;

  /// Its button («رد») is shown.
  final bool selected;
  final VoidCallback? onSelect;

  @override
  State<ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<ChatBubble> {
  static const _far = 52.0;
  double _dx = 0;

  /// The other way than a page goes back: to the right in Arabic.
  double get _way => Directionality.of(context) == TextDirection.rtl ? 1 : -1;

  void _end() {
    if (_dx.abs() >= _far) widget.onReply!();
    setState(() => _dx = 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop, m = widget.m, ink = widget.ink;
    final faint = ink.withValues(alpha: .7);
    const big = Radius.circular(20), tail = Radius.circular(5);
    final side = m.mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd;
    final words = m.text;
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: _bubbleWidth(context)),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 7),
      decoration: BoxDecoration(
        color: widget.color,
        border: widget.border == null ? null : Border.all(color: widget.border!, width: .5),
        borderRadius: BorderRadiusDirectional.only(topStart: big, topEnd: big, bottomStart: m.mine ? tail : big, bottomEnd: m.mine ? big : tail),
      ),
      child: IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (m.replyTo != null) ...[
              QuoteBox(widget.answered?.summary ?? 'رسالة محذوفة', ink: ink, bar: widget.color == c.primary ? ink : c.primary, photo: widget.answered?.photo),
              const SizedBox(height: 6),
            ],
            if (m.loading) Center(child: Padding(padding: const EdgeInsets.all(8), child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: faint)))),
            if (m.photo case final p?)
              GestureDetector(
                key: ValueKey('photo_${m.id}'),
                onTap: () => openPhoto(context, p),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(p, height: 180, width: 220, fit: BoxFit.cover, gaplessPlayback: true, semanticLabel: 'صورة'),
                ),
              ),
            if (m.voice case final v?) VoiceBar(v, ink: ink),
            if (words.isNotEmpty) ...[
              if (m.photo != null) const SizedBox(height: 4),
              Text(words, textDirection: _directionOf(words), style: TextStyle(color: ink, fontSize: 15, height: 1.55)),
            ],
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(m.time, style: TextStyle(color: faint, fontSize: 10.5)),
                if (m.seen case final seen?) ...[
                  const SizedBox(width: 4),
                  Icon(seen ? Icons.done_all_rounded : Icons.done_rounded, size: 14, color: widget.color == c.primary ? faint : (seen ? c.ok : c.label), semanticLabel: seen ? 'قُرئت' : 'أُرسلت'),
                ],
              ],
            ),
          ],
        ),
      ),
    );
    final canPick = widget.onSelect != null && widget.onReply != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: canPick ? widget.onSelect : null,
            child: RawGestureDetector(
              gestures: {
                if (widget.onReply != null)
                  _ReplyDrag: GestureRecognizerFactoryWithHandlers<_ReplyDrag>(
                    _ReplyDrag.new,
                    (r) => r
                      ..way = _way
                      ..onUpdate = (d) {
                        final was = _dx.abs() >= _far;
                        setState(() => _dx = ((_dx + d.delta.dx) * _way).clamp(0, _far + 14) * _way);
                        if (!was && _dx.abs() >= _far) HapticFeedback.selectionClick();
                      }
                      ..onEnd = ((_) => _end())
                      ..onCancel = (() => setState(() => _dx = 0)),
                  ),
              },
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (_dx != 0)
                    Positioned(
                      left: _dx > 0 ? 6 : null,
                      right: _dx < 0 ? 6 : null,
                      child: Opacity(opacity: (_dx.abs() / _far).clamp(0, 1), child: Icon(Icons.reply_rounded, color: c.primary)),
                    ),
                  AnimatedContainer(
                    duration: Duration(milliseconds: _dx == 0 ? 160 : 0),
                    curve: Curves.easeOut,
                    transform: Matrix4.translationValues(_dx, 0, 0),
                    alignment: side,
                    child: bubble,
                  ),
                ],
              ),
            ),
          ),
          if (widget.selected && canPick)
            Align(
              alignment: side,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _Action('reply', Icons.reply_rounded, 'رد', widget.onReply!),
              ),
            ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.id, this.icon, this.label, this.onPressed);
  final String id, label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: ValueKey('act_$id'),
    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 16), shape: const StadiumBorder(), foregroundColor: context.shop.value, side: BorderSide(color: context.shop.line, width: .8)),
    onPressed: onPressed,
    icon: Icon(icon, size: 17),
    label: Text(label, style: const TextStyle(fontSize: 13)),
  );
}

/// Words run the way their own first letter does, whatever the app's language.
TextDirection _directionOf(String s) {
  for (final r in s.runes) {
    if ((r >= 0x0590 && r <= 0x08FF) || (r >= 0xFB1D && r <= 0xFEFC)) return TextDirection.rtl;
    if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A) || (r >= 0xC0 && r < 0x0590) || r >= 0x0900) return TextDirection.ltr;
  }
  return TextDirection.rtl;
}

// ---------------------------------------------------------------- writing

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
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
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

/// What one writes in: a rounded field and one round button. The microphone is
/// that button while there is nothing to send, and moves into the field once
/// there is. Keys start with [name].
class ChatComposer extends StatefulWidget {
  const ChatComposer({super.key, required this.name, required this.onSend, this.recorder, this.onPickPhoto, this.onTyping, this.maxLength = 2000, this.reply, this.onCancelReply});
  final String name;

  /// Sends one message; false = it did not go and stays in the field.
  final Future<bool> Function(String text, Uint8List? photo, SupportMedia? voice) onSend;

  /// Null = no recordings here.
  final VoiceRecorder? recorder;

  /// Null = no pictures here.
  final Future<Uint8List?> Function()? onPickPhoto;
  final VoidCallback? onTyping;
  final int maxLength;

  /// The message being answered.
  final ChatItem? reply;
  final VoidCallback? onCancelReply;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  final _text = TextEditingController();
  late final _field = FocusNode(
    onKeyEvent: (_, e) {
      final enter = e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter;
      // While a word is still being composed Enter belongs to the keyboard.
      if (!_enterSends || !enter || HardwareKeyboard.instance.isShiftPressed || _text.value.composing.isValid) return KeyEventResult.ignored;
      if (e is KeyDownEvent && !_busy) unawaited(_send());
      return KeyEventResult.handled;
    },
  );
  Uint8List? _photo;
  VoiceRecorder? _rec;
  Timer? _tick;
  int _seconds = 0;
  bool _busy = false;

  ValueKey<String> _key(String s) => ValueKey('${widget.name}$s');
  bool get _empty => _text.text.trim().isEmpty && _photo == null;

  @override
  void didUpdateWidget(ChatComposer old) {
    super.didUpdateWidget(old);
    if (widget.reply != null && widget.reply?.id != old.reply?.id) _field.requestFocus();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _rec?.cancel();
    _text.dispose();
    _field.dispose();
    super.dispose();
  }

  Future<T?> _try<T>(Future<T> Function() f, String failed) async {
    setState(() => _busy = true);
    try {
      return await f();
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } on Exception {
      if (mounted) showToast(context, failed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return null;
  }

  Future<bool> _send() async {
    if (_empty) return false;
    final sent = await _try(() => widget.onSend(_text.text.trim(), _photo, null), 'تعذّر الإرسال') ?? false;
    if (sent && mounted) {
      _text.clear();
      setState(() => _photo = null);
    }
    return sent;
  }

  Future<void> _pick() async {
    final bytes = await _try(widget.onPickPhoto!, 'تعذّر فتح الصورة');
    if (bytes != null && mounted) setState(() => _photo = bytes);
  }

  Future<void> _record() async {
    final rec = widget.recorder!;
    final on = await _try(() async {
      await rec.start();
      return true;
    }, 'تعذّر التسجيل، حاول مرة أخرى');
    if (on != true) return;
    if (!mounted) return rec.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _seconds++));
    setState(() => (_rec = rec, _seconds = 0));
  }

  Future<void> _stop({required bool send}) async {
    final rec = _rec;
    if (rec == null) return;
    _tick?.cancel();
    setState(() => _rec = null);
    if (!send) return rec.cancel();
    final voice = await _try(rec.stop, 'تعذّر التسجيل، حاول مرة أخرى');
    if (voice == null) return;
    // As in WhatsApp: the picture with its words, then the recording.
    if (!_empty && !await _send()) return;
    if (mounted) await _try(() => widget.onSend('', null, voice), 'تعذّر الإرسال');
  }

  Widget _round(String key, IconData icon, String tip, VoidCallback? onTap) {
    final c = context.shop;
    return IconButton.filled(
      key: _key(key),
      tooltip: tip,
      onPressed: onTap,
      icon: Icon(icon, size: 22),
      style: IconButton.styleFrom(fixedSize: const Size(48, 48), backgroundColor: c.primary, foregroundColor: c.onPrimary, disabledBackgroundColor: c.primary.withValues(alpha: .6), disabledForegroundColor: c.onPrimary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop, rec = _rec;
    final pill = BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(26), border: Border.all(color: c.line, width: .5));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.reply case final r?)
          Padding(
            key: _key('Reply'),
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(child: QuoteBox(r.summary, ink: c.value, bar: c.primary, photo: r.photo)),
                IconButton(key: _key('ReplyOff'), tooltip: 'إلغاء الرد', onPressed: widget.onCancelReply, icon: Icon(Icons.close_rounded, color: c.label)),
              ],
            ),
          ),
        if (_photo case final p?) PendingPhoto(p, key: _key('Pending'), onRemove: () => setState(() => _photo = null)),
        if (rec != null)
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 48,
                  decoration: pill,
                  child: Row(
                    children: [
                      IconButton(key: _key('Discard'), tooltip: 'حذف', onPressed: () => _stop(send: false), icon: Icon(Icons.delete_outline_rounded, color: c.danger)),
                      Icon(Icons.circle, size: 9, color: c.danger),
                      const SizedBox(width: 8),
                      Text(clockOf(Duration(seconds: _seconds)), textDirection: TextDirection.ltr, style: TextStyle(color: c.value, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 14),
                      Expanded(child: LiveWave(rec.levels, key: _key('Wave'), color: c.primary)),
                      const SizedBox(width: 16),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _round('SendVoice', Icons.send_rounded, 'إرسال', () => _stop(send: true)),
            ],
          )
        else
          Row(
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
                          key: _key('Text'),
                          controller: _text,
                          focusNode: _field,
                          minLines: 1,
                          maxLines: 5,
                          maxLength: widget.maxLength,
                          onChanged: (v) {
                            setState(() {});
                            if (v.trim().isNotEmpty) widget.onTyping?.call();
                          },
                          decoration: InputDecoration(
                            hintText: _photo == null ? 'رسالة…' : 'أضف تعليقاً…',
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
                      if (widget.recorder != null && !_empty)
                        IconButton(key: _key('MicBeside'), tooltip: 'رسالة صوتية', onPressed: _busy ? null : _record, icon: Icon(Icons.mic_none_rounded, color: c.label)),
                      if (widget.onPickPhoto != null)
                        IconButton(key: _key('Photo'), tooltip: 'صورة', onPressed: _busy ? null : _pick, icon: Icon(Icons.photo_outlined, color: c.label))
                      else
                        const SizedBox(width: 14),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (widget.recorder != null && _empty)
                _round('Mic', Icons.mic_rounded, 'رسالة صوتية', _busy ? null : _record)
              else
                _round('Send', Icons.send_rounded, 'إرسال', _busy ? null : _send),
            ],
          ),
      ],
    );
  }
}
