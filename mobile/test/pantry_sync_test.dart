import 'dart:async';
import 'dart:convert';

import 'package:app/cloud.dart' show JsonMap, vault;
import 'package:app/preparedness/sync.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

JsonMap _snapshot(int litres) => {
  'people': 3,
  'days': 14,
  'stock': [
    {'product': 'water', 'qty': litres, 'place': 'Regal'},
  ],
  'cart': [
    {'product': 'water', 'qty': 84 - litres},
  ],
  'recipeProgress': {'soup': litres},
};

Future<void> _save(String phone, int litres) =>
    PantryStore.save(phone, jsonEncode(_snapshot(litres)));
JsonMap _copy(JsonMap doc) => jsonDecode(jsonEncode(doc)) as JsonMap;

/// Every instance represents one server account. Distinct local keys model
/// the separate secure storage on two phones signed in to that account.
class _Server {
  bool offline = false;
  bool loseReply = false;
  final requests = <JsonMap>[];
  Iterable<JsonMap> get writes =>
      requests.where((request) => request['action'] == 'pantryPut');
  final _receipts = <String, JsonMap>{};
  JsonMap doc = {'version': 0, 'state': null};
  int get version => doc['version'] as int;
  Future<void> Function()? afterCommit;

  Future<JsonMap> call(JsonMap request) async {
    requests.add(_copy(request));
    if (offline) {
      throw FirebaseFunctionsException(code: 'unavailable', message: 'Offline');
    }
    if (request['action'] == 'pantryGet') return _copy(doc);
    if (request['action'] != 'pantryPut') {
      throw FirebaseFunctionsException(
        code: 'invalid-argument',
        message: 'Ungültige Operation',
      );
    }
    final id = request['operationId'] as String;
    // A replay of an applied mutation succeeds even though its base revision
    // is now old. Reuse with different contents is rejected.
    final previous = _receipts[id];
    if (previous != null) {
      if (jsonEncode(previous['state']) != jsonEncode(request['state'])) {
        throw FirebaseFunctionsException(
          code: 'invalid-argument',
          message: 'Ungültige Operation',
        );
      }
      return _copy(previous);
    }
    if (request['baseVersion'] != version) {
      throw FirebaseFunctionsException(code: 'aborted', message: 'Konflikt');
    }
    doc = _copy({'version': version + 1, 'state': request['state']});
    _receipts[id] = doc;
    final pause = afterCommit;
    afterCommit = null;
    if (pause != null) await pause();
    if (loseReply) {
      loseReply = false;
      throw TimeoutException('Antwort verloren');
    }
    return _copy(_receipts[id]!);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Server server;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    server = _Server();
  });

  PantrySync open(String phone) {
    final sync = PantrySync(phone, server.call);
    addTearDown(() {
      if (identical(PantrySync.forProfile(phone), sync)) sync.dispose();
    });
    return sync;
  }

  test(
    'offline save survives restart and uploads when connectivity returns',
    () async {
      server.offline = true;
      final first = open('a');
      await _save('a', 16);
      await first.sync();
      expect(first.pending, isTrue);
      expect(first.choice, isFalse);
      expect(await PantryStore.read('a'), _snapshot(16));
      expect(await PantryStore.read('guest'), isNull);
      expect(server.version, 0);
      final original = server.writes.single;
      expect(original['baseVersion'], 0);
      expect(
        original['operationId'],
        isA<String>().having((id) => id.isNotEmpty, 'present', true),
      );
      first.dispose();

      final restarted = open('a');
      server.offline = false;
      await restarted.sync();
      expect(server.writes.last, original);
      expect(server.doc, {'version': 1, 'state': _snapshot(16)});
      expect(restarted.pending, isFalse);
      expect(restarted.choice, isFalse);
      await restarted.sync();
      expect(server.requests.last, {'action': 'pantryGet'});
      expect(server.writes, hasLength(2));
      await open('b').sync();
      expect(await PantryStore.read('b'), _snapshot(16));
    },
  );

  for (final keepLocal in [false, true]) {
    test(
      'concurrent changes wait for a decision after restart, keep ${keepLocal ? 'phone' : 'server'}',
      () async {
        final a = open('a'), b = open('b');
        await _save('a', 10);
        await a.sync();
        await b.sync();
        expect(await PantryStore.read('b'), _snapshot(10));
        await _save('a', 11);
        await _save('b', 14);
        await a.sync();
        await b.sync();
        expect(b.choice, isTrue);
        expect(b.pending, isTrue);
        expect(await PantryStore.read('b'), _snapshot(14));
        expect(server.doc, {'version': 2, 'state': _snapshot(11)});
        expect(server.requests.last['action'], 'pantryGet');
        final rejected = server.writes.last;
        expect(rejected['baseVersion'], 1);
        final before = server.requests.length;
        b.dispose();
        final reopened = open('b');
        await reopened.sync();
        expect(reopened.choice, isTrue);
        expect(reopened.pending, isTrue);
        expect(server.requests, hasLength(before));
        expect(await reopened.resolve(keepLocal: keepLocal), isTrue);
        await reopened.sync();
        expect(reopened.choice, isFalse);
        expect(reopened.pending, isFalse);
        final expected = _snapshot(keepLocal ? 14 : 11);
        expect(await PantryStore.read('b'), expected);
        expect(server.doc['state'], expected);
        expect(server.version, keepLocal ? 3 : 2);
        if (keepLocal) {
          expect(server.writes.last['baseVersion'], 2);
          expect(
            server.writes.last['operationId'],
            isNot(rejected['operationId']),
          );
        } else {
          expect(server.writes.last, rejected);
        }
        expect(await reopened.resolve(keepLocal: keepLocal), isFalse);
        await a.sync();
        expect(await PantryStore.read('a'), expected);
      },
    );
  }

  test(
    'a change during upload follows with its own operation based on the committed version',
    () async {
      final sync = open('a');
      await _save('a', 20);
      final committed = Completer<void>(), release = Completer<void>();
      server.afterCommit = () async {
        committed.complete();
        await release.future;
      };
      final running = sync.sync();
      await committed.future.timeout(const Duration(seconds: 5));
      try {
        expect(server.version, 1);
        await _save('a', 21);
        expect(await PantryStore.read('a'), _snapshot(21));
        expect(server.writes, hasLength(1));
      } finally {
        release.complete();
      }
      await running;
      expect(server.writes.map((e) => e['baseVersion']), [0, 1]);
      expect(server.writes.map((e) => e['operationId']).toSet(), hasLength(2));
      expect(server.doc, {'version': 2, 'state': _snapshot(21)});
      expect(await PantryStore.read('a'), _snapshot(21));
      expect(sync.pending, isFalse);
      expect(sync.choice, isFalse);
    },
  );

  test(
    'a lost success response is retried once with the same operation ID after restart',
    () async {
      final first = open('a');
      server.loseReply = true;
      await _save('a', 24);
      await first.sync();
      expect(first.pending, isTrue);
      expect(server.doc, {'version': 1, 'state': _snapshot(24)});
      first.dispose();
      final restarted = open('a');
      await restarted.sync();
      expect(server.writes, hasLength(2));
      expect(server.writes.first, server.writes.last);
      expect(server.version, 1);
      expect(restarted.pending, isFalse);
      expect(restarted.choice, isFalse);
      await restarted.sync();
      expect(server.writes, hasLength(2));
      expect(await PantryStore.read('a'), _snapshot(24));
    },
  );

  test(
    'an open planner does not silently replace the visible household snapshot',
    () async {
      final a = open('a'), b = open('b');
      await _save('a', 18);
      await a.sync();
      await b.sync();
      b.enter();
      await b.sync();
      await _save('a', 28);
      await a.sync();
      await b.sync();
      expect(b.choice, isTrue);
      expect(b.pending, isFalse);
      expect(await PantryStore.read('b'), _snapshot(18));
      b.leave();
      await b.sync();
      expect(b.choice, isFalse);
      expect(await PantryStore.read('b'), _snapshot(28));
    },
  );

  test(
    'an older local snapshot migrates without overwriting an existing account',
    () async {
      await _save('a', 12);
      await open('a').sync();
      await vault.write(
        key: 'r27.pantry.1.b',
        value: jsonEncode(_snapshot(27)),
      );
      expect(await PantryStore.read('b'), _snapshot(27));
      final b = open('b');
      await b.sync();
      expect(b.choice, isTrue);
      expect(b.pending, isTrue);
      expect(server.doc, {'version': 1, 'state': _snapshot(12)});
      expect(await PantryStore.read('b'), _snapshot(27));
    },
  );

  test(
    'a late response cannot recreate a pantry after logout and erasure',
    () async {
      final sync = open('a');
      final committed = Completer<void>(), release = Completer<void>();
      server.afterCommit = () async {
        committed.complete();
        await release.future;
      };
      await _save('a', 31);
      final running = sync.sync();
      await committed.future.timeout(const Duration(seconds: 5));
      sync.dispose();
      await PantryStore.erase('a');
      release.complete();
      await running;
      expect(PantrySync.forProfile('a'), isNull);
      expect(await PantryStore.read('a'), isNull);
      expect(PantryStore.equipment('a'), isEmpty);
    },
  );
}
