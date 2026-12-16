import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:pinenacl/x25519.dart' as nacl;
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/macs/hmac.dart';

import '../cloud.dart';

const teamRoles = ['Leitung', 'Koordination', 'Lage'];
const teamStates = ['Offen', 'In Arbeit', 'Erledigt'];

String randomToken([int n = 16]) =>
    base64UrlEncode(nacl.PineNaClUtils.randombytes(n)).replaceAll('=', '');

Uint8List _derive((String, String) input) {
  final password = utf8.encode(input.$1);
  final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
    ..init(Pbkdf2Parameters(base64Decode(input.$2), 600000, 32));
  try {
    return kdf.process(password);
  } finally {
    password.fillRange(0, password.length, 0);
  }
}

class DeskException implements Exception {
  const DeskException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Separate accounts, exercise seats and confirmed live snapshots. No code,
/// verifier or offline entitlement is sent to Firebase.
class DeskAccess {
  DeskAccess(String profile, {int Function()? clock})
    : prefix = 'r27.desk.1.${sha256.convert(utf8.encode(profile))}',
      _clock = clock ?? _systemClock;
  static int _systemClock() => DateTime.now().millisecondsSinceEpoch;
  final int Function() _clock;
  final String prefix;
  int get now => _clock();
  static const lifetime = Duration(hours: 24);
  static const inactivity = Duration(minutes: 5);
  String _pin(String seat) => '$prefix.code.$seat';
  String get _cache => '$prefix.confirmed';
  String get _exercise => '$prefix.exercise';
  String get _key => '$prefix.key';
  static bool allowedCode(String code) =>
      RegExp(r'^\d{8,16}$').hasMatch(code) &&
      code.split('').toSet().length > 1 &&
      !'012345678901234567890123456789'.contains(code) &&
      !'987654321098765432109876543210'.contains(code);

  Future<JsonMap?> _read(String key) async {
    final raw = await vault.read(key: key);
    return raw == null ? null : jsonDecode(raw) as JsonMap;
  }

  Future<bool> hasCode(String seat) async => await _read(_pin(seat)) != null;

  Future<void> unlock(String seat, String code, {required bool create}) async {
    final key = _pin(seat);
    final old = await _read(key);
    if (create != (old == null)) {
      throw const DeskException(
        'Der Zugang hat sich geändert. Bitte neu öffnen.',
      );
    }
    if (old == null && !allowedCode(code)) {
      throw const DeskException(
        'Wähle 8 bis 16 Ziffern ohne einfache Zahlenfolge.',
      );
    }
    final remaining = (old?['until'] as int? ?? 0) - now;
    if (remaining > 0) {
      throw DeskException(
        'Erneut versuchen in ${(remaining / 1000).ceil()} Sekunden.',
      );
    }
    final salt =
        old?['salt'] as String? ??
        base64Encode(nacl.PineNaClUtils.randombytes(16));
    final hash = await compute(_derive, (code, salt));
    try {
      if (old != null) {
        final expected = base64Decode(old['verifier']);
        var diff = expected.length ^ hash.length;
        for (var i = 0; i < hash.length; i++) {
          diff |= hash[i] ^ (i < expected.length ? expected[i] : 0);
        }
        if (diff != 0) {
          final failures = (old['failures'] as int? ?? 0) + 1;
          final seconds = min(3600, 2 << min(11, failures - 1));
          await vault.write(
            key: key,
            value: jsonEncode({
              ...old,
              'failures': failures,
              'until': now + seconds * 1000,
            }),
          );
          throw DeskException(
            'Falscher Code. Erneut versuchen in $seconds Sekunden.',
          );
        }
      }
      await vault.write(
        key: key,
        value: jsonEncode({
          'salt': salt,
          'verifier': base64Encode(hash),
          'failures': 0,
          'until': 0,
        }),
      );
    } finally {
      hash.fillRange(0, hash.length, 0);
    }
  }

  Future<void> erase() async {
    for (final k in [
      _key,
      _cache,
      _exercise,
      _pin('live'),
      ...teamRoles.map(_pin),
    ]) {
      await vault.delete(key: k);
    }
  }

  // The keychain protects the wrapping key separately from both sealed blobs.
  Future<nacl.SecretBox> _box({required bool create}) async {
    var key = await vault.read(key: _key);
    if (key == null && create) {
      key = base64Encode(nacl.PineNaClUtils.randombytes(32));
      await vault.write(key: _key, value: key);
    }
    if (key == null) {
      throw const DeskException('Lokaler Geräteschlüssel fehlt.');
    }
    return nacl.SecretBox(base64Decode(key));
  }

  Future<JsonMap?> _open(String key) async {
    final raw = await vault.read(key: key);
    if (raw == null) return null;
    final box = await _box(create: false);
    final data =
        jsonDecode(
              utf8.decode(
                box.decrypt(nacl.EncryptedMessage.fromList(base64Decode(raw))),
              ),
            )
            as JsonMap;
    if (data['scope'] != key) throw const FormatException();
    return data['value'] as JsonMap;
  }

  Future<void> _seal(String key, JsonMap value) async {
    final box = await _box(create: true);
    final payload = utf8.encode(jsonEncode({'scope': key, 'value': value}));
    final encrypted = box.encrypt(payload).asTypedList;
    await vault.write(key: key, value: base64Encode(encrypted));
  }

  Future<void> forgetConfirmation() => vault.delete(key: _cache);
  Future<void> confirm(JsonMap team, int at) =>
      _seal(_cache, {'at': at, 'team': team});
  bool current(int at) =>
      at > 0 && now >= at && now - at < lifetime.inMilliseconds;
  Future<JsonMap?> confirmed() async {
    final data = await _open(_cache);
    if (data != null && !current(data['at'] as int)) {
      await forgetConfirmation();
      return null;
    }
    return data;
  }

  Future<void> saveExercise(JsonMap team) => _seal(_exercise, team);
  Future<JsonMap?> readExercise() => _open(_exercise);
}
