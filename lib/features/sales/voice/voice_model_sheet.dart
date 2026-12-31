/// «تحميل العربية»: asked once on a computer, before the first recording.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:gold_core/gold_core.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/sales/voice/voice_engine.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';

/// True once the language file is on the computer.
Future<bool> downloadVoiceModel(BuildContext context, ModelVoiceEngine engine) async =>
    await showAppSheet<bool>(context, title: tr('تحميل العربية للمايك'), builder: (_) => _Download(engine)) ?? false;

class _Download extends StatefulWidget {
  const _Download(this.engine);
  final ModelVoiceEngine engine;
  @override
  State<_Download> createState() => _DownloadState();
}

class _DownloadState extends State<_Download> {
  StreamSubscription<double>? _sub;
  double? _progress;
  bool _failed = false;

  void _start() {
    setState(() {
      _progress = 0;
      _failed = false;
    });
    _sub = widget.engine.download().listen(
      (p) => setState(() => _progress = p),
      onError: (_) {
        if (mounted) {
          setState(() {
            _progress = null;
            _failed = true;
          });
        }
      },
      onDone: () {
        if (mounted && !_failed) Navigator.of(context).pop(true);
      },
      cancelOnError: false,
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final p = _progress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('يحتاج المايك على الكمبيوتر إلى ملف اللغة العربية (حوالي {0} ميغابايت). يُحمَّل مرة واحدة، ثم يعمل بلا إنترنت، ويبقى صوتك على جهازك.', [widget.engine.modelMegabytes]),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: c.label, height: 1.7),
        ),
        const SizedBox(height: 14),
        if (p != null) ...[
          LinearProgressIndicator(value: p, color: c.primary, backgroundColor: c.line, minHeight: 6),
          const SizedBox(height: 8),
          Text('${(p * 100).floor()}%', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.label)),
        ] else ...[
          if (_failed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(tr('تعذّر التحميل، تحقّق من الإنترنت وحاول مرة أخرى'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.value)),
            ),
          PillButton(key: const ValueKey('voiceModelGet'), label: _failed ? tr('إعادة المحاولة') : tr('تحميل'), onPressed: _start),
        ],
      ],
    );
  }
}
