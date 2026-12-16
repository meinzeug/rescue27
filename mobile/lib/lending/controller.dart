import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'core.dart';
import 'demo.dart';

abstract class LoanStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class DeviceLoanStore implements LoanStore {
  const DeviceLoanStore();
  static const storage = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      storage.write(key: key, value: value);
}

bool connectionFailure(Object e) =>
    e is TimeoutException ||
    e is SocketException ||
    e is FirebaseFunctionsException &&
        [
          'unavailable',
          'deadline-exceeded',
          'internal',
          'unknown',
          'cancelled',
        ].contains(e.code);
String describeFailure(Object e) {
  if (e is LoanError) return e.message;
  if (connectionFailure(e)) return 'Keine Verbindung. Bitte erneut versuchen.';
  if (e is FirebaseFunctionsException) {
    if (e.code == 'unauthenticated') return 'Bitte melde dich erneut an.';
    if (e.code == 'not-found' || e.code == 'permission-denied') {
      return 'Dieser Eintrag ist für dich nicht verfügbar.';
    }
    return e.message ?? 'Bitte prüfe deine Eingaben.';
  }
  return 'Das hat nicht geklappt. Bitte erneut versuchen.';
}

class LendingController extends ChangeNotifier {
  LendingController({
    required this.userId,
    required this.name,
    required this.gateway,
    this.demo = false,
    this.store = const DeviceLoanStore(),
    this.clock = _now,
    this.practice,
  });
  final String userId, name;
  final bool demo;
  final LoanStore store;
  final LoanGateway gateway;
  final int Function() clock;
  PracticeNetwork? practice;
  static int _now() => DateTime.now().millisecondsSinceEpoch;
  static const proofLifetime = Duration(hours: 24);
  static const _loanActions = {
    'request',
    'assign',
    'approve',
    'return',
    'withdraw',
    'decline',
    'report',
    'resolve',
  };
  static Future<void> erase(String uid) =>
      DeviceLoanStore.storage.delete(key: 'lending.v1.$uid');
  String get key => demo ? 'lending.demo.v1' : 'lending.v1.$userId';
  String get uid => practice?.current ?? userId;
  String get displayName => profile['name'] ?? name;
  Json _saved = {}, profile = {};
  final Map<String, Json> _catalog = {};
  final Map<String, Uint8List> _photos = {};
  List<String> _resultIds = [], _myIds = [], _loanIds = [];
  final Set<String> _watched = {};
  final List<Json> _requests = [], _outbox = [], issues = [];
  int syncedAt = 0, _profileAt = 0;
  bool offline = false,
      ready = false,
      busy = false,
      _closed = false,
      partial = false;
  String query = '';
  String? next, moreMine, problem;
  Future<void> _writing = Future.value();

  bool valid(int? timestamp) =>
      timestamp != null &&
      timestamp > 0 &&
      clock() >= timestamp &&
      clock() - timestamp < proofLifetime.inMilliseconds;
  bool get profileValid => valid(_profileAt);
  List<Json> get friends => profileValid ? rows(profile['friends']) : [];
  List<Json> get blocked => profileValid ? rows(profile['blocked']) : [];
  int get depth => profile['depth'] ?? 1;
  int get share => profile['share'] ?? 1;
  bool get relay => profile['relay'] == true;
  int get waiting => _outbox.length;
  bool pending(String id) => _outbox.any((op) => op['id'] == id);
  bool _mine(Json item) => item['ownerId'] == uid;
  bool _fresh(Json item) => _mine(item) || valid(item['_verifiedAt']);
  Json? device(String id) {
    final original = _catalog[id];
    if (original == null || !_fresh(original)) return null;
    final item = {...original};
    for (final op in _outbox.where((p) => p['id'] == id)) {
      switch (op['action']) {
        case 'request':
          item['requested'] = true;
        case 'withdraw':
          item['requested'] = false;
        case 'approve':
        case 'assign':
          item.addAll({
            'loaned': true,
            'borrowerId': op['uid'],
            'borrowerName': op['_peerName'],
            'manual': op['action'] == 'assign',
          });
        case 'return':
          item.addAll({
            'loaned': false,
            'borrowerId': null,
            'borrowerName': null,
          });
        case 'report':
          item['reported'] = true;
      }
    }
    return item;
  }

  List<Json> _list(Iterable<String> ids) =>
      ids.toSet().map(device).nonNulls.toList();
  List<Json> get results =>
      _list(_resultIds).where((v) => v['restricted'] != true).toList();
  List<Json> get own => _list(_myIds);
  List<Json> get loans =>
      _list([..._loanIds, ..._outbox.map((e) => e['id'] as String)])
          .where(
            (v) => v['loaned'] == true && (_mine(v) || v['borrowerId'] == uid),
          )
          .toList();
  List<Json> get requests {
    final list = _requests
        .where((r) => valid(r['_verifiedAt']) && !pending(r['deviceId']))
        .toList();
    for (final op in _outbox.where((p) => p['action'] == 'request')) {
      final item = device(op['id']);
      if (item != null) {
        list.add({
          'deviceId': item['id'],
          'deviceName': item['name'],
          'uid': uid,
          'ownerId': item['ownerId'],
          'ownerName': item['ownerName'],
          'message': op['message'],
          'version': item['version'],
        });
      }
    }
    return list;
  }

  Uint8List? photo(String id) =>
      device(id)?['hasPhoto'] == true ? _photos[id] : null;
  void _emit() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  Future<void> start() async {
    try {
      final saved = await store.read(key);
      if (_closed) return;
      if (saved != null) _saved = mapOf(jsonDecode(saved));
      if (demo) {
        practice ??= PracticeNetwork(saved: _saved['practice'], now: clock);
      }
      _restore();
      ready = true;
      _emit();
      await refresh();
    } catch (e) {
      problem = 'Lokaler Speicher nicht verfügbar. Bitte erneut versuchen.';
      _emit();
    }
  }

  void _restore() {
    final saved = mapOf(_saved[uid]);
    profile = mapOf(saved['profile']);
    _profileAt = saved['profileAt'] ?? 0;
    syncedAt = saved['syncedAt'] ?? 0;
    _catalog.clear();
    _photos.clear();
    _watched.clear();
    for (final v in rows(saved['devices'])) {
      if (_fresh(v)) _catalog[v['id']] = v;
    }
    _myIds = List<String>.from(saved['my'] ?? []);
    _loanIds = List<String>.from(saved['loans'] ?? []);
    _resultIds = List<String>.from(saved['results'] ?? []);
    _requests
      ..clear()
      ..addAll(rows(saved['requests']));
    _outbox
      ..clear()
      ..addAll(rows(saved['outbox']));
    issues
      ..clear()
      ..addAll(rows(saved['issues']));
    next = null;
    moreMine = null;
    query = '';
    partial = false;
  }

  Future<void> _persist() {
    if (_closed) return Future.value();
    if (demo && practice != null) _saved['practice'] = practice!.data;
    _saved[uid] = {
      'profile': profile,
      'profileAt': _profileAt,
      'syncedAt': syncedAt,
      'devices': _catalog.values.toList(),
      'my': _myIds,
      'loans': _loanIds,
      'results': _resultIds,
      'requests': _requests,
      'outbox': _outbox,
      'issues': issues,
    };
    final snapshot = jsonEncode(_saved);
    final previous = _writing;
    final write = previous.then(
      (_) => _closed ? null : store.write(key, snapshot),
    );
    _writing = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }

  Future<void> changePerson(String id) async {
    if (busy || practice == null) return;
    await _persist();
    practice!.switchTo(id);
    _restore();
    offline = false;
    await refresh();
  }

  Future<Json> _remote(Json input) async {
    if (_closed) fail('Die Sitzung wurde beendet.');
    final clean = Json.fromEntries(
      input.entries.where((e) => !e.key.startsWith('_')),
    );
    try {
      final result = await (practice?.callAs(uid, clean) ?? gateway(clean))
          .timeout(const Duration(seconds: 12));
      if (_closed) fail('Die Sitzung wurde beendet.');
      return result;
    } catch (e) {
      if (connectionFailure(e)) {
        offline = true;
        _emit();
      }
      rethrow;
    }
  }

  void _forget(String id) {
    _catalog.remove(id);
    _photos.remove(id);
    _resultIds.remove(id);
    _loanIds.remove(id);
    _myIds.remove(id);
    _requests.removeWhere((q) => q['deviceId'] == id);
  }

  void _purgeFriends() {
    for (final item in _catalog.values.where((v) => !_mine(v)).toList()) {
      _forget(item['id']);
    }
    _requests.clear();
    _emit();
  }

  void _remember(Json item) {
    final id = item['id'] as String;
    final old = _catalog[id];
    if (old != null &&
        old['version'] == item['version'] &&
        item['restricted'] != true) {
      if (old['code'] != null) item.putIfAbsent('code', () => old['code']);
    } else {
      _photos.remove(id);
    }
    item['_verifiedAt'] = clock();
    _catalog[id] = item;
  }

  Future<void> _flush() async {
    while (_outbox.isNotEmpty) {
      final op = _outbox.first;
      try {
        await _remote(op);
      } catch (e) {
        if (_closed ||
            connectionFailure(e) ||
            e is FirebaseFunctionsException && e.code == 'unauthenticated') {
          rethrow;
        }
        if (e is! LoanError && e is! FirebaseFunctionsException) rethrow;
        issues.add({
          'id': op['id'],
          'action': op['action'],
          'name': op['_name'],
          'peer': op['_peerName'],
          'why': describeFailure(e),
        });
      }
      _outbox.removeAt(0);
      await _persist();
    }
  }

  Future<void> refresh({
    String? search,
    bool append = false,
    bool appendOwn = false,
  }) async {
    if (!ready || busy || _closed) return;
    busy = true;
    problem = null;
    if (search != null) {
      query = search;
      next = null;
    }
    _emit();
    try {
      await _flush();
      final previous = profile;
      profile = await _remote({'action': 'profile'});
      _profileAt = clock();
      if (previous['depth'] != profile['depth'] ||
          jsonEncode(previous['friends']) != jsonEncode(profile['friends']) ||
          jsonEncode(previous['blocked']) != jsonEncode(profile['blocked'])) {
        _purgeFriends();
      }
      final results = await Future.wait([
        _remote({
          'action': 'search',
          'query': query,
          if (append && next != null) 'cursor': next,
        }),
        _remote({
          'action': 'search',
          'mine': true,
          if (appendOwn && moreMine != null) 'cursor': moreMine,
        }),
        _remote({'action': 'loans'}),
      ]);
      final searchItems = rows(results[0]['items']);
      final myItems = rows(results[1]['items']);
      final active = rows(results[2]['items']);
      // A new successful page invalidates cached access unless still verified.
      final returned = {
        for (final d in [...searchItems, ...myItems, ...active]) d['id'],
      };
      final check = <String>{..._watched};
      for (final e in _catalog.values.toList()) {
        final String id = e['id'];
        if (returned.contains(id) || _watched.contains(id) || pending(id)) {
          continue;
        }
        if (_mine(e) && (appendOwn || results[1]['cursor'] != null)) continue;
        if (append && _resultIds.contains(id)) continue;
        if (e['code'] != null &&
            !_mine(e) &&
            valid(e['_verifiedAt']) &&
            check.length < 8) {
          check.add(id);
        } else {
          _forget(id);
        }
      }
      for (final v in [...searchItems, ...myItems, ...active]) {
        _remember(v);
      }
      _resultIds = [
        if (append) ..._resultIds,
        for (final v in searchItems) v['id'],
      ];
      _myIds = [if (appendOwn) ..._myIds, for (final v in myItems) v['id']];
      _loanIds = [for (final v in active) v['id']];
      next = results[0]['cursor'];
      moreMine = results[1]['cursor'];
      partial = results.any((v) => v['incomplete'] == true);
      _requests
        ..clear()
        ..addAll(
          rows(
            results[2]['requests'],
          ).map((v) => {...v, '_verifiedAt': clock()}),
        );
      for (final id in check) {
        if (active.any((v) => v['id'] == id && v['restricted'] == true)) {
          continue;
        }
        await _validate(id);
      }
      offline = false;
      syncedAt = clock();
      await _persist();
    } catch (e) {
      if (connectionFailure(e)) {
        offline = true;
        _resultIds = _catalog.values
            .where((v) => _fresh(v) && matches(v, query))
            .map((v) => v['id'] as String)
            .toList();
        partial = true;
      } else {
        _purgeFriends();
        problem = describeFailure(e);
        try {
          await _persist();
        } catch (_) {
          problem = 'Speichern nicht möglich. Bitte erneut versuchen.';
        }
      }
    } finally {
      busy = false;
      _emit();
    }
  }

  Future<void> _validate(String id) async {
    try {
      _remember(await _remote({'action': 'detail', 'id': id}));
    } catch (e) {
      if (connectionFailure(e)) rethrow;
      _forget(id);
    }
  }

  Future<void> watch(String id) async {
    _watched.add(id);
    if (device(id)?['restricted'] == true || offline) return;
    try {
      await _validate(id);
      final item = device(id);
      if (item?['hasPhoto'] == true && !_photos.containsKey(id)) {
        final response = await _remote({'action': 'photo', 'id': id});
        if (device(id)?['version'] == item?['version'] &&
            response['photo'] != null) {
          _photos[id] = base64Decode(response['photo']);
        }
      }
      await _persist();
    } catch (e) {
      if (!connectionFailure(e)) {
        _forget(id);
        await _persist();
      }
    } finally {
      _emit();
    }
  }

  void unwatch(String id) => _watched.remove(id);

  Future<String> scan(String fullCode) async {
    final code = parseDevice(fullCode);
    if (code == null) fail('Kein RESCUE27-Gerätecode.');
    if (offline) {
      final known = _catalog.values
          .where(
            (v) => v['code'] == code && _fresh(v) && v['restricted'] != true,
          )
          .firstOrNull;
      if (known == null) {
        fail('Offline nur mit einem bekannten, gültigen Etikett möglich.');
      }
      return known['id'];
    }
    try {
      final item = await _remote({'action': 'scan', 'code': code});
      _remember(item);
      await _persist();
      _emit();
      return item['id'];
    } catch (e) {
      final known = _catalog.values.where((v) => v['code'] == code).firstOrNull;
      if (!connectionFailure(e)) {
        if (known != null) {
          _forget(known['id']);
          await _persist();
          _emit();
        }
        rethrow;
      }
      if (known == null || !_fresh(known) || known['restricted'] == true) {
        fail('Offline nur mit einem bekannten, gültigen Etikett möglich.');
      }
      return known['id'];
    }
  }

  Future<Json> online(Json input) async {
    if (busy) fail('Abgleich läuft. Bitte gleich erneut versuchen.');
    busy = true;
    _emit();
    final action = input['action'];
    try {
      final result = await _remote({
        ...input,
        if (action != 'preview') 'opId': input['opId'] ?? operationId(),
      });
      if (action == 'save' || action == 'replaceCode') _remember(result);
      if (action == 'remove') _forget(input['id']);
      if ([
        'profile',
        'block',
        'unblock',
        'removeFriend',
        'accept',
      ].contains(action)) {
        _purgeFriends();
      }
      if (action == 'profile') profile = result;
      await _persist();
      return result;
    } finally {
      busy = false;
      _emit();
      if (action != 'preview' && action != 'invite') await refresh();
    }
  }

  Future<void> act(
    String action,
    Json target, {
    String? peer,
    String? peerName,
    String? message,
  }) async {
    final id = target['deviceId'] ?? target['id'];
    if (!_loanActions.contains(action) ||
        id is! String ||
        pending(id) ||
        busy) {
      fail('Dieser Vorgang wird bereits abgeglichen.');
    }
    final item = device(id);
    final request = _requests
        .where(
          (q) =>
              q['deviceId'] == id &&
              (peer == null || q['uid'] == peer) &&
              valid(q['_verifiedAt']),
        )
        .firstOrNull;
    if ((action == 'approve' || action == 'decline') && request == null) {
      fail('Anfrage nicht mehr gültig.');
    }
    if (action == 'assign' && !friends.any((f) => f['id'] == peer)) {
      fail('Bitte die Freundschaft online bestätigen.');
    }
    if (item == null && request == null) {
      fail('Bitte Berechtigung online aktualisieren.');
    }
    if (action == 'request' &&
        (item == null ||
            item['loaned'] == true ||
            item['requested'] == true ||
            item['restricted'] == true ||
            _mine(item))) {
      fail('Anfrage nicht möglich.');
    }
    final op = <String, dynamic>{
      'opId': operationId(),
      'action': action,
      'id': id,
      'version': request?['version'] ?? item?['version'],
      'uid': ?peer,
      'message': ?message,
      if (offline) 'offline': true,
      '_name': target['deviceName'] ?? target['name'],
      '_peerName': peerName,
    };
    // Durable write before transmission. Network retries reuse the same operation ID.
    busy = true;
    _outbox.add(op);
    _emit();
    try {
      try {
        await _persist();
      } catch (_) {
        _outbox.remove(op);
        fail('Nicht gespeichert. Bitte erneut versuchen.');
      }
      if (offline) return;
      try {
        await _remote(op);
      } catch (e) {
        if (connectionFailure(e)) {
          op['offline'] = true;
          await _persist();
          return;
        }
        if (_closed ||
            e is FirebaseFunctionsException && e.code == 'unauthenticated') {
          rethrow;
        }
        if (e is! LoanError && e is! FirebaseFunctionsException) rethrow;
        _outbox.remove(op);
        await _persist();
        rethrow;
      }
      _outbox.remove(op);
      await _persist();
    } finally {
      busy = false;
      if (!_outbox.contains(op)) await refresh();
      _emit();
    }
  }

  Future<void> clearIssue(Json issue) async {
    issues.remove(issue);
    await _persist();
    _emit();
  }
}
