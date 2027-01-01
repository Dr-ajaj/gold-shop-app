/// «راسل الدعم» (2026-12-10): the shop owner's thread with the developer, or
/// (v182) an employee's own one after the developer wrote to them. Online only;
/// the developer answers from «قاعدة البيانات».
///
/// v201 (2026-12-29): a session first. «تواصل مع الدعم الفني» → «اطلب محادثة»
/// → waiting → the developer accepts and the chat opens by itself → he ends it
/// and «انتهت الجلسة، شكراً لك» shows (the conversation is gone). Nobody within
/// 30 minutes → «الدعم غير متاح الآن» with «إعادة المحاولة».
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/chat_kit.dart';
import '../chat/chat_providers.dart';
import '../settings/domain/dates.dart';
import '../settings/widgets/kit.dart';
import 'support_notice.dart';

class SupportChatPage extends ConsumerStatefulWidget {
  const SupportChatPage({super.key, this.pane = false});

  /// Beside the list of «المراسلة»: no way back of its own.
  final bool pane;

  @override
  ConsumerState<SupportChatPage> createState() => _SupportGateState();
}

/// The app bar of every step: the same title, so the chat opens in place.
PreferredSizeWidget _supportBar(BuildContext context, {required bool pane, List<Widget> actions = const []}) {
  final c = context.shop;
  return AppBar(
    automaticallyImplyLeading: false,
    centerTitle: true,
    toolbarHeight: 60,
    scrolledUnderElevation: 0,
    backgroundColor: c.bg,
    shape: Border(bottom: BorderSide(color: c.line, width: .5)),
    leading: pane ? null : IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.chevron_left, color: c.primaryPress)),
    title: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(radius: 17, backgroundColor: c.soft, child: Icon(Icons.support_agent_rounded, size: 20, color: c.primaryPress)),
        const SizedBox(width: 10),
        Text(tr('الدعم الفني'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      ],
    ),
    actions: actions,
  );
}

class _SupportGateState extends ConsumerState<SupportChatPage> {
  SupportSession? _s;
  String? _error;
  bool _busy = false, _asking = false;
  Timer? _poll;
  final _subject = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (ref.read(supportSessionsProvider) == null) return;
    _look();
    // The developer's «قبول» / «إنهاء» show up by themselves.
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _look(quiet: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _subject.dispose();
    super.dispose();
  }

  Future<void> _look({bool quiet = false}) async {
    if (_asking || _busy) return;
    _asking = true;
    try {
      final s = await ref.read(supportSessionsProvider)!.state();
      if (mounted) setState(() => (_s = s, _error = null));
      _tell(s);
    } on DataException catch (e) {
      if (mounted && (!quiet || _s == null)) setState(() => _error = e.messageAr);
    } finally {
      _asking = false;
    }
  }

  Future<void> _do(Future<SupportSession> Function(SupportSessionService s) f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final s = await f(ref.read(supportSessionsProvider)!);
      if (mounted) setState(() => (_s = s, _error = null));
      _tell(s);
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The notice of «قبول» elsewhere in the app follows this page; an open chat
  /// on the screen counts as seen.
  void _tell(SupportSession s) {
    if (!mounted) return;
    ref.read(supportWatchProvider.notifier).put(s);
    if (s.status == SupportSessionStatus.active) ref.read(supportOpenedProvider.notifier).seen(s.id);
  }

  Future<void> _request() async {
    FocusScope.of(context).unfocus();
    await _do((s) => s.request(_subject.text));
  }

  /// «إعادة المحاولة»: the end is seen, and a new request goes.
  Future<void> _retry() => _do((s) async {
        await s.seen();
        return s.request(_subject.text);
      });

  @override
  Widget build(BuildContext context) {
    if (ref.watch(supportSessionsProvider) == null) return _SupportThread(pane: widget.pane);
    final s = _s;
    if (s != null && !s.on) return _SupportThread(pane: widget.pane);
    if (s?.status == SupportSessionStatus.active) return _SupportThread(key: ValueKey('supSession_${s!.id}'), pane: widget.pane, session: s);
    final c = context.shop;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: _supportBar(context, pane: widget.pane),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: _error != null && s == null
                    ? _Step(key: const ValueKey('supError'), icon: Icons.wifi_off_rounded, title: tr('تعذّر الاتصال'), text: _error!, action: PillButton(tr('إعادة المحاولة'), key: const ValueKey('supLookAgain'), block: true, onPressed: _look))
                    : s == null
                    ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
                    : switch (s.status) {
                        SupportSessionStatus.pending => _Step(
                            key: const ValueKey('supWaiting'),
                            icon: Icons.hourglass_top_rounded,
                            busy: true,
                            title: tr('بانتظار الدعم الفني'),
                            text: tr('وصل طلبك، وستُفتح المحادثة هنا تلقائياً عند القبول.'),
                            note: [if (s.subject case final t?) '«$t»', tr('مدة الانتظار حتى {0} دقيقة', [s.waitMinutes])].join('\n'),
                            action: PillButton(tr('إلغاء الطلب'), key: const ValueKey('supCancel'), kind: BtnKind.ghost, block: true, onPressed: _busy ? null : () => _do((x) => x.cancel())),
                          ),
                        SupportSessionStatus.ended => _Step(
                            key: const ValueKey('supEnded'),
                            icon: Icons.check_circle_outline_rounded,
                            title: tr('انتهت الجلسة، شكراً لك'),
                            text: tr('حُذفت المحادثة من الطرفين. إذا احتجت شيئاً آخر اطلب محادثة جديدة.'),
                            action: PillButton(tr('تم'), key: const ValueKey('supDone'), block: true, onPressed: _busy ? null : () => _do((x) => x.seen())),
                          ),
                        SupportSessionStatus.unavailable => _Step(
                            key: const ValueKey('supUnavailable'),
                            icon: Icons.schedule_rounded,
                            title: tr('الدعم غير متاح الآن'),
                            text: tr('لم يُقبل الطلب خلال مدة الانتظار. جرّب لاحقاً.'),
                            action: PillButton(tr('إعادة المحاولة'), key: const ValueKey('supRetry'), block: true, onPressed: _busy ? null : _retry),
                            second: PillButton(tr('لاحقاً'), key: const ValueKey('supLater'), kind: BtnKind.ghost, block: true, onPressed: _busy ? null : () => _do((x) => x.seen())),
                          ),
                        _ => _Step(
                            key: const ValueKey('supIdle'),
                            icon: Icons.support_agent_rounded,
                            title: tr('تواصل مع الدعم الفني'),
                            text: tr('اطلب محادثة، وعندما يقبلها الدعم الفني تُفتح هنا مباشرة. تُحذف المحادثة عند انتهاء الجلسة.'),
                            field: TextField(
                              key: const ValueKey('supSubject'),
                              controller: _subject,
                              maxLength: supportSubjectMaxLength,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _request(),
                              decoration: InputDecoration(
                                hintText: tr('موضوع قصير (اختياري)'),
                                counterText: '',
                                filled: true,
                                fillColor: c.card,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide(color: c.line, width: .5)),
                                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide(color: c.line, width: .5)),
                                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide(color: c.primary)),
                              ),
                            ),
                            action: PillButton(tr('اطلب محادثة'), key: const ValueKey('supRequest'), block: true, onPressed: _busy ? null : _request),
                          ),
                      },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One calm step: a round icon, a title, a line, then the buttons.
class _Step extends StatelessWidget {
  const _Step({super.key, required this.icon, required this.title, required this.text, required this.action, this.note, this.field, this.second, this.busy = false});
  final IconData icon;
  final String title, text;
  final String? note;
  final Widget? field, second;
  final Widget action;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: SizedBox(
            width: 92,
            height: 92,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(width: 92, height: 92, decoration: BoxDecoration(color: c.card, shape: BoxShape.circle, border: Border.all(color: c.line, width: .5))),
                if (busy) SizedBox(width: 92, height: 92, child: CircularProgressIndicator(strokeWidth: 2, color: c.primary)),
                Icon(icon, size: 40, color: c.primary),
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),
        Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: c.value)),
        const SizedBox(height: 10),
        Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.6, color: c.label)),
        if (note != null) ...[
          const SizedBox(height: 14),
          Text(note!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.6, color: c.label)),
        ],
        const SizedBox(height: 26),
        if (field != null) ...[field!, const SizedBox(height: 14)],
        action,
        if (second != null) ...[const SizedBox(height: 10), second!],
      ],
    );
  }
}

class _SupportThread extends ConsumerStatefulWidget {
  const _SupportThread({super.key, this.pane = false, this.session});
  final bool pane;

  /// The open session (v201); null = the thread without sessions.
  final SupportSession? session;

  @override
  ConsumerState<_SupportThread> createState() => _SupportChatPageState();
}

class _SupportChatPageState extends ConsumerState<_SupportThread> {
  List<SupportMessage>? _msgs;
  String? _error;
  bool _loading = false;
  Timer? _poll;
  ChatItem? _reply;
  String? _selected;
  late final ChatTranslation? _translation = switch (ref.read(translatorProvider)) {
    final t? => ChatTranslation(t, items: _items)..addListener(_translate),
    null => null,
  };

  @override
  void initState() {
    super.initState();
    _load();
    // Answers show up by themselves while the page is open.
    _poll = Timer.periodic(const Duration(seconds: 6), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _translation?.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (_loading) return;
    final svc = ref.read(supportChatProvider);
    if (svc == null) {
      setState(() => _error = tr('الميزة غير متوفرة في هذه النسخة'));
      return;
    }
    _loading = true;
    try {
      final m = await svc.thread();
      if (mounted) setState(() => (_msgs = m, _error = null));
      unawaited(_translate());
    } on DataException catch (e) {
      // What is on screen stays when one of the quiet refreshes fails.
      if (mounted && (!quiet || _msgs == null)) setState(() => _error = e.messageAr);
    } finally {
      _loading = false;
    }
  }

  List<ChatItem> _items() => [for (final m in _msgs ?? const <SupportMessage>[]) _item(m)];

  Future<void> _translate() async {
    final t = _translation;
    if (t == null) return;
    if (mounted) setState(() {});
    try {
      await t.fill(_items());
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  Future<bool> _send(String text, Uint8List? photo, SupportMedia? voice) async {
    final media = voice ?? (photo == null ? null : SupportMedia.image(photo));
    await ref.read(supportChatProvider)!.send(text, media: media, replyTo: _reply?.id);
    if (mounted) setState(() => _reply = null);
    await _load();
    return true;
  }

  Future<Uint8List?> _pickPhoto() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
    return file?.readAsBytes();
  }

  ChatItem _item(SupportMessage m) => ChatItem(
    id: m.id,
    mine: !m.fromDeveloper,
    time: hmOf(m.at),
    text: m.body,
    photo: m.media?.kind == SupportMediaKind.image ? m.media!.bytes : null,
    voice: m.media?.kind == SupportMediaKind.voice ? m.media : null,
    seen: m.fromDeveloper ? null : m.readAt != null,
    replyTo: m.replyTo,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final svc = ref.watch(supportChatProvider);
    final msgs = _msgs;
    final items = [for (final m in msgs ?? const <SupportMessage>[]) _item(m)];
    final byId = {for (final i in items) i.id: i};
    return Scaffold(
      backgroundColor: c.bg,
      appBar: _supportBar(
        context,
        pane: widget.pane,
        actions: [
          if (_translation case final t?) TranslateButton(t) else IconButton(key: const ValueKey('supReload'), onPressed: _load, icon: Icon(Icons.refresh_rounded, color: c.label)),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                Expanded(
                  child: _error != null
                      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: c.danger))))
                      : msgs == null
                      ? const Center(child: CircularProgressIndicator())
                      : msgs.isEmpty
                      ? Center(
                          child: widget.session == null
                              ? Icon(Icons.forum_outlined, size: 56, color: c.line)
                              : Padding(
                                  key: const ValueKey('supOpen'),
                                  padding: const EdgeInsets.all(24),
                                  child: Text(tr('الدعم الفني معك الآن، اكتب رسالتك'), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 14)),
                                ),
                        )
                      // Newest at the bottom, where the list opens.
                      : ListView.builder(
                          reverse: true,
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                          itemCount: msgs.length,
                          itemBuilder: (context, i) {
                            final n = msgs.length - 1 - i, m = items[n];
                            final day = ymdOf(msgs[n].at);
                            final first = n == 0 || ymdOf(msgs[n - 1].at) != day;
                            return Column(
                              key: ValueKey('msg_${m.id}'),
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
                                ChatBubble(
                                  m,
                                  color: m.mine ? c.primary : c.card,
                                  ink: m.mine ? c.onPrimary : c.value,
                                  border: m.mine ? null : c.line,
                                  answered: byId[m.replyTo],
                                  translation: _translation,
                                  selected: _selected == m.id,
                                  onSelect: () => setState(() => _selected = _selected == m.id ? null : m.id),
                                  onReply: svc?.replies ?? false ? () => setState(() => (_reply = m, _selected = null)) : null,
                                ),
                              ],
                            );
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: ChatComposer(
                    name: 'sup',
                    maxLength: supportMaxLength,
                    recorder: svc?.recorder,
                    onPickPhoto: svc?.recorder == null ? null : _pickPhoto,
                    onSend: _send,
                    reply: _reply,
                    onCancelReply: () => setState(() => _reply = null),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
