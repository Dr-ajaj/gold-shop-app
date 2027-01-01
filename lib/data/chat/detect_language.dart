/// The language of a chat message, told on the device: by its letters, and by
/// its most common words where several languages share the letters.
library;

final _junk = RegExp(r'(https?://|www\.)\S+|\S+@\S+\.\S+');
final _word = RegExp(r"[\p{L}\p{M}']+", unicode: true);

/// A code of `chatLanguages`, or 'ne', 'so', 'am' (known, but with no
/// translation); '' = no words in it (numbers, emoji); null = cannot tell.
String? detectLanguage(String text) {
  final s = text.replaceAll(_junk, ' ');
  final n = <String, int>{};
  for (final r in s.runes) {
    if (_script(r) case final k?) n[k] = (n[k] ?? 0) + 1;
  }
  if (n.isEmpty) return '';
  // One Chinese, Korean or Ethiopic sign says as much as several letters.
  for (final k in const ['zh', 'ko', 'am']) {
    if (n[k] case final x?) n[k] = x * 3;
  }
  final top = n.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  final words = [for (final m in _word.allMatches(s.toLowerCase())) m[0]!];
  return switch (top) {
    'arabic' => _arabic(s, words),
    'devanagari' => _devanagari(words),
    'latin' => _latin(s, words),
    'other' => null,
    _ => top,
  };
}

String? _script(int r) => switch (r) {
  >= 0x41 && <= 0x5A || >= 0x61 && <= 0x7A || >= 0xC0 && <= 0x24F && != 0xD7 && != 0xF7 => 'latin',
  >= 0x0620 && <= 0x064A || >= 0x066E && <= 0x06D3 || >= 0x06FA && <= 0x06FF || >= 0xFB50 && <= 0xFDFF || >= 0xFE70 && <= 0xFEFC => 'arabic',
  >= 0x0904 && <= 0x0963 || >= 0x0971 && <= 0x097F => 'devanagari',
  >= 0x0980 && <= 0x09E3 => 'bn',
  >= 0x0D00 && <= 0x0D63 => 'ml',
  >= 0x0B80 && <= 0x0BD7 => 'ta',
  >= 0x0400 && <= 0x04FF => 'ru',
  >= 0x1200 && <= 0x137F => 'am',
  >= 0xAC00 && <= 0xD7A3 || >= 0x1100 && <= 0x11FF || >= 0x3130 && <= 0x318F => 'ko',
  >= 0x4E00 && <= 0x9FFF || >= 0x3400 && <= 0x4DBF => 'zh',
  // Scripts with no translation here: Hebrew, Greek, Thai, Japanese, the rest of India…
  >= 0x0370 && <= 0x03FF || >= 0x0531 && <= 0x05EA || >= 0x0780 && <= 0x07BF || >= 0x0A00 && <= 0x0B7F || >= 0x0C00 && <= 0x0CFF || >= 0x0D80 && <= 0x0FFF || >= 0x1000 && <= 0x10FF || >= 0x1780 && <= 0x17FF || >= 0x3040 && <= 0x30FF =>
    'other',
  _ => null,
};

int _hits(List<String> words, Set<String> known) => words.where(known.contains).length;
int _letters(String s, String of) {
  final set = of.runes.toSet();
  return s.runes.where(set.contains).length;
}

String _arabic(String s, List<String> words) {
  // Only Arabic has these; the keyboards of the other two write ک and ی.
  final ar = _letters(s, 'ةىكيإأ') + 2 * _hits(words, _ar);
  final ur = 2 * _letters(s, 'ٹڈڑںےۓہھۂ۔') + _letters(s, 'پچژگکی') + 2 * _hits(words, _ur);
  final fa = 2 * _letters(s, 'پچژگکی') + 2 * _hits(words, _fa);
  if (ar >= ur && ar >= fa) return 'ar';
  // ہ, ے, ٹ and the full stop ۔ are never Persian.
  return _letters(s, 'ٹڈڑںےۓہۂ۔') > 0 || ur > fa ? 'ur' : 'fa';
}

String _devanagari(List<String> words) {
  final ne = _hits(words, _ne) + words.where((w) => w.length > 3 && (w.endsWith('लाई') || w.endsWith('छन्') || w.endsWith('हरू'))).length;
  return ne > _hits(words, _hi) ? 'ne' : 'hi';
}

String? _latin(String s, List<String> words) {
  final low = s.toLowerCase();
  final score = {
    for (final e in _latinWords.entries) e.key: 2 * _hits(words, e.value),
  };
  void add(String letters, List<String> languages) {
    final n = _letters(low, letters);
    for (final l in languages) {
      score[l] = score[l]! + 2 * n;
    }
  }

  add('ğışİ', const ['tr']);
  add('ñ¿¡áíóú', const ['es']);
  add('ßä', const ['de']);
  add('èêàùœ', const ['fr']);
  add('ç', const ['fr', 'tr']);
  add('öü', const ['de', 'tr']);
  add('é', const ['fr', 'es']);
  // English wins a tie: the first of the list.
  final best = score.entries.reduce((a, b) => b.value > a.value ? b : a);
  // Urdu or Hindi in English letters: no translation file reads it.
  if (2 * _hits(words, _roman) > best.value) return null;
  if (best.value > 0) return best.key;
  // «Invoice ready»: a few plain words are most likely English.
  return words.length <= 3 && low.runes.every((r) => r < 0x80 || r > 0x24F) ? 'en' : null;
}

Set<String> _set(String s) => s.split(' ').toSet();

final _ar = _set('من في على هل ما هذا هذه إلى عن مع كم اليوم شكرا شكراً نعم لا السلام عليكم مرحبا تم الله أنا انا أنت انت كان بعد قبل لو سمحت وين شو ايش كيف متى غدا بكرة صباح الخير مساء');
final _ur = _set('ہے ہیں کیا کا کی کے کو میں سے اور نہیں پر یہ وہ آپ ہم بھی تھا کر رہا ہو جی شکریہ کب کہاں کتنا آج کل السلام علیکم');
final _fa = _set('است را که این در به از می آن برای ها هست نیست خوب چه کجا چند امروز فردا ممنون لطفا سلام شما من بله خیر شد شده بخیر انجام');
final _hi = _set('है हैं का की के में से और नहीं क्या यह वह आप हम मैं भी था थी कर रहा रही हो को पर जी धन्यवाद कब कहाँ कितना कृपया');
final _ne = _set('छ छन् छु छौं छैन हुन्छ हो को मा र लाई गर्न गर्नुहोस् भयो तपाईं तपाईंको म हामी पनि थियो कति कहाँ कहिले भोलि धेरै नमस्कार राम्रो यो त्यो');

final _roman = _set('hai hain kya kyun nahi nahin mein aap bhai acha accha theek thik kitna kitne kahan shukriya raha rahe rahi karo hoga kal aaj dukan sona');

final _latinWords = <String, Set<String>>{
  'en': _set(
    "the a an is are am was were be been i you he she it we they my your his her our their me him us them this that these those and or but not no yes ok okay of in on at to for from with by what when where who how which why can could will would do does did have has had please thanks thank hello hi hey good morning evening night today tomorrow yesterday now new one two price gold ring rings invoice ready send sent call come done sir customer shop store order sold late i'm it's don't can't i'll let's",
  ),
  'fil': _set('ang ng mga sa na ay po opo ako ikaw ko mo ka siya kami kayo sila ito iyan hindi oo salamat magkano bukas kumusta pa ba lang naman wala mayroon maganda umaga gabi saan kailan ano sino gusto natin namin nila niya kong mong dito doon para may pwede puwede ngayon kasi nga din rin'),
  'id': _set('yang dan di ini itu tidak ada saya anda kami kita untuk dengan sudah belum besok hari berapa harga tolong terima kasih apa bisa mau ke dari akan juga atau selamat kau adalah sekarang selesai pagi siang malam kapan dimana emas cincin toko tidak ya bukan karena lagi sama pak bu'),
  'tr': _set('bir ve bu da de için ile çok ne var yok mı mi mu mü ben sen biz siz evet hayır merhaba teşekkürler teşekkür lütfen bugün yarın nerede kaç fiyat altın yüzük değil gibi ama daha selam günaydın tamam iyi nasıl nasılsın'),
  'de': _set('der die das und ist nicht ein eine ich du er sie wir ihr mit für auf von zu im den dem bitte danke heute morgen ja nein wie was wo wann haben hat sind guten tag preis ring kann auch noch aber vielen dank gute nacht fertig rechnung'),
  'fr': _set('le la les un une des et est pas je tu il elle nous vous ils de du en au aux pour avec dans sur ce cette que qui quoi merci bonjour oui non combien demain prix bague quand où sont ai avez bonne nuit fait fini'),
  'es': _set('el la los las un una unos y es no de del en por para con que qué se su yo tú nosotros hola gracias buenos buenas días sí cuánto cuando dónde mañana hoy precio oro anillo está están tiene pero muy al lo tarde noche hecho listo'),
  'so': _set('waa iyo ayaa waxaan waxaa waxa maxaa soo mahadsanid fadlan haa maya aad baa waan sidee tahay yahay maanta berri imisa dahab ku ka uu ay oo miyaa goorma halkee salaan subax wanaagsan'),
};
