part of 'mesh.dart';

// Open couriers are never added to the address book. They see a random content
// reference, a short-lived routing hint, expiry and encrypted bytes. Neither
// the endpoint IDs, the signature nor the original packet ID leave the wrapper.
const _openHops = 12;
const _netDomain = bool.fromEnvironment('DEMO')
    ? 'r27-training-2'
    : 'r27-net-2';
const _netCap = 128;
String _parcelKey(String body) =>
    _b(sha256.convert(utf8.encode(body)).bytes.sublist(0, 16));
MeshMap _wire(MeshMap p) => {
  for (final k in ['id', 'tag', 'sealed', 'expires', 'bucket', 'hops']) k: p[k],
};

extension AutonomousNetwork on MeshService {
  bool get networkEnabled => _db['network'] == true;
  bool get networkLinked => _radio.links.values.any(
    (l) => !l.closed && l.confirmed && _now - l.last < 75000,
  );
  List<MeshMap> get _bags =>
      (_db.putIfAbsent('bags', () => <MeshMap>[]) as List).cast<MeshMap>();
  List<MeshMap> get _history =>
      (_db.putIfAbsent('routeSeen', () => <MeshMap>[]) as List).cast<MeshMap>();
  Future<void> setNetwork(bool enabled) async {
    if (networkEnabled == enabled) return;
    _db['network'] = enabled;
    for (final l in _radio.links.values.toList()) {
      l.close();
    }
    _sweep();
    await _commit();
  }

  String _hint(
    String endpoint,
    String reference, {
    required bool outbound,
    bool day = false,
  }) {
    final mac = Hmac(sha256, _box(endpoint).sharedKey).convert(
      _enc([
        _netDomain,
        day ? 'mailbox' : 'parcel',
        if (outbound) ...[id, endpoint] else ...[endpoint, id],
        reference,
      ]),
    );
    return day ? mac.toString().substring(0, 32) : _b(mac.bytes.sublist(0, 16));
  }

  String? _author(MeshMap offer) {
    for (final c in _contacts) {
      if (_hint(c['id'], offer['id'], outbound: false) == offer['tag']) {
        return c['id'];
      }
    }
    return null;
  }

  MeshMap _wrapPacket(MeshMap q) {
    final recipient = q['to'] as String;
    final opaque = _b(_box(recipient).encrypt(_enc(_publicPacket(q))));
    final ref = _parcelKey(opaque);
    return {
      'id': ref,
      'tag': _hint(recipient, ref, outbound: true),
      'sealed': opaque,
      'expires': q['expires'],
      'hops': 0,
      'bucket': q['localOnly'] == true
          ? '-'
          : _hint(recipient, '${q['held'] ~/ _day}', outbound: true, day: true),
      'original': q['id'],
      'priority': q['priority'],
      'held': q['held'],
      'copies': 0,
    };
  }

  Iterable<MeshMap> get _outgoing sync* {
    if (!networkEnabled) return;
    for (final p in _queue) {
      if (p['from'] != id ||
          p['expires'] <= _now ||
          _direct.containsKey(p['to']) ||
          _contact(p['to']) == null) {
        continue;
      }
      yield p.putIfAbsent('outer', () => _wrapPacket(p)) as MeshMap;
    }
    if (relay) {
      yield* _bags.where((p) => p['expires'] > _now && p['held'] > _now - _day);
    }
  }

  bool _handled(String ref) =>
      _history.any((p) => p['id'] == ref) ||
      _bags.any((p) => p['id'] == ref) ||
      _queue.any((p) => p['outer']?['id'] == ref);
  bool _validOffer(MeshMap p) =>
      p['id'] is String &&
      p['tag'] is String &&
      _randomId(p['id']) &&
      _randomId(p['tag']) &&
      p['expires'] is int &&
      p['expires'] > _now &&
      p['expires'] <= _now + _maxLife + 300000 &&
      p['hops'] is int &&
      p['hops'] >= 1 &&
      p['hops'] <= _openHops;
  bool get _hasSpace =>
      networkEnabled &&
      relay &&
      _bags.length < _netCap &&
      _history.length < 2048 &&
      _history
              .where((r) => r['held'] > _now - 60000 && r['transit'] == true)
              .length <
          24;

  Future<bool> _acceptParcel(MeshMap raw, {bool overInternet = false}) async {
    if (_closed || !networkEnabled) return false;
    try {
      final p = _wire(raw);
      final blob = p['sealed'] as String;
      _check(
        _validOffer(p) &&
            blob.length <= 12288 &&
            _parcelKey(blob) == p['id'] &&
            (p['bucket'] == '-' && !overInternet ||
                RegExp(r'^[a-f0-9]{32}$').hasMatch(p['bucket'])),
      );
      if (_handled(p['id'])) return false;
      final who = _author(p);
      if (who != null) {
        final inner = _parse(
          _box(who).decrypt(nacl.EncryptedMessage.fromList(_u(blob))),
        );
        _check(
          inner['from'] == who &&
              inner['to'] == id &&
              inner['expires'] == p['expires'],
        );
        final ok = await _receive(
          inner,
          via: overInternet ? const [] : [who, 'courier'],
        );
        if (!ok) return false;
      } else {
        if (overInternet || !_hasSpace || p['hops'] >= _openHops) return false;
        _bags.add({...p, 'copies': 0, 'held': _now, 'priority': 2});
      }
      _history.add({
        'id': p['id'],
        'until': p['expires'],
        'held': _now,
        'transit': who == null,
      });
      if (_history.length > 2048) _history.removeAt(0);
      await _commit();
      _radio.pump();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Gateways only submit opaque capsules they agreed to carry. Radio-only
  /// exercise packets never have a bridge bucket.
  List<MeshMap> get bridgeParcels => !networkEnabled || !relay || atReserve
      ? []
      : _bags
            .where(
              (r) =>
                  r['bucket'] != '-' &&
                  r['expires'] > _now &&
                  r['held'] > _now - _day,
            )
            .map(_wire)
            .toList();
  List<String> get bridgeBuckets => !networkEnabled || atReserve
      ? []
      : [
          for (int age = 0; age <= 7; age++)
            for (final c in _contacts)
              _hint(
                c['id'],
                '${_now ~/ _day - age}',
                outbound: false,
                day: true,
              ),
        ];
  Future<bool> fromBridge(MeshMap p) => _acceptParcel(p, overInternet: true);
}

/// Bounded offer / request / custody protocol. A request never proves the
/// final destination. Only the authenticated end-to-end receipt can do that.
class _Courier {
  _Courier(this.link);
  final _Link link;
  MeshService get mesh => link.mesh;
  final ephemeral = nacl.PrivateKey(_u(_random(32)));
  String? other;
  late final String public = _b(ephemeral.publicKey);
  final offered = <String, MeshMap>{};
  final wanted = <String, int>{};
  final sent = <String, int>{};
  int _lastWindow = 0, _checked = 0;
  bool get enabled => other != null && mesh.networkEnabled;
  MeshMap hello() => {
    'h': link.challenge,
    if (mesh.networkEnabled) ...{'network': _netDomain, 'ephemeral': public},
  };
  void inspect(MeshMap raw) {
    if (raw['network'] != _netDomain || !mesh.networkEnabled) return;
    final key = raw['ephemeral'] as String;
    _check(
      key.length == 43 &&
          key != public &&
          _u(key).length == 32 &&
          _u(key).any((b) => b != 0),
    );
    other = key;
  }

  nacl.SecretBox start(List<String> nonces) {
    final box = nacl.Box(
      myPrivateKey: ephemeral,
      theirPublicKey: nacl.PublicKey(_u(other!)),
    );
    return nacl.SecretBox(
      Uint8List.fromList(
        Hmac(
          sha256,
          box.sharedKey,
        ).convert(_enc([_netDomain, 'transit', ...nonces])).bytes,
      ),
    );
  }

  int budget(MeshMap p) => p['hops'] < 2 ? 2 : 1;
  bool allow(MeshMap p) {
    final ref = p['id'];
    final reserved = link.radio.links.values
        .where((l) => l._courier.offered.containsKey(ref))
        .length;
    return p['copies'] + reserved < budget(p);
  }

  void pump() {
    if (!enabled || !link.confirmed || link.closed || link.radio.reserveReached) {
      return;
    }
    final now = mesh._now;
    sent.removeWhere((k, t) => now - t > 120000);
    offered.removeWhere((k, p) => !sent.containsKey(k) || p['expires'] <= now);
    wanted.removeWhere((k, t) => now - t > 30000);
    final slots = min(6, link.radio.batch) - offered.length;
    if (slots <= 0) return;
    final ready =
        mesh._outgoing
            .where((p) => p['hops'] < _openHops && !sent.containsKey(p['id']))
            .toList()
          ..sort((a, b) {
            final pr = (a['priority'] as int).compareTo(b['priority']);
            return pr == 0 ? (a['held'] as int).compareTo(b['held']) : pr;
          });
    final list = <MeshMap>[];
    for (final p in ready) {
      if (list.length >= slots) break;
      final transfer =
          link.acceptsRelay && allow(p) && p['hops'] < _openHops - 1;
      final ref = p['id'] as String;
      offered[ref] = p;
      sent[ref] = now;
      list.add({
        'id': ref,
        'tag': p['tag'],
        'expires': p['expires'],
        'hops': p['hops'] + 1,
        'carry': transfer,
      });
    }
    if (list.isNotEmpty) link.write({'offers': list});
  }

  int lastQuery = 0, lastReply = 0, offset = 0;
  List<String> requested = [];
  final forwarded = <String>{};
  void checkMail() {
    if (mesh._now - lastQuery < 30000 || link.radio.reserveReached) return;
    final all = mesh.bridgeBuckets;
    if (all.isEmpty) return;
    if (offset >= all.length) offset = 0;
    requested = all.skip(offset).take(25).toList();
    offset += requested.length;
    link.write({'mailbox': requested});
    lastQuery = mesh._now;
  }

  Future<void> serve(List<String> codes) async {
    final lookup = mesh.bridgeLookup;
    if (lookup == null ||
        !mesh.relay ||
        mesh.atReserve ||
        mesh._now - lastReply < 25000) {
      return;
    }
    lastReply = mesh._now;
    try {
      final matches = await lookup(codes);
      var n = 0;
      for (final p in matches) {
        if (link.closed ||
            !mesh.relay ||
            mesh.bridgeLookup == null ||
            n >= 6 ||
            mesh.atReserve) {
          return;
        }
        if (!codes.contains(p['bucket']) ||
            p['hops'] >= _openHops ||
            !forwarded.add(p['id'])) {
          continue;
        }
        link.write({
          'incoming': {..._wire(p), 'hops': p['hops'] + 1},
        });
        n++;
      }
      if (forwarded.length > 512) forwarded.clear();
    } catch (_) {
      /* Another route or a later contact may still succeed. */
    }
  }

  Future<void> process(MeshMap value) async {
    _check(enabled);
    final now = mesh._now;
    if (value.containsKey('mailbox')) {
      final codes = (value['mailbox'] as List).cast<String>();
      _check(
        codes.isNotEmpty &&
            codes.length <= 25 &&
            codes.every((s) => RegExp(r'^[a-f0-9]{32}$').hasMatch(s)),
      );
      unawaited(serve(codes));
    } else if (value.containsKey('incoming')) {
      final parcel = value['incoming'] as MeshMap;
      _check(requested.contains(parcel['bucket']));
      await mesh.fromBridge(parcel);
    } else if (value.containsKey('offers')) {
      final offers = value['offers'] as List;
      _check(offers.length <= 6);
      if (now - _lastWindow >= 60000) {
        _lastWindow = now;
        _checked = 0;
      }
      final requests = <String>[], skip = <String>[];
      for (final o in offers.cast<MeshMap>()) {
        _check(mesh._validOffer(o));
        final ref = o['id'] as String;
        if (++_checked <= 96 &&
            wanted.length < 8 &&
            !wanted.containsKey(ref) &&
            !mesh._handled(ref) &&
            (mesh._author(o) != null || o['carry'] == true && mesh._hasSpace)) {
          requests.add(ref);
          wanted[ref] = now;
        } else {
          skip.add(ref);
        }
      }
      link.write({'request': requests, 'skip': skip});
    } else if (value.containsKey('request')) {
      final requests = (value['request'] as List).cast<String>();
      final skipped = (value['skip'] as List).cast<String>();
      _check(requests.length + skipped.length <= 6);
      for (final ref in skipped) {
        offered.remove(ref);
      }
      for (final ref in requests) {
        final p = offered[ref];
        if (p == null ||
            p['expires'] <= now ||
            !mesh._outgoing.any((r) => r['id'] == ref)) {
          continue;
        }
        link.write({
          'parcel': {..._wire(p), 'hops': p['hops'] + 1},
        });
      }
      if (requests.isEmpty && _checked < 96) pump();
    } else if (value.containsKey('parcel')) {
      final p = value['parcel'] as MeshMap;
      final ref = p['id'] as String;
      _check(wanted.remove(ref) != null);
      final ok = await mesh._acceptParcel(p);
      link.write({'custody': ref, 'stored': ok});
    } else if (value.containsKey('custody')) {
      final ref = value['custody'] as String;
      final p = offered.remove(ref);
      if (p != null && value['stored'] == true) {
        p['copies'] = min(2, (p['copies'] as int) + 1);
        if (p['original'] != null) await mesh.markSent(p['original']);
        await mesh._save();
      }
      pump();
    }
  }
}
