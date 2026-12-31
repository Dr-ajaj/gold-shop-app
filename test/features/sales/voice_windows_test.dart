import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/features/sales/voice/windows_voice_io.dart';

void main() {
  test('the program\'s answer is read from its JSON line', () {
    const out = 'Started\nDone!\n\nsaid.wav\n----\n{"lang": "ar", "text": " خاتم عيار واحد وعشرين ", "tokens": []}\r\n';
    expect(transcriptOf(out), 'خاتم عيار واحد وعشرين');
    expect(transcriptOf('recognizer created\nDone!'), '');
  });

  test('a recording ends after the pause that follows speech', () {
    final w = SilenceWatch();
    var ended = 0;
    for (var i = 1; i <= 200 && ended == 0; i++) {
      final speaking = i > 5 && i <= 30;
      if (w.add(speaking ? -20 : -55)) ended = i;
    }
    expect(w.heard, isTrue);
    expect(ended, 55);
  });

  test('a recording with nobody speaking ends by itself', () {
    final w = SilenceWatch();
    var ended = 0;
    for (var i = 1; i <= 200 && ended == 0; i++) {
      if (w.add(-55)) ended = i;
    }
    expect((w.heard, ended), (false, 80));
  });
}
