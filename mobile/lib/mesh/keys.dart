part of 'mesh.dart';

class _Identity {
  _Identity(MeshMap db, this.name)
    : signer = ed.SigningKey(seed: _u(db['ed'])),
      secret = nacl.PrivateKey(_u(db['x']));
  final String name;
  final ed.SigningKey signer;
  final nacl.PrivateKey secret;
  late final String verify = _b(signer.verifyKey);
  late final String exchange = _b(secret.publicKey);
  late final String id = _keyId(verify, exchange);
  late final String card = _b(
    _enc({
      'name': name,
      'ed': verify,
      'x': exchange,
      'sig': sign(['rescue27-identity-1', name, verify, exchange]),
    }),
  );
  String sign(Object payload) => _b(signer.sign(_enc(payload)).signature);
  nacl.Box box(MeshMap peer) => nacl.Box(
    myPrivateKey: secret,
    theirPublicKey: nacl.PublicKey(_u(peer['x'])),
  );
}

String _keyId(String edKey, String xKey) =>
    _b(sha256.convert(_enc([edKey, xKey])).bytes.sublist(0, 20));
void _verify(String key, Object data, String signature) {
  final check = ed.VerifyKey(_u(key));
  _check(
    check.verify(signature: ed.Signature(_u(signature)), message: _enc(data)),
  );
}

MeshMap _card(String card) {
  try {
    _check(card.length < 900);
    final raw = _parse(_u(card));
    final name = raw['name'] as String;
    final verify = raw['ed'] as String;
    final exchange = raw['x'] as String;
    _check(
      name.trim().isNotEmpty &&
          name.length <= 60 &&
          verify.length == 43 &&
          exchange.length == 43 &&
          _u(exchange).length == 32 &&
          _u(exchange).any((b) => b != 0) &&
          _u(verify).any((b) => b != 0) &&
          _b(_u(verify)) == verify &&
          _b(_u(exchange)) == exchange,
    );
    _verify(verify, [
      'rescue27-identity-1',
      name,
      verify,
      exchange,
    ], raw['sig']);
    return {
      'id': _keyId(verify, exchange),
      'name': name,
      'ed': verify,
      'x': exchange,
    };
  } catch (_) {
    throw const FormatException('Ungültiger Geräteschlüssel.');
  }
}

String _fingerprint(String a, String b) {
  final code = _hash(([a, b]..sort()).join(':')).substring(0, 12).toUpperCase();
  return [
    code.substring(0, 4),
    code.substring(4, 8),
    code.substring(8),
  ].join(' ');
}

/// Three scans prove possession of both private signing keys. The response and
/// finish bind both identities to this one invitation and its random nonce.
class MeshPair {
  MeshPair._(
    this._qr,
    this.stage,
    this.name,
    this.fingerprint,
    this._who,
    this._token,
    this._until,
  );
  final String stage, name, fingerprint, _qr, _token;
  final MeshMap _who;
  final int _until;
}

const _qrPrefix = 'RESCUE27:DORF:1:';
String _encodePair(
  MeshService s,
  String stage,
  String token,
  int until,
  String target,
) {
  final payload = [
    'rescue27-pair-1',
    stage,
    token,
    until,
    s.publicCard,
    target,
  ];
  return _qrPrefix +
      _b(
        _enc({
          's': stage,
          'n': token,
          'e': until,
          'c': s.publicCard,
          't': target,
          'a': s._keys.sign(payload),
        }),
      );
}

String _invite(MeshService s) {
  final nonce = _random();
  final until = s._now + 600000;
  s._pairs.removeWhere((r) => r['stage'] == 'invite' || r['until'] <= s._now);
  s._pairs.add({'stage': 'invite', 'token': nonce, 'until': until});
  unawaited(s._save());
  return _encodePair(s, 'invite', nonce, until, '');
}

MeshPair _inspect(MeshService s, String qr) {
  try {
    _check(qr.startsWith(_qrPrefix) && qr.length < 1800);
    final data = _parse(_u(qr.substring(_qrPrefix.length)));
    final who = _card(data['c']);
    final stage = data['s'] as String;
    final token = data['n'] as String;
    final until = data['e'] as int;
    _check(
      who['id'] != s.id &&
          until > s._now &&
          until <= s._now + 900000 &&
          token.length == 22,
    );
    _verify(who['ed'], [
      'rescue27-pair-1',
      stage,
      token,
      until,
      data['c'],
      data['t'],
    ], data['a']);
    final pending = s._pairs.where((r) => r['token'] == token).firstOrNull;
    switch (stage) {
      case 'exercise':
        _check(
          const bool.fromEnvironment('DEMO') &&
              data['t'] == '' &&
              pending == null,
        );
      case 'invite':
        _check(data['t'] == '' && pending == null);
      case 'reply':
        _check(
          data['t'] == s.id &&
              pending?['stage'] == 'invite' &&
              pending?['until'] == until,
        );
      case 'finish':
        _check(
          data['t'] == s.id &&
              pending?['stage'] == 'reply' &&
              pending?['until'] == until &&
              pending?['other'] == who['id'],
        );
      default:
        throw const FormatException();
    }
    return MeshPair._(
      qr,
      stage,
      who['name'],
      _fingerprint(s.id, who['id']),
      who,
      token,
      until,
    );
  } catch (_) {
    throw const FormatException(
      'Kein gültiger, offener Dorfcode für dieses Handy.',
    );
  }
}

Future<String?> _confirm(MeshService s, MeshPair original) async {
  final pair = _inspect(s, original._qr);
  final other = pair._who['id'] as String;
  final next = switch (pair.stage) {
    'invite' => 'reply',
    'reply' => 'finish',
    _ => 'done',
  };
  if (pair.stage != 'invite') s._trust(pair._who);
  s._pairs.removeWhere((r) => r['token'] == pair._token);
  s._pairs.add({
    'stage': next,
    'token': pair._token,
    'until': pair._until,
    'other': other,
  });
  await s._commit();
  return next == 'done'
      ? null
      : _encodePair(s, next, pair._token, pair._until, other);
}
