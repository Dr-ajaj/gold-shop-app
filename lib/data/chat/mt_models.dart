/// The translation files of Firefox (Mozilla, MPL-2.0) the chats translate with
/// on the device, pinned. Written by tool/mt_models.py; not by hand.
library;

class MtFile {
  const MtFile(this.role, this.path, this.size, this.sha256);

  /// 'model', 'shortlist' or 'vocab' (two of them: the source's, then the target's).
  final String role;

  /// In Mozilla's public bucket (supabase/functions/mt reads it from there).
  final String path;

  /// Packed, as downloaded; [sha256] is of the unpacked file.
  final int size;
  final String sha256;
}

/// From or into English only: two other languages go through it.
const mtModels = <String, List<MtFile>>{
  'ar-en': [
    MtFile('model', 'models/ar-en/retrain_base-memory_X9fDxFreTOCslPKzb1CXTg/exported/model.aren.intgemm.alphas.bin.gz', 23224456, '7b7af0282dc5f4d8805b9a298c2fa828967e3f09ca10f1942ebeea0b2cfc12fa'),
    MtFile('shortlist', 'models/ar-en/retrain_base-memory_X9fDxFreTOCslPKzb1CXTg/exported/lex.50.50.aren.s2t.bin.gz', 2259861, '4b45f14dbea40d368093a13563fc1ca48457ee70c1291c82b206f3baff210081'),
    MtFile('vocab', 'models/ar-en/retrain_base-memory_X9fDxFreTOCslPKzb1CXTg/exported/vocab.aren.spm.gz', 416700, '51b4ee3f828d10015464523d0b4f5a6c086b0b2a9bde716a581001cf6c260366'),
  ],
  'en-ar': [
    MtFile('model', 'models/en-ar/retrain_base-memory_G3CmhwG_TZext3cys-udHg/exported/model.enar.intgemm.alphas.bin.gz', 22857819, 'ae659d7045fc2e5d6ba50583586a5d94ee4358d92c019847e37b57a0e627faa8'),
    MtFile('shortlist', 'models/en-ar/retrain_base-memory_G3CmhwG_TZext3cys-udHg/exported/lex.50.50.enar.s2t.bin.gz', 1639219, '2b7194817c5dd9225ca90c0d908cc92e1d6d1f45625781a5feb037ac568d6a61'),
    MtFile('vocab', 'models/en-ar/retrain_base-memory_G3CmhwG_TZext3cys-udHg/exported/vocab.enar.spm.gz', 418930, '8d93c54aa5e2044c416ec680b5ff9af0227bd698521666e8b1a1ea1b041fbae8'),
  ],
  'ur-en': [
    MtFile('model', 'models/ur-en/indictrans2-bt_UkKC_Ph4SVqxtSbkfmVM2g/exported/model.uren.intgemm.alphas.bin.gz', 22876447, '4915518d1699fb72c390603605d3ead9fb87a8c2f70092089a27df22a7c540d0'),
    MtFile('shortlist', 'models/ur-en/indictrans2-bt_UkKC_Ph4SVqxtSbkfmVM2g/exported/lex.50.50.uren.s2t.bin.gz', 1833159, 'afe891a57dc54974e322fc30feda41f32b5d7d2697a03bfc649dac5e079ae81e'),
    MtFile('vocab', 'models/ur-en/indictrans2-bt_UkKC_Ph4SVqxtSbkfmVM2g/exported/vocab.uren.spm.gz', 418061, '48304e0f0e30cd69a0d50f0fc61ba6ac2d75f86bab70d7ee59f7af14099e2e28'),
  ],
  'en-ur': [
    MtFile('model', 'models/en-ur/indictrans2_SUOSu0mESlOMc6IkS5_3sQ/exported/model.enur.intgemm.alphas.bin.gz', 22684591, '0c29a5776a42ccb68f7969f41e64c0cd7a16ff00a5bfed0ed2809039febc202e'),
    MtFile('shortlist', 'models/en-ur/indictrans2_SUOSu0mESlOMc6IkS5_3sQ/exported/lex.50.50.enur.s2t.bin.gz', 1498625, '64fb95c1f2c782cc76227b5d3a09e08cb30fea7b14a27aad69b929ad25f24401'),
    MtFile('vocab', 'models/en-ur/indictrans2_SUOSu0mESlOMc6IkS5_3sQ/exported/vocab.enur.spm.gz', 417745, '24be4dacbcb080e4dba5cd025fbb90113de346dcb49930520f49fed484ac2d1f'),
  ],
  'hi-en': [
    MtFile('model', 'models/hi-en/h1-2025_IcUQD-GbSJWB6WV08oDoEw/exported/model.hien.intgemm.alphas.bin.gz', 12752013, 'c82fd6ed3794b79fb9dde0718a22324502a408a9eca73497b5d0a4b8024ec6de'),
    MtFile('shortlist', 'models/hi-en/h1-2025_IcUQD-GbSJWB6WV08oDoEw/exported/lex.50.50.hien.s2t.bin.gz', 2319675, 'e789be33dfdb639e98f5cf9eb01aa945ec3c882f68f3c8860389cf846f0112d8'),
    MtFile('vocab', 'models/hi-en/h1-2025_IcUQD-GbSJWB6WV08oDoEw/exported/vocab.hien.spm.gz', 430096, '9cbc02094ac2ebd75211b3bb6789a9d6fa112ce3c08e897f1645f18b21fbab00'),
  ],
  'en-hi': [
    MtFile('model', 'models/en-hi/h1-2025_KoJuCNf_Q42R2Bz6j2jlOQ/exported/model.enhi.intgemm.alphas.bin.gz', 12736263, '18682fa6aa1c1b2f78a6fcbcb354755094d623e65436ef7821720c5213e11a49'),
    MtFile('shortlist', 'models/en-hi/h1-2025_KoJuCNf_Q42R2Bz6j2jlOQ/exported/lex.50.50.enhi.s2t.bin.gz', 1690062, 'b473f6fe41cdb7c1dbeeb714fc50314feab77b0af2b2da6f7830ee14492dd847'),
    MtFile('vocab', 'models/en-hi/h1-2025_KoJuCNf_Q42R2Bz6j2jlOQ/exported/vocab.enhi.spm.gz', 430026, '8017cbf812bae400794c424699b89de90db06ac7a4ca67a420013a9f68b270c1'),
  ],
  'bn-en': [
    MtFile('model', 'models/bn-en/h1-2025_XcpBlhA1SyOJCH2UzoIMyQ/exported/model.bnen.intgemm.alphas.bin.gz', 12665857, '14c1d9e92918e8d04cb0ed351ae386c3b5d5c62a6dc601d9515f4c7e6c2a3a56'),
    MtFile('shortlist', 'models/bn-en/h1-2025_XcpBlhA1SyOJCH2UzoIMyQ/exported/lex.50.50.bnen.s2t.bin.gz', 2264284, 'aea901a6bd8722962551c0349b8570af684444028b62bbff465be9931e6e9800'),
    MtFile('vocab', 'models/bn-en/h1-2025_XcpBlhA1SyOJCH2UzoIMyQ/exported/vocab.bnen.spm.gz', 437571, '8a6a4de992ccd47bae4227ec6420866374137d6cc88ed6e8b2f16b36322a9d37'),
  ],
  'en-bn': [
    MtFile('model', 'models/en-bn/h1-2025_TYlSskC_Sk6lBlfWRetXmg/exported/model.enbn.intgemm.alphas.bin.gz', 12821521, 'b63c8d5f8fdc1fcb8bbb2d20c751faab94af67ee1822427665119c93a11f6596'),
    MtFile('shortlist', 'models/en-bn/h1-2025_TYlSskC_Sk6lBlfWRetXmg/exported/lex.50.50.enbn.s2t.bin.gz', 1607697, '74ad4234a0a9cf57b21d99b34fefc14f7c731d7e76da7940eb0155c13a234b5e'),
    MtFile('vocab', 'models/en-bn/h1-2025_TYlSskC_Sk6lBlfWRetXmg/exported/vocab.enbn.spm.gz', 437373, '8895bebb290adc2a5ef46710d81be13d341883a8c6c233e0c060f968df0deef4'),
  ],
  'tl-en': [
    MtFile('model', 'models/tl-en/next26-nllb-bc09_d-OV7HWbQLiAMXe-r1_EoA/exported/model.tlen.intgemm.alphas.bin.gz', 23110247, 'be2e4b60b2be35d8f32e3f68f0a3a567e6a4a27c521d5a9fd6017d1e47599e37'),
    MtFile('shortlist', 'models/tl-en/next26-nllb-bc09_d-OV7HWbQLiAMXe-r1_EoA/exported/lex.50.50.tlen.s2t.bin.gz', 2546344, '1b008e03e1de8894a33e534ac6fdf6222ec8fc8c13fb8b5c8485fdcb1a2e77ee'),
    MtFile('vocab', 'models/tl-en/next26-nllb-bc09_d-OV7HWbQLiAMXe-r1_EoA/exported/vocab.tlen.spm.gz', 408906, '87fc7d825b65eaf53d53efbd7f95125b8b4b92768b763a73ecf569ebfb789992'),
  ],
  'en-tl': [
    MtFile('model', 'models/en-tl/next26-nllb-bc09_DGa0cH2-QKOhfrPkVbnJFQ/exported/model.entl.intgemm.alphas.bin.gz', 23500661, '33b71965ab9c9c533c63444551c9483e811dd540e75e4cfe21d062a83a60b72f'),
    MtFile('shortlist', 'models/en-tl/next26-nllb-bc09_DGa0cH2-QKOhfrPkVbnJFQ/exported/lex.50.50.entl.s2t.bin.gz', 1412886, '6e129305669e4b79ac6fed8f9f4bea3b7f1372440bc26670d94b40a4f3398164'),
    MtFile('vocab', 'models/en-tl/next26-nllb-bc09_DGa0cH2-QKOhfrPkVbnJFQ/exported/vocab.entl.spm.gz', 408817, 'bc9fe1743f2ef0b91c71506c47b0344ef9d3ce6047becfbced81c6c6dbb6109b'),
  ],
  'id-en': [
    MtFile('model', 'models/id-en/spring-2024_Yl0wXq-iQE6G9PpA3AQfcg/exported/model.iden.intgemm.alphas.bin.gz', 13010657, 'eeed3d8c2c78ec7011b31b2419e1d2dfdf2a7cc0ee0dbb1fcd164c934cb5d328'),
    MtFile('shortlist', 'models/id-en/spring-2024_Yl0wXq-iQE6G9PpA3AQfcg/exported/lex.50.50.iden.s2t.bin.gz', 1818222, '7a543087d4e9c1fe2f6b6f735b5e31aeadab80235e734c0388278722042ee3a2'),
    MtFile('vocab', 'models/id-en/spring-2024_Yl0wXq-iQE6G9PpA3AQfcg/exported/vocab.iden.spm.gz', 379859, 'a2dd1462abd17cccbbf3fefc562131f06b293f8ff6a5efad73ebb0176810d835'),
  ],
  'en-id': [
    MtFile('model', 'models/en-id/spring-2024_bbjDBFoDTNGSUo2if3ET_A/exported/model.enid.intgemm.alphas.bin.gz', 12503257, 'f81f13eef703a4e0650ffc3138a0f4bab7b6c8bfd173ef1b7bda68d16b8bc7e8'),
    MtFile('shortlist', 'models/en-id/spring-2024_bbjDBFoDTNGSUo2if3ET_A/exported/lex.50.50.enid.s2t.bin.gz', 1734565, 'd37f72bcab6e7bc52fd223350f95521b5810bb2486a97275f86077988fced3f4'),
    MtFile('vocab', 'models/en-id/spring-2024_bbjDBFoDTNGSUo2if3ET_A/exported/vocab.enid.spm.gz', 379806, '61bc7db24d3b6de638a02a280580a273fe0c942ecbe8a8204b2f81978211db22'),
  ],
  'ml-en': [
    MtFile('model', 'models/ml-en/h1-2025_Ahkzk6jNTAut7rz6laKkGQ/exported/model.mlen.intgemm.alphas.bin.gz', 12792306, '5480719a5a8ac43acdf28db1c89a4d60837a475e1120ea0c4e021c4d5b7e6fd6'),
    MtFile('shortlist', 'models/ml-en/h1-2025_Ahkzk6jNTAut7rz6laKkGQ/exported/lex.50.50.mlen.s2t.bin.gz', 2296381, 'afb882ad10c9540c12fa105e1e5418a54ec8117f11c4f17d998adf1d445e308c'),
    MtFile('vocab', 'models/ml-en/h1-2025_Ahkzk6jNTAut7rz6laKkGQ/exported/vocab.mlen.spm.gz', 454911, 'c6b2150c85a18cae437d4e7245ef29d4b3629b2c611fce812d115a59c3b80efe'),
  ],
  'en-ml': [
    MtFile('model', 'models/en-ml/h1-2025_UylcthuMRoelqd6lsCbXJw/exported/model.enml.intgemm.alphas.bin.gz', 12570038, 'c461749c8315f6417104cf4df32e5063e86cb101203f9629512294c1c8ab5337'),
    MtFile('shortlist', 'models/en-ml/h1-2025_UylcthuMRoelqd6lsCbXJw/exported/lex.50.50.enml.s2t.bin.gz', 1275347, '4a37286742244a130548b79823c9707bc0e56f373361e2cb56402f82e862c2b0'),
    MtFile('vocab', 'models/en-ml/h1-2025_UylcthuMRoelqd6lsCbXJw/exported/vocab.enml.spm.gz', 454768, '8282614894087e4ffab325cbdb3aeeba35677f770ef8f253c189b392fe1f4d52'),
  ],
  'ta-en': [
    MtFile('model', 'models/ta-en/next26_dwRqBIcMSDG7drW2_xDIMA/exported/model.taen.intgemm.alphas.bin.gz', 23526938, '5413fca6c35cd9c50157df1ebd425d6ca02713bfedc1ba7e5fb3050a437b13b6'),
    MtFile('shortlist', 'models/ta-en/next26_dwRqBIcMSDG7drW2_xDIMA/exported/lex.50.50.taen.s2t.bin.gz', 2410364, '2eb77117d9997984fe700c386126865a6ca951fcfb78b3c29b2921a6a770d63a'),
    MtFile('vocab', 'models/ta-en/next26_dwRqBIcMSDG7drW2_xDIMA/exported/vocab.taen.spm.gz', 451486, '5ce5f840335d9cbbbd76ef160ee2566ebe239d820d66a827996f40dd01467a92'),
  ],
  'en-ta': [
    MtFile('model', 'models/en-ta/h1-2025_aPztISjSRums11fBuT--4A/exported/model.enta.intgemm.alphas.bin.gz', 12645399, '8c7d9ba830c15e2ba89a70307f301a62b7b2a51ae1e9f9a3938843eaa875af3d'),
    MtFile('shortlist', 'models/en-ta/h1-2025_aPztISjSRums11fBuT--4A/exported/lex.50.50.enta.s2t.bin.gz', 1453949, '1c8a503dd72f1c59e0ee0a231bda8acfba510e38f767039c1daedf21d2e84fc4'),
    MtFile('vocab', 'models/en-ta/h1-2025_aPztISjSRums11fBuT--4A/exported/vocab.enta.spm.gz', 446752, '52a02652818903c82d4f2dd680aa89ee8993eaad40c04d3496ef119cb75fb710'),
  ],
  'tr-en': [
    MtFile('model', 'models/tr-en/statmt_xxxxxxxxRxSxxxxxxxxxxA/exported/model.tren.intgemm.alphas.bin.gz', 12362908, 'bd18594ac5a7f1d9997e7ea5bd80272082219cf8b1ce604766e4f207eb86abbf'),
    MtFile('shortlist', 'models/tr-en/statmt_xxxxxxxxRxSxxxxxxxxxxA/exported/lex.50.50.tren.s2t.bin.gz', 2470683, 'd3374ab5267a73ee1aa1d926a298bd349426835f40856991ee959bc5cd4f9fce'),
    MtFile('vocab', 'models/tr-en/statmt_xxxxxxxxRxSxxxxxxxxxxA/exported/vocab.tren.spm.gz', 409060, 'ed328e589a3ccd70fd3ce7773fc3c01d8b7b18c687464cacf17fd40a8c0daadd'),
  ],
  'en-tr': [
    MtFile('model', 'models/en-tr/spring-2024_LiFGeNrEQpKdNlziG2qP_A/exported/model.entr.intgemm.alphas.bin.gz', 13159314, 'ea3cd4ee09de190df265c78d84260e277a9a8a3ddff05eb55d72afe7fc0fdbf4'),
    MtFile('shortlist', 'models/en-tr/spring-2024_LiFGeNrEQpKdNlziG2qP_A/exported/lex.50.50.entr.s2t.bin.gz', 1546258, '3aba0be842bd4c192659c781e6fdce8eb9b2b1fff29a40d22f75da369d59f46f'),
    MtFile('vocab', 'models/en-tr/spring-2024_LiFGeNrEQpKdNlziG2qP_A/exported/vocab.entr.spm.gz', 395473, 'a220363d60391f7ce3df8ec9785424dbc00c24d5786d1a4308cf8ca3ed3385c2'),
  ],
  'zh-en': [
    MtFile('model', 'models/zh-en/cjk_retrain_base-memory_cNY_yaJCStGwnTeXgW8A5w/exported/model.zhen.intgemm.alphas.bin.gz', 32726806, '5cd149601802fc8a18124a1c1306144dbbedc058630c4ddb2d53aa76fa9c7c06'),
    MtFile('shortlist', 'models/zh-en/cjk_retrain_base-memory_cNY_yaJCStGwnTeXgW8A5w/exported/lex.50.50.zhen.s2t.bin.gz', 4822158, '8524dd4c93ffd7f0ae7be32f77a7c14fea7cdbbebe34ea6ad0ec368d5ddd8b13'),
    MtFile('vocab', 'models/zh-en/cjk_retrain_base-memory_cNY_yaJCStGwnTeXgW8A5w/exported/vocab.zhen.spm.gz', 738862, 'dff594318ab7d8b7b60b844ab98ebe6b932ae8045fab15235404c787715965b3'),
  ],
  'en-zh': [
    MtFile('model', 'models/en-zh/llmaat_finetune10M_qe8_f2_ByQcSxGXQRqGi-UTxYE43g/exported/model.enzh.intgemm.alphas.bin.gz', 33375922, '4e5accc141373565ddc8fa1565bceaa8d0c3482a82cab8131c719ebcc6c2157c'),
    MtFile('shortlist', 'models/en-zh/llmaat_finetune10M_qe8_f2_ByQcSxGXQRqGi-UTxYE43g/exported/lex.50.50.enzh.s2t.bin.gz', 2536039, '8575d8daa10e2dbff316dcdf8e1ce475357bcc2c92bdc63b736a2d5add22f681'),
    MtFile('vocab', 'models/en-zh/llmaat_finetune10M_qe8_f2_ByQcSxGXQRqGi-UTxYE43g/exported/srcvocab.enzh.spm.gz', 407784, 'bd9b65504acc6d9726dd281f7defc2adb7c2c22d0688fe2f84697de25197c8c5'),
    MtFile('vocab', 'models/en-zh/llmaat_finetune10M_qe8_f2_ByQcSxGXQRqGi-UTxYE43g/exported/trgvocab.enzh.spm.gz', 425748, 'aded6993c36e440284d11cec3f6b8aef9c0e43188a772d80be342a713adf223d'),
  ],
  'ko-en': [
    MtFile('model', 'models/ko-en/cjk_retrain_base-memory_QgYNtG3BTzKBFSV1wl06Pg/exported/model.koen.intgemm.alphas.bin.gz', 32152814, '7cb30cbc0a86e242084756445268a2346136771c92b884d9b4ebb077f67d5507'),
    MtFile('shortlist', 'models/ko-en/cjk_retrain_base-memory_QgYNtG3BTzKBFSV1wl06Pg/exported/lex.50.50.koen.s2t.bin.gz', 4381854, 'b26291f063ce216a74239275f0485534a38111203e59d42a2a56ba62d6eeb196'),
    MtFile('vocab', 'models/ko-en/cjk_retrain_base-memory_QgYNtG3BTzKBFSV1wl06Pg/exported/vocab.koen.spm.gz', 706864, '1c72b740ab793cdc3a8f16913dd6b4e806c77421077dd2d85edeb7be38418598'),
  ],
  'en-ko': [
    MtFile('model', 'models/en-ko/cjk_retrain_base-memory_GP50C3MpQ9apCWZOW-f3PA/exported/model.enko.intgemm.alphas.bin.gz', 33738001, 'ffe5ef2ce3f2e944055e35310bab186f6a70d533a0ee4394adf716a0e383afbb'),
    MtFile('shortlist', 'models/en-ko/cjk_retrain_base-memory_GP50C3MpQ9apCWZOW-f3PA/exported/lex.50.50.enko.s2t.bin.gz', 3471311, '96efba97d4bb93ab362e5569bea0f115184d2f68d63b67305ee663c18e32fbeb'),
    MtFile('vocab', 'models/en-ko/cjk_retrain_base-memory_GP50C3MpQ9apCWZOW-f3PA/exported/srcvocab.enko.spm.gz', 402480, '8d4e3141868efd410eb86c2b60d41aa6bc6b46e4c4b2c0b85e3792493c69d802'),
    MtFile('vocab', 'models/en-ko/cjk_retrain_base-memory_GP50C3MpQ9apCWZOW-f3PA/exported/trgvocab.enko.spm.gz', 412614, '2ece21b28dd7022d36127d17423a74dabf544787dfc1cf614f7b565f93a4a1d3'),
  ],
  'de-en': [
    MtFile('model', 'models/de-en/retrain_hr2_WZOW24i4QJmIib61LeHfwg/exported/model.deen.intgemm.alphas.bin.gz', 22403755, '3e6f7c2c2425d10824797270b382bee718ff34af2cab9308841c82ca46dc6f20'),
    MtFile('shortlist', 'models/de-en/retrain_hr2_WZOW24i4QJmIib61LeHfwg/exported/lex.50.50.deen.s2t.bin.gz', 2626658, '113b98460468360cca68c042e1cddf49c4e1931cbb975ed04349c9a3bd607010'),
    MtFile('vocab', 'models/de-en/retrain_hr2_WZOW24i4QJmIib61LeHfwg/exported/vocab.deen.spm.gz', 413879, '69f730becafa48e3bb2c244eab66456877c08959a02f2bd5519b5a3088b62f9c'),
  ],
  'en-de': [
    MtFile('model', 'models/en-de/retrain_hr_fix_names_SCgGhxUPQ2WAECHLRtzrMg/exported/model.ende.intgemm.alphas.bin.gz', 22992073, '8df29d9494d19f47fd5d97c6a73474c6f657e9f81c1a607c431d02befdf3810f'),
    MtFile('shortlist', 'models/en-de/retrain_hr_fix_names_SCgGhxUPQ2WAECHLRtzrMg/exported/lex.50.50.ende.s2t.bin.gz', 2314750, '7ed39f1cffbd68a27ddf05bbfe068de2060f1d7e69f1a20e27ae923551dd7393'),
    MtFile('vocab', 'models/en-de/retrain_hr_fix_names_SCgGhxUPQ2WAECHLRtzrMg/exported/vocab.ende.spm.gz', 413879, '69f730becafa48e3bb2c244eab66456877c08959a02f2bd5519b5a3088b62f9c'),
  ],
  'fr-en': [
    MtFile('model', 'models/fr-en/retrain_hr_EFgIftH_RrCyzl5gjemVNg/exported/model.fren.intgemm.alphas.bin.gz', 23175075, '15f997bc0d13808b0b0fbd0786e684a3c8a52adcd8071844b76123fdacbf2b90'),
    MtFile('shortlist', 'models/fr-en/retrain_hr_EFgIftH_RrCyzl5gjemVNg/exported/lex.50.50.fren.s2t.bin.gz', 2649934, '87c6752ea908f5f0347c10ac0cf7d80d9c2f4f20c81c90168f3e8230b56d4440'),
    MtFile('vocab', 'models/fr-en/retrain_hr_EFgIftH_RrCyzl5gjemVNg/exported/vocab.fren.spm.gz', 409706, '783abf3abe075afdf8d85d233994bef2c3a064e935ab1bed946820aff6ac002a'),
  ],
  'en-fr': [
    MtFile('model', 'models/en-fr/retrain_hr_NLIxDbE1TBGyOTI-zwZagw/exported/model.enfr.intgemm.alphas.bin.gz', 23045432, '6322e296d4fecfe395a8d5723da4ec37ecbe6d7613bb1dfcf4b28e2a47498b68'),
    MtFile('shortlist', 'models/en-fr/retrain_hr_NLIxDbE1TBGyOTI-zwZagw/exported/lex.50.50.enfr.s2t.bin.gz', 2297334, '2585ed98d3af0bc949865aedeb390493d591f56870814376e73e4144c41ed059'),
    MtFile('vocab', 'models/en-fr/retrain_hr_NLIxDbE1TBGyOTI-zwZagw/exported/vocab.enfr.spm.gz', 409706, '783abf3abe075afdf8d85d233994bef2c3a064e935ab1bed946820aff6ac002a'),
  ],
  'es-en': [
    MtFile('model', 'models/es-en/retrain_hr_HbNjJ60BTwmVTbhfFxuduA/exported/model.esen.intgemm.alphas.bin.gz', 23288494, '4aed7734152ae0045d1a69ae49c86cfda18f53c61f90e95e1d1de1c7c7c3b033'),
    MtFile('shortlist', 'models/es-en/retrain_hr_HbNjJ60BTwmVTbhfFxuduA/exported/lex.50.50.esen.s2t.bin.gz', 2543246, 'e2610211d3b9577d012638fe7e7e74ed7b4b708ce96b9e792e67c282a6492daa'),
    MtFile('vocab', 'models/es-en/retrain_hr_HbNjJ60BTwmVTbhfFxuduA/exported/vocab.esen.spm.gz', 409312, '5ae254fa9b15aa182e70fd2a6186b1333c63a29a48043a9224c6aa4fcac058ad'),
  ],
  'en-es': [
    MtFile('model', 'models/en-es/retrain_hr_fix_names_CUAEXUHoQum_cFqh-ZAryw/exported/model.enes.intgemm.alphas.bin.gz', 22698792, '3b1c399511c01c84c36fae5c0524df44096288efdc8236e182b5c97d7ad2244c'),
    MtFile('shortlist', 'models/en-es/retrain_hr_fix_names_CUAEXUHoQum_cFqh-ZAryw/exported/lex.50.50.enes.s2t.bin.gz', 2265250, '7d51237c0a07027dcd61643cfbbb0f8c48597d19907ef53d2cae9d6bec2cf25c'),
    MtFile('vocab', 'models/en-es/retrain_hr_fix_names_CUAEXUHoQum_cFqh-ZAryw/exported/vocab.enes.spm.gz', 409312, '5ae254fa9b15aa182e70fd2a6186b1333c63a29a48043a9224c6aa4fcac058ad'),
  ],
  'ru-en': [
    MtFile('model', 'models/ru-en/spring-2024_QrcdYgbwS7e7xbhtOSdoNQ/exported/model.ruen.intgemm.alphas.bin.gz', 12613599, 'b1d85c13cfbb05e1d326dd6f0fb5ef270a2011b547450260f96567a93f446c94'),
    MtFile('shortlist', 'models/ru-en/spring-2024_QrcdYgbwS7e7xbhtOSdoNQ/exported/lex.50.50.ruen.s2t.bin.gz', 1962008, 'f654693577505fd38b1f3d220cdd4ffffbb45afb900a60cf751f0724eadc74e0'),
    MtFile('vocab', 'models/ru-en/spring-2024_QrcdYgbwS7e7xbhtOSdoNQ/exported/vocab.ruen.spm.gz', 419860, '93bdc941b16e523695c319f74778bca9fd8b75a25ad75020cdc98aef74cdc0fc'),
  ],
  'en-ru': [
    MtFile('model', 'models/en-ru/retrain_base-memory_KJ23-iDVTcymG1ZldWY17w/exported/model.enru.intgemm.alphas.bin.gz', 21988864, '184cb5cda528eeefc0f75f5d0035d787b71d74af135e3c5608d01ae02ecfb920'),
    MtFile('shortlist', 'models/en-ru/retrain_base-memory_KJ23-iDVTcymG1ZldWY17w/exported/lex.50.50.enru.s2t.bin.gz', 1378563, '4d91839726b960e70b6d05c53d0cffd16262832b1c0e1ea99d66f412dcc6a239'),
    MtFile('vocab', 'models/en-ru/retrain_base-memory_KJ23-iDVTcymG1ZldWY17w/exported/vocab.enru.spm.gz', 419005, '56ee63e14e8cb926c394242adc3ed7cc602644c3d33058cff2ce2959d52a6258'),
  ],
  'fa-en': [
    MtFile('model', 'models/fa-en/h1-2025_dyvKzoMQToKWHx7bbP-TtQ/exported/model.faen.intgemm.alphas.bin.gz', 13071390, 'aa326306c177e11129de5bfeba518abc499c0b6005492766748a9c9ea6f4c712'),
    MtFile('shortlist', 'models/fa-en/h1-2025_dyvKzoMQToKWHx7bbP-TtQ/exported/lex.50.50.faen.s2t.bin.gz', 1939291, '4828cb060bd4375f8aabb85fed39c18aca52b738838394546f2ddbf707a6f28e'),
    MtFile('vocab', 'models/fa-en/h1-2025_dyvKzoMQToKWHx7bbP-TtQ/exported/vocab.faen.spm.gz', 416123, 'bf36943053883d6c0fc98c2985f676a0a37042e796bad0e3df0a813d9d5393f4'),
  ],
  'en-fa': [
    MtFile('model', 'models/en-fa/h1-2025_c_TYU1BOTByxOnnkAunO7g/exported/model.enfa.intgemm.alphas.bin.gz', 13058508, '456ad3952bcc59d208c76baba4dcef340ee4239416bd760d6fec27f9a16228f8'),
    MtFile('shortlist', 'models/en-fa/h1-2025_c_TYU1BOTByxOnnkAunO7g/exported/lex.50.50.enfa.s2t.bin.gz', 1728367, '8542e7fb2bfa3a11b89f8392b8adb0dbbf863cd34569488b7c4535a91c3ae6b4'),
    MtFile('vocab', 'models/en-fa/h1-2025_c_TYU1BOTByxOnnkAunO7g/exported/vocab.enfa.spm.gz', 416223, '6435d3d9d766159fe192ab90892540b438ad7adb7ab4ea4049f68d0b4cdea3bd'),
  ],
};
