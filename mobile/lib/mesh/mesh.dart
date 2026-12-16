/// RESCUE27 — authenticated, offline-first unicast and store-and-forward.
/// Verified endpoints can also use unrelated, consenting couriers.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pinenacl/ed25519.dart' as ed;
import 'package:pinenacl/x25519.dart' as nacl;

part 'keys.dart';
part 'radio.dart';
part 'network.dart';
part 'live.dart';

typedef MeshMap = Map<String, dynamic>;
String _b(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');
Uint8List _u(String text) => base64Url.decode(base64Url.normalize(text));
Uint8List _enc(Object? o) => utf8.encode(jsonEncode(o));
MeshMap _parse(List<int> bytes) => jsonDecode(utf8.decode(bytes)) as MeshMap;
String _random([int length = 16]) => _b(nacl.PineNaClUtils.randombytes(length));
String _hash(String s) => sha256.convert(utf8.encode(s)).toString();
void _check(bool ok) {
  if (!ok) {
    throw const FormatException('Ungültige oder abgelaufene Verbindung.');
  }
}

const _day = 86400000;
const _maxLife = 7 * _day;
const _hopLimit = 4;
const _waiting = 'Wartet auf Verbindung';
const _inFlight = 'Unterwegs';
const _delivered = 'Zugestellt';
const _jobKinds = {'help', 'urgent', 'role'};
const _rootKinds = {
  'message',
  'test',
  'safe',
  'offer',
  'radio',
  'location',
  ..._jobKinds,
};
bool _randomId(String value) {
  if (!RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(value)) return false;
  final bytes = _u(value);
  return bytes.length == 16 && _b(bytes) == value;
}

/// A storage adapter never receives cleartext. The wrapping key belongs in
/// Keychain / Keystore, independently from the atomically replaced state file.
abstract interface class MeshStore {
  Future<Uint8List> key();
  Future<Uint8List?> read();
  Future<void> put(Uint8List encrypted);
  Future<void> erase();
}

class _DeviceStore implements MeshStore {
  _DeviceStore(this.file, this.label);
  final File file;
  final String label;
  static const storage = FlutterSecureStorage();
  static Future<_DeviceStore> forProfile(String uid) async {
    final dir = await getApplicationSupportDirectory();
    final label = 'r27-mesh-1-${_hash(uid)}';
    return _DeviceStore(File('${dir.path}/$label.bin'), label);
  }

  @override
  Future<Uint8List> key() async {
    final saved = await storage.read(key: label);
    if (saved != null) return _u(saved);
    if (await file.exists()) {
      throw const FormatException('Funkdaten gesperrt. Geräteschlüssel fehlt.');
    }
    final fresh = _random(32);
    await storage.write(key: label, value: fresh);
    return _u(fresh);
  }

  @override
  Future<Uint8List?> read() async =>
      await file.exists() ? file.readAsBytes() : null;
  @override
  Future<void> put(Uint8List encrypted) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(encrypted, flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<void> erase() async {
    if (await file.exists()) await file.delete();
    final tmp = File('${file.path}.tmp');
    if (await tmp.exists()) await tmp.delete();
    await storage.delete(key: label);
  }
}

class MeshPeer {
  MeshPeer._(
    this.id,
    this.name,
    this.fingerprint,
    this.lastSeen,
    this.direct,
    this.viaRelay,
  );
  final String id, name, fingerprint;
  final DateTime? lastSeen;
  final bool direct, viaRelay;
}

class MeshEvent {
  MeshEvent._(MeshMap row, int now)
    : id = row['id'],
      author = row['author'],
      recipient = row['recipient'],
      kind = row['kind'],
      version = row['version'],
      revoked = row['revoked'],
      data = Map.unmodifiable(row['data'] as MeshMap),
      created = DateTime.fromMillisecondsSinceEpoch(row['created']),
      expires = DateTime.fromMillisecondsSinceEpoch(row['expires']),
      acknowledgedAt = row['acknowledgedAt'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row['acknowledgedAt']),
      status = row['status'] == _delivered || row['expires'] > now
          ? row['status']
          : row['status'] == _waiting
          ? 'Nicht versendet'
          : 'Zustellung unklar';
  final String id, author, recipient, kind, status;
  final int version;
  final bool revoked;
  final MeshMap data;
  final DateTime created, expires;

  /// Sender-local receipt time of the first verified destination ACK.
  final DateTime? acknowledgedAt;
}

/// Observable service. All mutations through a single instance are synchronous
/// until their first save. Saves are chained, so concurrent radio callbacks
/// cannot overwrite a later generation with an earlier one.
class MeshService extends ChangeNotifier {
  MeshService._(
    this._store,
    this._storageBox,
    this._time,
    this._db,
    this._name,
  );
  static Future<MeshService> open({
    required String profile,
    required String name,
    MeshStore? store,
    DateTime Function()? clock,
  }) async {
    final target = store ?? await _DeviceStore.forProfile(profile);
    final box = nacl.SecretBox(await target.key());
    final encrypted = await target.read();
    final state = encrypted == null
        ? <String, dynamic>{
            'ed': _random(32),
            'x': _random(32),
            'peers': <MeshMap>[],
            'events': <MeshMap>[],
            'queue': <MeshMap>[],
            'seen': <MeshMap>[],
            'pairs': <MeshMap>[],
            'versions': <MeshMap>[],
            'relay': false,
            'boost': false,
            'reserve': 15,
          }
        : _parse(box.decrypt(nacl.EncryptedMessage.fromList(encrypted)));
    final instance = MeshService._(
      target,
      box,
      clock ?? DateTime.now,
      state,
      state['alias'] as String? ??
          (name.trim().isEmpty
              ? 'Freund'
              : name.trim().substring(0, min(name.trim().length, 60))),
    );
    instance._liveClock = clock == null;
    instance._sweep();
    await instance._save();
    return instance;
  }

  Future<List<MeshMap>> Function(List<String>)? bridgeLookup;
  final MeshStore _store;
  final nacl.SecretBox _storageBox;
  final DateTime Function() _time;
  final MeshMap _db;
  String _name;
  int get _now => _time().millisecondsSinceEpoch;
  List<MeshMap> _rows(String key) => (_db[key] as List).cast<MeshMap>();
  List<MeshMap> get _contacts => _rows('peers');
  List<MeshMap> get _events => _rows('events');
  List<MeshMap> get _queue => _rows('queue');
  List<MeshMap> get _versions => _rows('versions');
  List<MeshMap> get _seen => _rows('seen');
  List<MeshMap> get _pairs => _rows('pairs');
  MeshMap? _contact(String who) =>
      _contacts.where((p) => p['id'] == who).firstOrNull;
  late _Identity _keys = _Identity(_db, _name);
  String get id => _keys.id;
  String get publicCard => _keys.card;
  String cardId(String card) => _card(card)['id'];
  final Map<String, nacl.Box> _boxes = {};
  nacl.Box _box(String who) =>
      _boxes.putIfAbsent(who, () => _keys.box(_contact(who)!));
  final Map<String, int> _direct = {};
  final Map<String, int> _indirect = {};
  Future<void> _writes = Future.value();
  bool _closed = false;
  bool _liveClock = false;
  Timer? _deadline;

  // Expiry continues even with radio and Internet switched off. Suspended
  // phones also purge on restart and filter the visible data by wall clock.
  void _reschedule() {
    if (!_liveClock || _closed) return;
    _deadline?.cancel();
    int? first;
    for (final deadline in <int>[
      for (final e in _events.where(_location)) e['expires'],
      for (final p in _queue) p['expires'],
      for (final p in _queue.where((q) => q['from'] != id))
        p['held'] + _day + 1,
      for (final p in _bags)
        min(p['expires'] as int, (p['held'] as int) + _day),
      for (final p in _pairs) p['until'],
    ]) {
      first = first == null ? deadline : min(first, deadline);
    }
    if (first == null) return;
    _deadline = Timer(Duration(milliseconds: max(1, first - _now)), () {
      if (_closed) return;
      if (_sweep()) {
        unawaited(_commit());
      } else {
        _reschedule();
      }
    });
  }

  Future<void> _save() {
    if (_closed) return Future.value();
    _reschedule();
    final bytes = _storageBox.encrypt(_enc(_db)).asTypedList;
    final result = _writes.then((_) => _store.put(bytes));
    _writes = result.catchError((Object e) {
      if (!_closed) {
        _failure = 'Lokaler Speicher nicht verfügbar';
        notifyListeners();
      }
    });
    return result;
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  Future<void> _commit() async {
    await _save();
    if (!_closed) notifyListeners();
  }

  List<MeshPeer> get peers => _contacts
      .map((c) {
        final who = c['id'] as String;
        final seen = c['last'] as int?;
        final direct = (_direct[who] ?? 0) > _now - 75000;
        return MeshPeer._(
          who,
          c['name'],
          _fingerprint(id, who),
          seen == null ? null : DateTime.fromMillisecondsSinceEpoch(seen),
          direct,
          !direct && (_indirect[who] ?? 0) > _now - 120000,
        );
      })
      .toList(growable: false);
  List<MeshEvent> get events => _events
      .where((r) => !_location(r) || r['expires'] > _now)
      .map((r) => MeshEvent._(r, _now))
      .toList(growable: false);
  List<MeshMap> get pendingPackets => _queue
      .where((r) => r['from'] == id && r['expires'] > _now)
      .map(_publicPacket)
      .toList(growable: false);

  /// Radio tests must not be completed by an Internet connection. The flag is
  /// local queue metadata only; even the test receipt stays on local links.
  List<MeshMap> get pendingCloudPackets => _queue
      .where(
        (r) => r['from'] == id && r['expires'] > _now && r['localOnly'] != true,
      )
      .map(_publicPacket)
      .toList(growable: false);
  MeshMap _publicPacket(MeshMap r) => {
    for (final k in [
      'v',
      'id',
      'from',
      'to',
      'expires',
      'priority',
      'box',
      'sig',
    ])
      k: r[k],
  };
  int get relayCount =>
      _bags.where((p) => p['expires'] > _now).length +
      _queue.where((r) => r['from'] != id && r['expires'] > _now).length;
  bool get relay => _db['relay'];
  bool get boost => _db['boost'];
  int get reserve => _db['reserve'];
  int get battery => _radio.battery;
  bool get charging => _radio.charging;
  bool get wifiAware => _radio.wifiAware;
  bool get active => _radio.active;
  bool get bluetooth => _radio.bluetooth;
  String? _failure;
  String get radioStatus {
    if (_failure != null) return _failure!;
    final actual = _radio.links.values
        .where((l) => l.confirmed && !l.closed && _now - l.last < 75000)
        .map(
          (l) => l.key.startsWith('ble:a:')
              ? 'Wi-Fi Aware'
              : l.key.startsWith('ble:')
              ? 'Bluetooth LE'
              : 'WLAN',
        )
        .toSet();
    return actual.isEmpty
        ? _radio.status
        : 'Verbunden über ${actual.join(' · ')}';
  }

  bool get savingPower => _radio.low;
  bool get atReserve => _radio.reserveReached;
  bool get boosted => boost && charging;
  int get searchIntervalSeconds => _radio.gap;
  // Counts refer to distinct current event copies, never packet transmissions.
  int get testsSent => _events
      .where(
        (r) => r['author'] == id && r['kind'] == 'test' && r['revoked'] != true,
      )
      .length;
  int get testsDelivered => _events
      .where(
        (r) =>
            r['author'] == id &&
            r['kind'] == 'test' &&
            r['revoked'] != true &&
            r['status'] == _delivered,
      )
      .length;
  late final _Radio _radio = _Radio(this);
  final _liveFrames = StreamController<MeshLiveFrame>.broadcast();

  /// Ephemeral only. Subscribe while taking calls, cancel instead of pausing.
  Stream<MeshLiveFrame> get liveFrames => _liveFrames.stream;

  /// Listen to this ChangeNotifier for transport availability changes.
  String? liveTransport(String peerId) => _radio.liveLink(peerId)?.transport;
  bool canSendLive(String peerId) => liveTransport(peerId) != null;

  /// Accepts a copy for best-effort delivery, without a delivery guarantee.
  /// Controls are at most 1024 bytes. Audio is at most 210 bytes. Larger
  /// media frames (up to 34 KiB) require WLAN or Wi-Fi Aware.
  bool sendLive(String peerId, Uint8List bytes, {bool signal = false}) =>
      _radio.liveLink(peerId)?.enqueue(bytes, signal) ?? false;
  Future<void> start({bool bluetooth = true}) => _radio.start(bluetooth);
  Future<void> stop() => _radio.stop();
  bool get backgroundActive => _radio.backgroundActive;
  String get backgroundStatus => _radio.backgroundStatus;

  /// Requires an explicit choice in the visible app. The returned state is
  /// the platform's confirmation for this session, never a saved preference.
  Future<bool> setBackground(bool enabled) => _radio.setBackground(enabled);
  Future<void> configure({bool? relay, bool? boost, int? reserve}) async {
    if (relay != null) _db['relay'] = relay;
    if (boost != null) _db['boost'] = boost;
    if (reserve != null) _db['reserve'] = reserve.clamp(0, 95);
    _sweep();
    await _commit();
    await _radio.adjust();
  }

  String invitation() => _invite(this);
  String exerciseCode() {
    if (!const bool.fromEnvironment('DEMO')) {
      throw StateError('Nur in der getrennten Übungsversion verfügbar.');
    }
    return _encodePair(this, 'exercise', _random(), _now + 600000, '');
  }

  Future<void> rename(String alias) async {
    final trimmed = alias.trim();
    _check(trimmed.isNotEmpty && trimmed.length <= 60);
    _db['alias'] = _name = trimmed;
    _keys = _Identity(_db, _name);
    await _commit();
  }

  /// Preserve the version floor and pending withdrawals. Discard local
  /// coordinates and any unsent copies, even if a phone is currently offline.
  Future<void> purgeLocations() async {
    final packets = _events
        .where((r) => _location(r) && r['revoked'] != true)
        .map((r) => r['packet'])
        .toSet();
    _queue.removeWhere((q) => packets.contains(q['id']));
    _events.removeWhere((r) => _location(r) && r['revoked'] != true);
    await _commit();
  }

  MeshPair inspect(String qr) => _inspect(this, qr);
  Future<String?> confirm(MeshPair pair) => _confirm(this, pair);
  Future<void> trustCard(String card) async {
    final c = _card(card);
    _trust(c);
    await _commit();
  }

  void _trust(MeshMap c) {
    _check(c['id'] != id);
    final old = _contact(c['id']);
    if (old == null) {
      _check(_contacts.length < 128);
      _contacts.add(c);
    } else {
      old['name'] = c['name'];
    }
  }

  Future<void> forget(String peerId) async {
    _contacts.removeWhere((r) => r['id'] == peerId);
    _queue.removeWhere(
      (r) =>
          r['from'] == peerId ||
          r['to'] == peerId ||
          (r['via'] as List).contains(peerId),
    );
    _events.removeWhere(
      (r) => r['author'] == peerId || r['recipient'] == peerId,
    );
    _pairs.clear();
    _boxes.remove(peerId);
    _direct.remove(peerId);
    _indirect.remove(peerId);
    _radio.disconnect(peerId);
    await _commit();
  }

  Future<void> erase() async {
    await stop();
    _closed = true;
    if (!_liveFrames.isClosed) unawaited(_liveFrames.close());
    _deadline?.cancel();
    await _writes;
    await _store.erase();
    _boxes.clear();
    _db.clear();
  }

  @override
  void dispose() {
    _closed = true;
    if (!_liveFrames.isClosed) unawaited(_liveFrames.close());
    _deadline?.cancel();
    unawaited(_radio.stop());
    super.dispose();
  }

  /// Queue one separately encrypted, individually acknowledged copy per peer.
  Future<String> send({
    required Iterable<String> recipients,
    required String kind,
    required MeshMap data,
    String? id,
    int version = 1,
    bool revoked = false,
    Duration ttl = const Duration(hours: 24),
  }) async {
    _sweep();
    final targets = recipients.toSet();
    final eid = id ?? _random();
    final since = _now;
    final until = since + ttl.inMilliseconds;
    _check(
      !_closed &&
          targets.isNotEmpty &&
          targets.every((w) => _contact(w) != null) &&
          eid.isNotEmpty &&
          eid.length <= 120 &&
          kind.isNotEmpty &&
          kind.length <= 48 &&
          version >= 1 &&
          version <= 2147483647 &&
          ttl.inMilliseconds > 0 &&
          ttl.inMilliseconds <= _maxLife &&
          _enc(data).length <= 4096,
    );
    final prepared = <MeshMap>[];
    for (final who in targets) {
      final old = _version(this.id, who, eid);
      if (id != null && _rootKinds.contains(kind)) {
        _check(
          old != null ||
              _events.any(
                (e) =>
                    e['id'] == eid &&
                    e['author'] == this.id &&
                    e['recipient'] == who &&
                    e['kind'] == kind &&
                    e['revoked'] != true,
              ),
        );
      }
      _check(
        old == null ||
            (old['version'] < version &&
                (old['revoked'] != true || revoked) &&
                old['kind'] == kind),
      );
      final body = <String, dynamic>{
        'id': eid,
        'author': this.id,
        'recipient': who,
        'kind': kind,
        'data': revoked ? <String, dynamic>{} : _parse(_enc(data)),
        'version': version,
        'revoked': revoked,
        'created': since,
        'expires': until,
      };
      _validateEvent(body, incoming: false);
      final priority = revoked
          ? 0
          : kind == 'help' || kind == 'urgent'
          ? 1
          : 2;
      final packet = _seal(who, {'event': body}, until, priority);
      if (kind == 'test') packet['localOnly'] = true;
      prepared.add({
        'event': {...body, 'status': _waiting, 'packet': packet['id']},
        'packet': packet,
      });
    }
    _check(
      _queue.where((e) => e['from'] == this.id && e['priority'] != 0).length +
                  targets.length <=
              1024 ||
          revoked,
    );
    for (final pair in prepared) {
      final row = pair['event'] as MeshMap;
      _replace(row);
      _queue.add(pair['packet']);
    }
    await _commit();
    _radio.pump();
    return eid;
  }

  Future<void> retry(MeshEvent event) async {
    _check(event.author == id && event.status != _delivered);
    final row = _events.firstWhere(
      (r) =>
          r['id'] == event.id &&
          r['author'] == id &&
          r['recipient'] == event.recipient &&
          r['version'] == event.version,
    );
    if (row['expires'] <= _now) {
      if (event.revoked) {
        // Reissue a tombstone without making the withdrawn request visible.
        await send(
          recipients: [event.recipient],
          kind: event.kind,
          data: {},
          id: event.id,
          version: event.version + 1,
          revoked: true,
        );
      } else {
        await send(
          recipients: [event.recipient],
          kind: event.kind,
          data: event.data,
          id: event.id,
          version: event.version + 1,
        );
      }
    } else {
      _radio.pump(retry: row['packet']);
    }
  }

  MeshMap? _version(String author, String target, String eid) => _versions
      .where(
        (r) =>
            r['id'] == eid && r['author'] == author && r['recipient'] == target,
      )
      .firstOrNull;

  void _validateEvent(MeshMap row, {required bool incoming}) {
    final eid = row['id'] as String;
    final kind = row['kind'] as String;
    if (_rootKinds.contains(kind)) {
      _check(_randomId(eid));
      return;
    }
    _check((kind == 'reply' || kind == 'decision') && row['revoked'] != true);
    final data = row['data'] as MeshMap;
    _check(
      data['owner'] is String &&
          data['task'] is String &&
          data['revision'] is int,
    );
    final owner = data['owner'] as String;
    final task = data['task'] as String;
    final revision = data['revision'] as int;
    final reply = kind == 'reply';
    final recipient = reply ? row['author'] : row['recipient'];
    _check(
      revision > 0 &&
          revision <= 2147483647 &&
          _randomId(task) &&
          owner == (reply ? row['recipient'] : row['author']) &&
          eid == (reply ? 'r-$owner-$task-$revision' : 'd-$task-$revision'),
    );
    if (reply) {
      _check(const {'yes', 'no', 'done', 'release'}.contains(data['answer']));
    } else {
      _check(const {'taken', 'done', 'open'}.contains(data['state']));
    }
    final parent = _version(owner, recipient, task);
    // A reply may be written to a stale contact, but the owner accepts
    // replies solely from recipients of its current request. A decision
    // arriving before its root is retried after the root is exchanged.
    if (parent != null || incoming || !reply) {
      _check(
        parent != null &&
            _jobKinds.contains(parent['kind']) &&
            parent['version'] == revision &&
            parent['revoked'] == false &&
            _events.any(
              (e) =>
                  e['author'] == owner &&
                  e['recipient'] == recipient &&
                  e['id'] == task &&
                  e['version'] == revision &&
                  e['expires'] > _now,
            ),
      );
    }
  }

  void _replace(MeshMap row) {
    bool matches(MeshMap r) =>
        r['id'] == row['id'] &&
        r['author'] == row['author'] &&
        r['recipient'] == row['recipient'];
    for (final old in _events.where(matches)) {
      _queue.removeWhere((p) => p['id'] == old['packet']);
    }
    _events.removeWhere(matches);
    if (_jobKinds.contains(row['kind'])) {
      bool stale(MeshMap linked) {
        final reply = linked['kind'] == 'reply';
        if (!reply && linked['kind'] != 'decision') return false;
        final d = linked['data'] as MeshMap;
        return d['owner'] == row['author'] &&
            d['task'] == row['id'] &&
            (reply ? linked['author'] : linked['recipient']) ==
                row['recipient'] &&
            (row['revoked'] == true || d['revision'] != row['version']);
      }

      final old = _events.where(stale).map((e) => e['packet']).toSet();
      _queue.removeWhere((q) => old.contains(q['id']));
      _events.removeWhere(stale);
    }
    _versions.removeWhere(matches);
    _versions.add({
      for (final k in [
        'id',
        'author',
        'recipient',
        'version',
        'revoked',
        'kind',
      ])
        k: row[k],
      'until': _now + _maxLife + 300000,
    });
    _events.add(row);
  }

  MeshMap _seal(String who, MeshMap body, int until, int priority) {
    final item = <String, dynamic>{
      'v': 1,
      'id': _random(),
      'from': id,
      'to': who,
      'expires': until,
      'priority': priority,
      'box': _b(_box(who).encrypt(_enc({...body, 'sealedAt': _now}))),
      'via': <String>[],
      'held': _now,
    };
    item['sig'] = _keys.sign(_headers(item));
    return item;
  }

  List<Object?> _headers(MeshMap p) => [
    'rescue27-packet-1',
    p['v'],
    p['id'],
    p['from'],
    p['to'],
    p['expires'],
    p['priority'],
    p['box'],
  ];

  Future<void> markSent(String packetId) async {
    final row = _events
        .where(
          (r) =>
              r['packet'] == packetId &&
              r['author'] == id &&
              r['status'] == _waiting,
        )
        .firstOrNull;
    if (row == null) return;
    row['status'] = _inFlight;
    await _commit();
  }

  /// Internet transport may only inject addressed, signed unicast packets.
  Future<bool> receivePacket(MeshMap packet) => _receive(packet, via: const []);
  Future<bool> _receive(MeshMap input, {required List<String> via}) async {
    if (_closed) return false;
    _sweep();
    bool changed = false;
    try {
      final p = _publicPacket(input);
      final who = p['from'] as String;
      final pid = p['id'] as String;
      final peer = _contact(who);
      final expiry = p['expires'] as int;
      _check(
        p['v'] == 1 &&
            _randomId(pid) &&
            expiry > _now &&
            expiry <= _now + _maxLife + 300000 &&
            (p['to'] as String).length == id.length &&
            who != id &&
            peer != null &&
            (p['box'] as String).length <= 8192 &&
            (p['sig'] as String).length <= 96 &&
            p['priority'] is int &&
            p['priority'] >= 0 &&
            p['priority'] <= 2 &&
            via.length <= _hopLimit &&
            via.toSet().length == via.length &&
            !via.contains(id) &&
            (via.isEmpty || via.first == who),
      );
      _verify(peer!['ed'], _headers(p), p['sig']);
      if (p['to'] != id) {
        _check(
          relay &&
              via.isNotEmpty &&
              via.length < _hopLimit &&
              _contact(p['to']) != null,
        );
        if (_queue.any((q) => q['id'] == pid)) return true;
        if (_queue.where((q) => q['from'] != id).length >= 128) {
          final lower = _queue
              .where((q) => q['from'] != id && q['priority'] > p['priority'])
              .firstOrNull;
          if (lower == null) return false;
          _queue.remove(lower);
        }
        _queue.add({...p, 'via': via, 'held': _now});
        changed = true;
      } else {
        final seen = _seen
            .where((s) => s['id'] == pid && s['from'] == who)
            .firstOrNull;
        if (seen != null) return true;
        final msg = _parse(
          _box(who).decrypt(nacl.EncryptedMessage.fromList(_u(p['box']))),
        );
        if (msg.containsKey('ack')) {
          final ack = msg['ack'] as String;
          final row = _events
              .where(
                (r) =>
                    r['author'] == id &&
                    r['recipient'] == who &&
                    r['packet'] == ack &&
                    r['expires'] > _now,
              )
              .firstOrNull;
          if (row == null || (via.isEmpty && row['kind'] == 'test')) {
            return false;
          }
          row['status'] = _delivered;
          row['acknowledgedAt'] ??= _now;
          _queue.removeWhere((e) => e['id'] == ack);
        } else {
          final row = msg['event'] as MeshMap;
          _check(
            (via.isNotEmpty || row['kind'] != 'test') &&
                row['author'] == who &&
                row['recipient'] == id &&
                row['expires'] == expiry &&
                row['created'] is int &&
                row['created'] <= _now + 300000 &&
                row['created'] < expiry &&
                expiry - row['created'] <= _maxLife &&
                row['version'] is int &&
                row['version'] > 0 &&
                row['version'] <= 2147483647 &&
                row['revoked'] is bool &&
                row['id'] is String &&
                row['id'].length <= 120 &&
                row['kind'] is String &&
                row['kind'].length <= 48 &&
                row['data'] is MeshMap &&
                _enc(row['data']).length <= 4096,
          );
          _validateEvent(row, incoming: true);
          final old = _version(who, id, row['id']);
          if (old != null &&
              (old['version'] >= row['version'] ||
                  old['revoked'] == true ||
                  old['kind'] != row['kind'])) {
            return false;
          }
          if (row['revoked'] == true) row['data'] = <String, dynamic>{};
          _replace({
            for (final k in [
              'id',
              'author',
              'recipient',
              'kind',
              'version',
              'created',
              'expires',
              'revoked',
              'data',
            ])
              k: row[k],
            'status': _delivered,
            'packet': pid,
          });
          final ack = _seal(who, {'ack': pid}, expiry, 0);
          if (row['kind'] == 'test') ack['localOnly'] = true;
          _queue.add(ack);
        }
        if (via.length > 1) {
          // A courier arriving hours later is not evidence that the sender
          // is reachable now. Use its original authenticated send time.
          final then = min(_now, msg['sealedAt'] as int? ?? 0);
          if (then > _now - 120000) _indirect[who] = then;
          peer['last'] = max(then, peer['last'] as int? ?? 0);
        }
        _seen.add({'id': pid, 'from': who, 'until': expiry});
        changed = true;
      }
    } catch (_) {
      return false;
    }
    if (changed) {
      await _commit();
      _radio.pump();
    }
    return true;
  }

  bool _location(MeshMap r) =>
      ['location', 'position', 'place', 'meeting', 'geo'].contains(r['kind']);
  bool _sweep() {
    int removed = 0;
    void trim(List<MeshMap> rows, bool Function(MeshMap) match) {
      final before = rows.length;
      rows.removeWhere(match);
      removed += before - rows.length;
    }

    trim(
      _queue,
      (p) =>
          p['expires'] <= _now ||
          (p['from'] != id && (!relay || p['held'] < _now - _day)),
    );
    trim(_events, (r) => _location(r) && r['expires'] <= _now);
    trim(_seen, (r) => r['until'] <= _now);
    trim(_versions, (r) => r['until'] <= _now);
    trim(_pairs, (r) => r['until'] <= _now);
    trim(
      _bags,
      (p) =>
          !relay ||
          !networkEnabled ||
          p['expires'] <= _now ||
          p['held'] <= _now - _day,
    );
    trim(_history, (p) => p['until'] <= _now);
    return removed > 0;
  }
}
