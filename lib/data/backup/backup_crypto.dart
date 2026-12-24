/// Encrypted shop backup file.
///
/// Each copy has its own random data key, sealed to one or more public keys
/// (X25519 + AES-GCM). The owner's key pair comes from their recovery password,
/// so a device only ever stores the *public* half and can write copies without
/// knowing the password.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart';

const backupFormat = 'gold-shop-backup';
const backupIterations = 200000;

/// X25519 public key of the developer (base64). Empty until it is created, and
/// then copies are sealed to the owner only. Never put a private key here.
const developerBackupKey = '';

final _x25519 = X25519();
final _aes = AesGcm.with256bits();

Uint8List randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
}

Future<SimpleKeyPair> _passwordPair(String password, List<int> salt, int iterations) async {
  final kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
  final seed = await kdf.deriveKeyFromPassword(password: password, nonce: salt);
  return _x25519.newKeyPairFromSeed(await seed.extractBytes());
}

/// Public key (base64) of the recovery password.
Future<String> passwordPublicKey(String password, List<int> salt, {int iterations = backupIterations}) async {
  final pub = await (await _passwordPair(password, salt, iterations)).extractPublicKey();
  return base64Encode(pub.bytes);
}

Future<SecretKey> _wrapKey(SecretKey shared) => Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(secretKey: shared, info: utf8.encode(backupFormat));

List<int> _aad(Object? shop, Object? at) => utf8.encode('$shop|$at');

/// Builds the file for [data]. [recipients]: name → public key (base64).
Future<String> sealBackup({
  required Map<String, Object?> data,
  required String shop,
  required DateTime at,
  required List<int> salt,
  required Map<String, String> recipients,
  int iterations = backupIterations,
}) async {
  final stamp = at.toUtc().toIso8601String();
  final dataKey = await _aes.newSecretKey();
  final raw = await dataKey.extractBytes();
  final keys = <Map<String, Object?>>[];
  for (final r in recipients.entries) {
    if (r.value.isEmpty) continue;
    final eph = await _x25519.newKeyPair();
    final shared = await _x25519.sharedSecretKey(
      keyPair: eph,
      remotePublicKey: SimplePublicKey(base64Decode(r.value), type: KeyPairType.x25519),
    );
    final box = await _aes.encrypt(raw, secretKey: await _wrapKey(shared));
    keys.add({'who': r.key, 'epk': base64Encode((await eph.extractPublicKey()).bytes), 'box': base64Encode(box.concatenation())});
  }
  if (keys.isEmpty) throw StateError('backup has no recipient');
  final packed = GZipEncoder().encode(utf8.encode(jsonEncode(data)))!;
  final box = await _aes.encrypt(packed, secretKey: dataKey, aad: _aad(shop, stamp));
  return jsonEncode({'format': backupFormat, 'v': 1, 'shop': shop, 'at': stamp, 'salt': base64Encode(salt), 'iterations': iterations, 'keys': keys, 'data': base64Encode(box.concatenation())});
}

/// Why a file could not be opened.
enum BackupError { notABackup, wrongPassword, damaged }

class BackupException implements Exception {
  const BackupException(this.error);
  final BackupError error;
  @override
  String toString() => 'BackupException(${error.name})';
}

class OpenedBackup {
  const OpenedBackup({required this.shop, required this.at, required this.data});
  final String shop;
  final DateTime at;
  final Map<String, Object?> data;

  int count(String table) => (data[table] as List?)?.length ?? 0;
}

const developerKeyFormat = 'gold-shop-developer-key';

/// A new developer key pair: the public half goes into [developerBackupKey],
/// [privateFile] stays with the developer only.
Future<({String publicKey, String privateFile})> newDeveloperKey() async {
  final pair = await _x25519.newKeyPair();
  final pub = base64Encode((await pair.extractPublicKey()).bytes);
  final priv = base64Encode(await pair.extractPrivateKeyBytes());
  return (publicKey: pub, privateFile: jsonEncode({'format': developerKeyFormat, 'public': pub, 'private': priv}));
}

/// Opens a file with the owner's recovery password.
Future<OpenedBackup> openBackup(String file, String password) => _open(file, 'owner', (j) => _passwordPair(password, base64Decode(j['salt'] as String), (j['iterations'] as num).toInt()));

/// Opens a file with the developer's key file.
Future<OpenedBackup> openBackupAsDeveloper(String file, String privateFile) => _open(file, 'developer', (_) async {
  final k = (jsonDecode(privateFile) as Map).cast<String, Object?>();
  return _x25519.newKeyPairFromSeed(base64Decode(k['private'] as String));
});

Future<OpenedBackup> _open(String file, String who, Future<SimpleKeyPair> Function(Map<String, Object?> header) keyPair) async {
  final Map<String, Object?> j;
  try {
    j = (jsonDecode(file) as Map).cast<String, Object?>();
    if (j['format'] != backupFormat || j['v'] != 1) throw const BackupException(BackupError.notABackup);
  } catch (_) {
    throw const BackupException(BackupError.notABackup);
  }
  final List<int> raw;
  try {
    final entry = (j['keys'] as List).cast<Map<String, dynamic>>().firstWhere((k) => k['who'] == who);
    final pair = await keyPair(j);
    final shared = await _x25519.sharedSecretKey(
      keyPair: pair,
      remotePublicKey: SimplePublicKey(base64Decode(entry['epk'] as String), type: KeyPairType.x25519),
    );
    raw = await _aes.decrypt(SecretBox.fromConcatenation(base64Decode(entry['box'] as String), nonceLength: 12, macLength: 16), secretKey: await _wrapKey(shared));
  } on SecretBoxAuthenticationError {
    throw const BackupException(BackupError.wrongPassword);
  } catch (_) {
    throw const BackupException(BackupError.damaged);
  }
  try {
    final packed = await _aes.decrypt(SecretBox.fromConcatenation(base64Decode(j['data'] as String), nonceLength: 12, macLength: 16), secretKey: SecretKey(raw), aad: _aad(j['shop'], j['at']));
    final data = (jsonDecode(utf8.decode(GZipDecoder().decodeBytes(packed))) as Map).cast<String, Object?>();
    return OpenedBackup(shop: j['shop'] as String, at: DateTime.parse(j['at'] as String), data: data);
  } catch (_) {
    throw const BackupException(BackupError.damaged);
  }
}
