/// The chat translation of this device: Firefox's files (mt_models.dart), run
/// by an engine the platform has ([deviceEngine]: the browser only, for now).
library;

import 'package:gold_core/gold_core.dart';

import '../models/common.dart';
import 'detect_language.dart';
import 'mt_models.dart';
import 'translator.dart';

/// Downloads and runs translation files. Failures are [EngineFailure].
abstract interface class MtEngine {
  /// The paths of [files] that are on the device.
  Future<Set<String>> have(List<MtFile> files);
  Future<void> fetch(List<MtFile> files, void Function(int got) got);
  void cancelFetch();
  Future<List<String>> run(List<MtFile> files, List<String> texts);
}

class EngineFailure implements Exception {
  const EngineFailure(this.code);

  /// 'network', 'server', 'signin', 'file', 'space', 'old', 'memory',
  /// 'missing', 'cancelled' or 'engine'.
  final String code;
}

String _model(String language) => language == 'fil' ? 'tl' : language;

/// The steps from one language to another, each a key of [mtModels]; two
/// languages other than English go through it. Empty = the same language;
/// null = there is no way.
List<String>? mtRoute(String from, String to) {
  final a = _model(from), b = _model(to);
  if (a == b) return const [];
  final steps = [if (a != 'en') '$a-en', if (b != 'en') 'en-$b'];
  return steps.every(mtModels.containsKey) ? steps : null;
}

class OnDeviceTranslator implements Translator {
  OnDeviceTranslator(this.engine);
  final MtEngine engine;

  Iterable<String> _steps(List<String> texts, String to) => {
    for (final t in texts)
      if (detectLanguage(t) case final from? when from.isNotEmpty) ...?mtRoute(from, to),
  };

  Future<List<MtFile>> _absent(List<String> texts, String to) async {
    final files = [for (final s in _steps(texts, to)) ...mtModels[s]!];
    if (files.isEmpty) return const [];
    final have = await engine.have(files);
    return [
      for (final f in files)
        if (!have.contains(f.path)) f,
    ];
  }

  @override
  Future<int> missing(List<String> texts, String to) => _said(() async => (await _absent(texts, to)).fold<int>(0, (n, f) => n + f.size));

  @override
  Future<void> download(List<String> texts, String to, void Function(int got) got) => _said(() async {
    final files = await _absent(texts, to);
    if (files.isNotEmpty) await engine.fetch(files, got);
  });

  @override
  void cancelDownload() => engine.cancelFetch();

  @override
  Future<List<Translated>> translate(List<String> texts, String to) => _said(() async {
    final absent = {for (final f in await _absent(texts, to)) f.path};
    bool ready(String step) => mtModels[step]!.every((f) => !absent.contains(f.path));
    final out = [for (final t in texts) Translated(t, TranslationState.same)];
    // First into English, one language after another; then all of them at once
    // into [to]: no file is opened twice.
    final english = <int, String>{}, first = <String, List<int>>{};
    final last = mtRoute('en', to)?.firstOrNull;
    for (final (i, t) in texts.indexed) {
      final from = detectLanguage(t);
      if (from == '') continue;
      final steps = from == null ? null : mtRoute(from, to);
      if (steps == null) {
        out[i] = Translated(t, TranslationState.none);
      } else if (!steps.every(ready)) {
        out[i] = Translated(t, TranslationState.waiting);
      } else if (steps.isNotEmpty) {
        steps.first == last ? english[i] = t : (first[steps.first] ??= []).add(i);
      }
    }
    Future<Map<int, String>> run(String step, Map<int, String> some) async {
      try {
        final r = await engine.run(mtModels[step]!, [...some.values]);
        return {for (final (n, i) in some.keys.indexed) i: r[n]};
      } on EngineFailure catch (e) {
        // The browser threw the file away: offered again.
        if (e.code != 'missing') rethrow;
        for (final i in some.keys) {
          out[i] = Translated(texts[i], TranslationState.waiting);
        }
        return const {};
      }
    }

    for (final e in first.entries) {
      english.addAll(await run(e.key, {for (final i in e.value) i: texts[i]}));
    }
    final done = last == null || english.isEmpty ? english : await run(last, english);
    for (final e in done.entries) {
      out[e.key] = Translated(e.value);
    }
    return out;
  });
}

Future<T> _said<T>(Future<T> Function() f) async {
  try {
    return await f();
  } on EngineFailure catch (e) {
    throw DataException('translate_${e.code}', switch (e.code) {
      'network' => tr('انقطع الاتصال. ما تم تحميله محفوظ، وتكمل إعادة المحاولة من حيث توقف.'),
      'server' || 'file' => tr('تعذّر تحميل ملف الترجمة، أعد المحاولة بعد قليل.'),
      'signin' => tr('انتهت الجلسة، سجّل الدخول من جديد ثم أعد المحاولة.'),
      'space' => tr('المساحة على هذا الجهاز لا تكفي لملف الترجمة.'),
      'old' => tr('الترجمة تحتاج إلى تحديث نظام الجهاز أو المتصفح.'),
      'memory' => tr('ذاكرة الجهاز لا تكفي للترجمة الآن. أغلق التطبيقات الأخرى ثم أعد المحاولة.'),
      _ => tr('تعذّرت الترجمة، حاول بعد قليل'),
    });
  }
}
