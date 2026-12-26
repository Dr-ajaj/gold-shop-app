/// The words of a chat in the reader's language (v182).
library;

abstract interface class Translator {
  /// [texts] in the language [to], same order. Throws [DataException].
  Future<List<String>> translate(List<String> texts, String to);
}

/// What the readers choose from, each named in itself: Arabic and English, then
/// the languages most spoken by shop staff in Saudi Arabia, then the rest.
const chatLanguages = {
  'ar': 'العربية',
  'en': 'English',
  'ur': 'اردو',
  'hi': 'हिन्दी',
  'bn': 'বাংলা',
  'fil': 'Filipino',
  'id': 'Indonesia',
  'ne': 'नेपाली',
  'ml': 'മലയാളം',
  'ta': 'தமிழ்',
  'tr': 'Türkçe',
  'so': 'Soomaali',
  'am': 'አማርኛ',
  'zh': '中文',
  'ko': '한국어',
  'de': 'Deutsch',
  'fr': 'Français',
  'es': 'Español',
  'ru': 'Русский',
  'fa': 'فارسی',
};
