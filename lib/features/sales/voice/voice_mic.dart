/// «البيع بالصوت»: the round mic beside «+ بيع جديد». It records in place;
/// what was said opens a new sale with its fields filled, to check and save.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'package:gold_core/gold_core.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/providers.dart' show karatsEnabledProvider;
import 'package:gold_shop_app/features/sales/voice/voice_engine.dart';
import 'package:gold_shop_app/features/sales/voice/voice_model_sheet.dart';
import 'package:gold_shop_app/features/sales/voice/voice_parse.dart';
import 'package:gold_shop_app/features/sales/voice/windows_voice.dart';

export 'package:gold_shop_app/features/sales/voice/voice_engine.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show showToast;

/// The device's speech recogniser (phone and browser).
class DeviceVoiceEngine implements VoiceEngine {
  final _speech = SpeechToText();
  String _words = '';
  void Function(String? words)? _done;

  void _finish([String? words]) {
    final done = _done;
    _done = null;
    done?.call(words ?? _words);
  }

  @override
  Future<void> listen({required String localeId, required void Function(String? words) onDone}) async {
    _words = '';
    _done = onDone;
    try {
      final ready = await _speech.initialize(
        onStatus: (s) {
          if (s == 'done') _finish();
        },
        onError: (_) => _finish(),
      );
      if (!ready) {
        _done = null;
        onDone(null);
        return;
      }
      await _speech.listen(
        onResult: (r) {
          _words = r.recognizedWords;
          if (r.finalResult) _finish();
        },
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          partialResults: true,
          cancelOnError: true,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 4),
        ),
      );
    } catch (_) {
      _done = null;
      onDone(null);
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _speech.stop();
    } catch (_) {}
    _finish();
  }
}

final voiceEngineProvider = Provider<VoiceEngine>((ref) => (kIsWeb ? null : windowsVoiceEngine()) ?? DeviceVoiceEngine());

class VoiceMic extends ConsumerStatefulWidget {
  const VoiceMic({super.key, required this.onSale});
  final void Function(VoiceSale sale) onSale;
  @override
  ConsumerState<VoiceMic> createState() => _VoiceMicState();
}

class _VoiceMicState extends ConsumerState<VoiceMic> {
  bool _listening = false;

  /// On a computer the language file is fetched as soon as the mic is on
  /// screen, so it is there before the first press.
  @override
  void initState() {
    super.initState();
    final engine = ref.read(voiceEngineProvider);
    if (engine is ModelVoiceEngine) unawaited(_prepare(engine));
  }

  Future<void> _prepare(ModelVoiceEngine engine) async {
    try {
      if (!await engine.modelReady) await engine.fetchModel();
    } catch (_) {}
  }

  Future<void> _tap() async {
    final engine = ref.read(voiceEngineProvider);
    if (_listening) return engine.stop();
    if (engine is ModelVoiceEngine && !await engine.modelReady) {
      if (!mounted || !await downloadVoiceModel(context, engine)) return;
    }
    if (!mounted) return;
    setState(() => _listening = true);
    await engine.listen(
      localeId: Terms.english ? 'en-US' : (LocalCur.saudi ? 'ar-SA' : 'ar-SY'),
      onDone: (words) {
        if (!mounted) return;
        setState(() => _listening = false);
        if (words == null) return showToast(context, tr('التسجيل الصوتي غير متاح على هذا الجهاز'));
        if (words.trim().isEmpty) return showToast(context, tr('لم أسمع شيئاً، حاول مرة أخرى'));
        final sale = parseVoiceSale(words, more: ref.read(karatsEnabledProvider) ?? const {});
        if (sale.isEmpty) return showToast(context, tr('لم أفهم البيعة: «{0}»', [words.trim()]));
        widget.onSale(sale);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Semantics(
          button: true,
          label: _listening ? tr('إيقاف التسجيل') : tr('البيع بالصوت'),
          child: SizedBox(
            width: 52,
            height: 52,
            child: Material(
              key: const ValueKey('voiceMic'),
              color: _listening ? c.text : c.card,
              shape: CircleBorder(side: BorderSide(color: c.primary, width: 1.5)),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _tap,
                child: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded, color: c.primary, size: 26),
              ),
            ),
          ),
        ),
        if (_listening)
          PositionedDirectional(
            bottom: 58,
            end: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(color: c.text, borderRadius: BorderRadius.circular(999)),
              child: ValueListenableBuilder<bool>(
                valueListenable: switch (ref.read(voiceEngineProvider)) {
                  final ModelVoiceEngine e => e.thinking,
                  _ => const AlwaysStoppedAnimation(false),
                },
                builder: (context, thinking, _) => Text(thinking ? tr('جارٍ فهم الكلام…') : tr('جارٍ الاستماع…'), softWrap: false, style: TextStyle(fontSize: 12, color: c.card)),
              ),
            ),
          ),
      ],
    );
  }
}
