import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/chat/detect_language.dart';
import 'package:gold_shop_app/data/chat/device_engine.dart';
import 'package:gold_shop_app/data/chat/mt_models.dart';
import 'package:gold_shop_app/data/chat/on_device.dart';
import 'package:gold_shop_app/data/data.dart';

/// Marks what went through which file: «en-ar(ur-en(…))».
class _Engine implements MtEngine {
  final kept = <String>{}, runs = <(String, List<String>)>[];
  String? fails;
  static String _pair(List<MtFile> f) => f.first.path.split('/')[1];

  @override
  Future<Set<String>> have(List<MtFile> files) async => {
    for (final f in files)
      if (kept.contains(f.path)) f.path,
  };
  @override
  Future<void> fetch(List<MtFile> files, void Function(int got) got) async {
    if (fails != null) throw EngineFailure(fails!);
    kept.addAll(files.map((f) => f.path));
    got(files.fold(0, (n, f) => n + f.size));
  }

  @override
  void cancelFetch() {}
  @override
  Future<List<String>> run(List<MtFile> files, List<String> texts) async {
    if (fails != null) throw EngineFailure(fails!);
    runs.add((_pair(files), texts));
    return [for (final t in texts) '${_pair(files)}($t)'];
  }
}

void main() {
  group('the language of a message', () {
    for (final (code, texts) in const [
      ('ar', ['صباح الخير، هل السوار عيار 21 ما زال متوفراً؟', 'تمام', 'كم سعر الغرام اليوم', 'وين الفاتورة؟', 'السلام عليكم', 'قطعة SAR 1,250', 'شكراً 🌹', 'چاي وكيك']),
      ('ur', ['السلام علیکم، کیا آج دکان کھلی ہے؟', 'میں کل آؤں گا', 'جی', 'شکریہ', 'انگوٹھی تیار ہے', 'شب بخیر۔']),
      ('fa', ['سلام، قیمت طلا امروز چند است؟', 'خیلی ممنون', 'لطفا فاکتور را بیاورید', 'چقدر می‌شود؟']),
      ('hi', ['नमस्ते, क्या दुकान आज खुली है?', 'कृपया मुझे सोने की कीमत बताइए।', 'ठीक है']),
      ('ne', ['आज पसल खुला छ?', 'मलाई सुनको मूल्य भन्नुहोस्, म भोलि आउँछु', 'धेरै राम्रो']),
      ('bn', ['আজ দোকান খোলা আছে?']),
      ('ml', ['ഇന്ന് കട തുറന്നിട്ടുണ്ടോ?']),
      ('ta', ['இன்று கடை திறந்திருக்கிறதா?']),
      ('zh', ['今天店开门吗？', '好的 ok']),
      ('ko', ['오늘 가게 열었나요?']),
      ('ru', ['Магазин сегодня открыт?']),
      ('am', ['ዛሬ ሱቁ ክፍት ነው?']),
      ('en', ['Is the shop open today?', 'ok', 'Invoice ready', 'The total is 1,250.50 SAR', 'Thanks!', "I'll come at 5", 'Ring size 7']),
      ('fil', ['Bukas po ba ang tindahan ngayon?', 'Magkano po ito?', 'Salamat po']),
      ('id', ['Apakah toko buka hari ini?', 'Berapa harga cincin ini?', 'Terima kasih']),
      ('tr', ['Dükkan bugün açık mı?', 'Teşekkürler', 'Altın fiyatı ne kadar?']),
      ('de', ['Ist der Laden heute geöffnet?', 'Danke', 'Die Rechnung ist fertig']),
      ('fr', ['La boutique est ouverte aujourd’hui ?', 'Merci', 'Combien coûte cette bague ?']),
      ('es', ['¿La tienda está abierta hoy?', 'Gracias', 'Cuánto cuesta el anillo']),
      ('so', ['Dukaanku ma furan yahay maanta?', 'Mahadsanid', 'Waa imisa dahabka?']),
    ]) {
      test(code, () {
        for (final x in texts) {
          expect(detectLanguage(x), code, reason: x);
        }
      });
    }
    test('no words, or no telling', () {
      for (final x in ['', '21', '👍🏽', '1,250.50 ٣٤٥', 'https://example.com/ring', '…؟!']) {
        expect(detectLanguage(x), '', reason: x);
      }
      expect(detectLanguage('Sklep jest dzisiaj otwarty prosze'), isNull);
      expect(detectLanguage('สวัสดีครับ'), isNull);
      expect(detectLanguage('bhai kal dukan khuli hai?'), isNull, reason: 'Urdu in English letters');
    });
  });

  test('the pinned files: every offered language, both ways, whole', () {
    final languages = {for (final l in chatLanguages.keys) l == 'fil' ? 'tl' : l}..remove('en');
    expect(mtModels.keys.toSet(), {
      for (final l in languages) ...['$l-en', 'en-$l'],
    });
    for (final MapEntry(key: pair, value: files) in mtModels.entries) {
      expect(files.map((f) => f.role).take(3), ['model', 'shortlist', 'vocab'], reason: pair);
      expect(files.length, inInclusiveRange(3, 4));
      for (final f in files) {
        expect(f.path, matches('^models/$pair/[A-Za-z0-9._-]+/exported/[A-Za-z0-9._-]+\\.gz\$'));
        expect(f.sha256, matches(r'^[0-9a-f]{64}$'));
        expect(f.size, greaterThan(100000));
      }
      expect(files.fold(0, (n, f) => n + f.size), inInclusiveRange(14e6, 40e6), reason: pair);
    }
    for (final l in ['ne', 'so', 'am']) {
      expect(chatLanguages.containsKey(l), isFalse);
      expect(mtRoute(l, 'ar'), isNull);
    }
  });

  test('two languages other than English go through it', () {
    expect(mtRoute('ur', 'ar'), ['ur-en', 'en-ar']);
    expect(mtRoute('fil', 'hi'), ['tl-en', 'en-hi']);
    expect(mtRoute('en', 'fil'), ['en-tl']);
    expect(mtRoute('ar', 'en'), ['ar-en']);
    expect(mtRoute('ar', 'ar'), isEmpty);
    for (final a in chatLanguages.keys) {
      for (final b in chatLanguages.keys) {
        expect(mtRoute(a, b), a == b ? isEmpty : hasLength(a == 'en' || b == 'en' ? 1 : 2));
      }
    }
  });

  group('a conversation in several languages', () {
    const ur = 'کیا آج دکان کھلی ہے؟', ur2 = 'شکریہ', en = 'Is the shop open today?', hi = 'ठीक है', ar = 'تمام', am = 'ዛሬ ሱቁ ክፍት ነው?';
    int size(String pair) => mtModels[pair]!.fold(0, (n, f) => n + f.size);

    test('asks only for the files it needs, once, and opens none twice', () async {
      final e = _Engine(), t = OnDeviceTranslator(e);
      const texts = [ur, en, ar, '👍', hi, ur2, am];
      expect(await t.missing(const [ar, '👍', am], 'ar'), 0);
      expect(await t.missing(texts, 'ar'), size('ur-en') + size('hi-en') + size('en-ar'));
      var r = await t.translate(texts, 'ar');
      const s = TranslationState.same, w = TranslationState.waiting, n = TranslationState.none;
      expect(r.map((x) => x.state), [w, w, s, s, w, w, n]);
      expect(r.map((x) => x.text), texts);
      expect(e.runs, isEmpty);

      var got = 0;
      await t.download(texts, 'ar', (x) => got = x);
      expect(got, size('ur-en') + size('hi-en') + size('en-ar'));
      expect(await t.missing(texts, 'ar'), 0);
      r = await t.translate(texts, 'ar');
      expect(r.map((x) => x.text), ['en-ar(ur-en($ur))', 'en-ar($en)', ar, '👍', 'en-ar(hi-en($hi))', 'en-ar(ur-en($ur2))', am]);
      expect(e.runs.map((x) => x.$1), ['ur-en', 'hi-en', 'en-ar']);

      e.runs.clear();
      r = await t.translate(const [ur, en, ar], 'en');
      expect(r.map((x) => (x.text, x.state)), [('ur-en($ur)', TranslationState.done), (en, s), (ar, w)]);
      expect(await t.missing(const [ur, en, ar], 'en'), size('ar-en'), reason: 'the other way is another file');
    });

    test('a failure says what to do in plain words', () async {
      final e = _Engine(), t = OnDeviceTranslator(e);
      await t.download(const [en], 'ar', (_) {});
      for (final code in ['network', 'server', 'file', 'signin', 'space', 'old', 'memory', 'engine']) {
        e.fails = code;
        final m = await t.translate(const [en], 'ar').then((_) => '', onError: (Object x) => (x as DataException).messageAr);
        expect(m, isNotEmpty);
        expect(m, isNot(contains('حساب')));
      }
      // Thrown away by the browser: offered again, not an error.
      e.fails = 'missing';
      expect((await t.translate(const [en], 'ar')).single.state, TranslationState.waiting);
    });
  });

  test('no engine outside the browser', () => expect(deviceEngine('https://x', () async => {}), isNull));

  test('the engine lies beside the web app', () {
    for (final f in ['mt-worker.js', 'bergamot-translator-worker.js', 'bergamot-translator-worker.wasm', 'LICENSE', 'NOTICE.md']) {
      expect(File('web/mt/$f').existsSync(), isTrue, reason: f);
    }
  });
}
