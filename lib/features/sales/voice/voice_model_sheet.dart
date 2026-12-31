/// «تحميل العربية»: asked once on a computer, before the first recording.
library;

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
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// Joins the download the app already started, or starts it again.
  Future<void> _start() async {
    if (_failed) setState(() => _failed = false);
    final ok = await widget.engine.fetchModel();
    if (!mounted) return;
    if (ok) return Navigator.of(context).pop(true);
    setState(() => _failed = true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('يُنزَّل ملف اللغة العربية للمايك (حوالي {0} ميغابايت) مرة واحدة، ثم يعمل بلا إنترنت، ويبقى صوتك على جهازك.', [widget.engine.modelMegabytes]),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: c.label, height: 1.7),
        ),
        const SizedBox(height: 14),
        if (_failed) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(tr('تعذّر التنزيل، تحقّق من الإنترنت وحاول مرة أخرى'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.value)),
          ),
          PillButton(key: const ValueKey('voiceModelGet'), label: tr('إعادة المحاولة'), onPressed: _start),
        ] else
          ValueListenableBuilder<double?>(
            valueListenable: widget.engine.progress,
            builder: (context, p, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LinearProgressIndicator(value: p, color: c.primary, backgroundColor: c.line, minHeight: 6),
                const SizedBox(height: 8),
                Text('${((p ?? 0) * 100).floor()}%', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.label)),
              ],
            ),
          ),
      ],
    );
  }
}
