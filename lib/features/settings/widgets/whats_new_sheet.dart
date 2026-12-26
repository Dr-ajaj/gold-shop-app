import 'package:gold_shop_app/core/layout/direction.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';

import '../whats_new_providers.dart';
import 'kit.dart';

/// Builds the sheet's video player for an address (tests swap it so no real
/// video is initialised).
final whatsNewPlayerProvider = Provider<Widget Function(String url)>((ref) => (url) => WhatsNewVideo(url: url));

/// «شو الجديد» sheet (dialog on desktop). Closing it in any way marks the
/// entry watched, so the chip goes away.
Future<void> showWhatsNewSheet(BuildContext context, WidgetRef ref, WhatsNewOffer offer) async {
  final store = ref.read(dataBackendProvider).whatsNew;
  try {
    await showShopSheet<void>(context, (_) => WhatsNewSheet(offer: offer));
  } finally {
    await store?.markSeen(offer.item.build);
  }
}

class WhatsNewSheet extends ConsumerWidget {
  const WhatsNewSheet({super.key, required this.offer});
  final WhatsNewOffer offer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final item = offer.item;
    return Column(
      key: const ValueKey('whatsNewSheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tx('الجديد في \u2066${item.version}\u2069', tr('ما الجديد في \u2066{0}\u2069', [item.version]))),
        if (item.titleAr.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              item.titleAr,
              key: const ValueKey('whatsNewTitle'),
              textAlign: TextAlign.center,
              textDirection: appDirection,
              style: TextStyle(fontFamily: AppFonts.body, fontSize: 14, height: 1.6, color: c.label),
            ),
          ),
        ref.watch(whatsNewPlayerProvider)(offer.videoUrl),
        const SizedBox(height: 18),
        PillButton(tx('تمام', 'حسناً'), key: const ValueKey('whatsNewDone'), block: true, onPressed: () => Navigator.of(context).maybePop()),
      ],
    );
  }
}

/// The release video at its own aspect ratio (portrait phone recording),
/// at most 60 % of the screen high. Plays once by itself (muted: it has no
/// sound); a tap pauses / resumes, a replay mark shows at the end. Where the
/// video cannot play (no network, no player on Windows / Linux) it offers to
/// open the address outside the app, unless the address has no video at
/// all (404): then the video part is left out so no dead link is offered.
class WhatsNewVideo extends StatefulWidget {
  const WhatsNewVideo({super.key, required this.url, this.controllerFor, this.videoExists});
  final String url;

  /// Makes the controller (tests); default: a network controller.
  final VideoPlayerController Function(Uri url)? controllerFor;

  /// Whether a video is at the address (tests); default: an HTTP HEAD.
  /// false = surely missing (404 / 410), null = could not tell.
  final Future<bool?> Function(Uri url)? videoExists;

  @override
  State<WhatsNewVideo> createState() => _WhatsNewVideoState();
}

class _WhatsNewVideoState extends State<WhatsNewVideo> {
  VideoPlayerController? _ctl;
  bool _failed = false;
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final uri = Uri.parse(widget.url);
      final ctl = (widget.controllerFor ?? VideoPlayerController.networkUrl)(uri);
      _ctl = ctl;
      await ctl.initialize().timeout(const Duration(seconds: 20));
      await ctl.setVolume(0);
      if (!mounted) return;
      setState(() {});
      await ctl.play();
    } catch (_) {
      final exists = await _exists(Uri.tryParse(widget.url));
      if (mounted) {
        setState(() {
          _failed = true;
          _missing = exists == false;
        });
      }
    }
  }

  Future<bool?> _exists(Uri? uri) async {
    if (uri == null) return false;
    try {
      if (widget.videoExists != null) return await widget.videoExists!(uri);
      final res = await http.head(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode == 404 || res.statusCode == 410) return false;
      return res.statusCode < 400 ? true : null;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    unawaited(_ctl?.dispose());
    super.dispose();
  }

  bool _ended(VideoPlayerValue v) => v.duration > Duration.zero && !v.isPlaying && v.position >= v.duration;

  void _toggle() {
    final ctl = _ctl;
    if (ctl == null || !ctl.value.isInitialized) return;
    final v = ctl.value;
    if (_ended(v)) {
      unawaited(ctl.seekTo(Duration.zero).then((_) => ctl.play()));
    } else if (v.isPlaying) {
      unawaited(ctl.pause());
    } else {
      unawaited(ctl.play());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    if (_missing) return const SizedBox.shrink(key: ValueKey('whatsNewNoVideo'));
    if (_failed) {
      return Column(
        key: const ValueKey('whatsNewVideoFailed'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tx('تعذّر تشغيل الفيديو هنا', 'تعذّر تشغيل الفيديو هنا'),
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: AppFonts.body, fontSize: 13.5, height: 1.6, color: c.label),
          ),
          const SizedBox(height: 10),
          PillButton(
            tx('افتح الفيديو', 'فتح الفيديو'),
            key: const ValueKey('whatsNewOpenVideo'),
            kind: BtnKind.ghost,
            block: true,
            onPressed: () => launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication),
          ),
        ],
      );
    }
    final maxH = MediaQuery.sizeOf(context).height * .6;
    final ctl = _ctl;
    final ready = ctl != null && ctl.value.isInitialized;
    final ratio = ready && ctl.value.aspectRatio > 0 ? ctl.value.aspectRatio : 9 / 16;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: AspectRatio(
          aspectRatio: ratio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: ColoredBox(
              color: c.soft,
              child: !ready
                  ? Center(
                      key: const ValueKey('whatsNewVideoLoading'),
                      child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5, color: c.primary)),
                    )
                  : GestureDetector(
                      key: const ValueKey('whatsNewVideo'),
                      onTap: _toggle,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          VideoPlayer(ctl),
                          ValueListenableBuilder<VideoPlayerValue>(
                            valueListenable: ctl,
                            builder: (_, v, _) {
                              if (v.isPlaying || v.isBuffering) return const SizedBox.shrink();
                              return Center(
                                child: Semantics(
                                  button: true,
                                  label: _ended(v) ? tr('إعادة') : tr('تشغيل'),
                                  child: Container(
                                    width: 52,
                                    height: 52,
                                    decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x8C000000)),
                                    child: Icon(_ended(v) ? Icons.replay_rounded : Icons.play_arrow_rounded, size: 30, color: const Color(0xFFFFFFFF)),
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round header chip (bell + red dot) while a «شو الجديد» video waits;
/// opens the sheet.
class WhatsNewChip extends ConsumerWidget {
  const WhatsNewChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offer = ref.watch(whatsNewProvider);
    if (offer == null) return const SizedBox.shrink();
    final c = context.shop;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Semantics(
        button: true,
        label: tx('ما الجديد', 'ما الجديد'),
        excludeSemantics: true,
        child: Material(
          key: const ValueKey('whatsNewChip'),
          color: c.soft,
          shape: CircleBorder(side: BorderSide(color: c.line, width: .5)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showWhatsNewSheet(context, ref, offer),
            child: SizedBox(
              width: 30,
              height: 30,
              child: Stack(
                children: [
                  Center(child: Icon(Icons.notifications_none_rounded, size: 16, color: c.primary)),
                  PositionedDirectional(
                    top: 5,
                    end: 5,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: c.danger),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
