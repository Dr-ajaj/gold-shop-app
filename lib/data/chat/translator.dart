/// The words of a chat in the reader's language (v182), on the device itself:
/// no account, no server that reads them.
library;

enum TranslationState {
  done,

  /// Already in the reader's language (or no words at all): left as written.
  same,

  /// Its translation file is not on the device yet.
  waiting,

  /// There is no translation for its language.
  none,
}

class Translated {
  const Translated(this.text, [this.state = TranslationState.done]);
  final String text;
  final TranslationState state;
}

abstract interface class Translator {
  /// [texts] in the language [to], same order. Throws [DataException].
  Future<List<Translated>> translate(List<String> texts, String to);

  /// Bytes still to be downloaded before [texts] can be read in [to].
  Future<int> missing(List<String> texts, String to);

  /// Downloads them, once for good; [got] = bytes so far. What was downloaded
  /// before a failure is kept: the next try goes on from there.
  Future<void> download(List<String> texts, String to, void Function(int got) got);
  void cancelDownload();
}

/// What the readers choose from, each named in itself: Arabic and English, then
/// the languages most spoken by shop staff in Saudi Arabia, then the rest.
/// Nepali, Somali and Amharic have no translation file.
const chatLanguages = {
  'ar': 'العربية',
  'en': 'English',
  'ur': 'اردو',
  'hi': 'हिन्दी',
  'bn': 'বাংলা',
  'fil': 'Filipino',
  'id': 'Indonesia',
  'ml': 'മലയാളം',
  'ta': 'தமிழ்',
  'tr': 'Türkçe',
  'zh': '中文',
  'ko': '한국어',
  'de': 'Deutsch',
  'fr': 'Français',
  'es': 'Español',
  'ru': 'Русский',
  'fa': 'فارسی',
};
