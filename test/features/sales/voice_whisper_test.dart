import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/features/sales/voice/voice_parse.dart';

/// What the Windows recogniser (offline Whisper) actually wrote for spoken
/// sales, mistakes included.
void main() {
  test('sales as the recogniser writes them', () {
    final cases = <String, (String, int, double, double?, double?)>{
      'خاتم عيار واحد وعشرين وزنه ثلاثة غرام ونص وستلمت اربع مية وخمسين دولة.': ('خاتم', 21, 3.5, null, 450),
      'أسوارة عيار ثمانية عشر وزنها خمسة وعشرين غرام بسعر الفين دولار للزبون أحمد': ('أسوارة', 18, 25, 2000, null),
      'بعد تقم وزنون 40 غرام عيار واحد وعشرين دفع الف دولة': ('طقم', 21, 40, null, 1000),
      'سلسال سبعة غرام تمنطع شستلمت مية تين دولة': ('سلسال', 18, 7, null, 200),
      'محبس عيار 24 بوزن 5 غرام.': ('محبس', 24, 5, null, null),
      'ختم عيار واحد وعشرين وزنه ثلاثة غرام ونص.': ('خاتم', 21, 3.5, null, null),
    };
    cases.forEach((said, want) {
      final v = parseVoiceSale(said);
      expect((v.name, v.karat, v.weight, v.price, v.paid), want, reason: said);
    });
  });
}
