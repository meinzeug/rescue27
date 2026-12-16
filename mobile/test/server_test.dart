import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:app/mesh/mesh.dart';
import 'package:app/preparedness/pantry.dart';
import 'package:app/auth.dart';
import 'package:app/cloud.dart' as cloud;
import 'package:app/server.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const _alice = {'uid': 'alice_123', 'name': 'Alice', 'username': 'alice.test'};
const _bob = {'uid': 'bob-765', 'name': 'Bob', 'username': 'bob77'};
const _pass = ' simulated password ';
const _session = {'user': _alice, 'token': 'only-for-test-A'};
const _other = {'user': _bob, 'token': 'only-for-test-B'};
const _vault = FlutterSecureStorage();
const _key = 'r27.dorf.session.v1';

ServerReply _reply(ServerJson body, [int status = 200]) =>
    (status: status, body: jsonEncode(body));
ServerReply _error(int status, String code) => _reply({
  'error': {'code': code, 'message': '$_pass (sensitive server diagnostic)'},
}, status);

Matcher _failure(String code) =>
    isA<ServerFailure>().having((e) => e.code, 'code', code);

typedef _Request = ({
  String method,
  Uri uri,
  Map<String, String> headers,
  ServerJson? data,
  Duration limit,
});

class _Fake {
  final requests = <_Request>[];
  FutureOr<ServerReply> Function(_Request) respond = (_) => _reply(_session);
  late final client = DorfServer(
    transport: (method, uri, headers, body, limit) async {
      final request = (
        method: method,
        uri: uri,
        headers: headers,
        data: body == null ? null : jsonDecode(body) as ServerJson,
        limit: limit,
      );
      requests.add(request);
      return respond(request);
    },
  );

  Future<void> login() =>
      client.signIn(username: _alice['username']!, password: _pass);
}

class _TestMeshStore implements MeshStore {
  Uint8List? bytes;
  @override
  Future<Uint8List> key() async => Uint8List(32);
  @override
  Future<Uint8List?> read() async => bytes;
  @override
  Future<void> put(Uint8List encrypted) async {
    bytes = encrypted;
  }

  @override
  Future<void> erase() async {
    bytes = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'expired credentials leave cached pantry data intact for the same profile',
    () async {
      const snapshot = {
        'stock': [
          {'product': 'water', 'qty': 23, 'place': 'Regal'},
        ],
        'people': 3,
        'cart': [],
        'days': 14,
      };
      final fake = _Fake();
      await fake.login();
      await PantryStore.save(fake.client.user!.uid, jsonEncode(snapshot));
      fake.respond = (_) => _error(401, 'unauthenticated');
      await expectLater(
        fake.client.call({'action': 'pantryGet'}),
        throwsA(_failure('unauthenticated')),
      );
      expect(await PantryStore.read('guest'), isNull);
      expect(await PantryStore.read('bob-765'), isNull);
      final renewed = _Fake();
      await renewed.login();
      expect(await PantryStore.read(renewed.client.user!.uid), snapshot);
      final offline = _Fake()
        ..respond = (_) => throw const SocketException('offline');
      await offline.client.restore();
      expect(await PantryStore.read(offline.client.user!.uid), snapshot);
      expect(offline.requests, isEmpty);
    },
  );

  test(
    'DORF mailbox carries encrypted messages and receipts between confirmed village peers',
    () async {
      final alice = _Fake();
      final bob = _Fake()..respond = (_) => _reply(_other);
      await alice.login();
      await bob.client.signIn(username: 'bob77', password: _pass);
      Future<MeshService> open(_Fake phone) => MeshService.open(
        profile: phone.client.user!.uid,
        name: phone.client.user!.name,
        store: _TestMeshStore(),
      );
      final a = await open(alice), b = await open(bob);
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      final inboxes = <String, List<ServerJson>>{};
      final cards = <String, ServerJson>{};
      ServerReply respond(_Request req) {
        final uid = switch (req.headers['Authorization']) {
          'Bearer only-for-test-A' => 'alice_123',
          'Bearer only-for-test-B' => 'bob-765',
          _ => null,
        };
        if (uid == null) return _error(401, 'unauthenticated');
        final friend = uid == 'alice_123' ? 'bob-765' : 'alice_123';
        final data = req.data!;
        switch (data['action']) {
          case 'profile':
            return _reply({'ok': true});
          case 'registerKey':
            cards[uid] = {'keyId': data['keyId'], 'card': data['card']};
            return _reply({'ok': true});
          case 'friends':
            return _reply({
              'friends': [
                {'uid': friend, 'mutual': true},
              ],
            });
          case 'keys':
            return _reply({
              'keys': [if (cards.containsKey(friend)) cards[friend]],
            });
          case 'mailPull':
            return _reply({'items': inboxes[uid] ?? []});
          case 'mailDelete':
            inboxes[uid]?.removeWhere((item) => item['id'] == data['id']);
            return _reply({'ok': true});
          case 'mailSend':
            (inboxes[friend] ??= []).add({
              'id': data['id'],
              'uid': uid,
              'envelope': data['envelope'],
            });
            return _reply({'ok': true});
          case 'bridgePull':
            return _reply({'items': []});
          default:
            return _error(400, 'invalid-argument');
        }
      }

      alice.respond = bob.respond = respond;
      final send = cloud.Mailbox(
        'alice_123',
        a,
        alice.client.bind('alice_123'),
      );
      final receive = cloud.Mailbox('bob-765', b, bob.client.bind('bob-765'));
      await send.read();
      await receive.read();
      await send.sync();
      await receive.sync();
      await send.sync();
      expect(a.peers.single.id, b.id);
      expect(b.peers.single.id, a.id);
      await a.send(
        recipients: [b.id],
        kind: 'message',
        data: {'text': 'Test am Dorfplatz'},
      );
      await send.sync();
      expect(send.warning, isNull);
      expect(a.events.single.status, 'Unterwegs');
      expect(inboxes['bob-765'], hasLength(1));
      expect(
        inboxes['bob-765']!.single['envelope'],
        isNot(contains('Test am Dorfplatz')),
      );
      await receive.sync();
      expect(receive.warning, isNull);
      expect(b.events.single.data['text'], 'Test am Dorfplatz');
      expect(inboxes['bob-765'], isEmpty);
      await send.sync();
      expect(a.events.single.acknowledgedAt, isNotNull);
      expect(inboxes['alice_123'], isEmpty);
    },
  );

  test(
    'registration encodes a normalized handle and exact password only in a TLS POST',
    () async {
      final fake = _Fake();
      await fake.client.signIn(
        name: ' Alice ',
        username: ' ALICE.Test ',
        password: _pass,
      );
      final request = fake.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.toString(), 'https://rescue.dorfspy.de/api/register');
      expect(request.headers, {
        'X-Rescue-Client': 'app',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      });
      expect(request.data, {
        'username': 'alice.test',
        'name': 'Alice',
        'password': _pass,
      });
      final saved = await _vault.readAll();
      expect(saved.keys, [_key]);
      expect(jsonDecode(saved[_key]!), _session);
      expect(saved[_key], isNot(contains(_pass)));
      expect(fake.client.user!.name, 'Alice');
    },
  );

  test('invalid input fails locally without issuing a request', () async {
    final fake = _Fake();
    for (final username in [
      'ab',
      '-alice',
      '.alice',
      'a+bc',
      'äbc',
      'a' * 41,
    ]) {
      await expectLater(
        fake.client.signIn(username: username, password: _pass),
        throwsA(_failure('invalid-username')),
      );
    }
    for (final password in ['a' * 11, 'x' * 129]) {
      await expectLater(
        fake.client.signIn(username: 'bob', password: password),
        throwsA(_failure('weak-password')),
      );
    }
    for (final name in ['   ', 'x' * 51]) {
      await expectLater(
        fake.client.signIn(username: 'bob', password: _pass, name: name),
        throwsA(_failure('invalid-name')),
      );
    }
    expect(fake.requests, isEmpty);
  });

  test(
    'restart is fully offline and timeouts preserve the account for subsequent restarts',
    () async {
      await _Fake().login();
      final fake = _Fake()..respond = (_) => throw const SocketException(_pass);
      await fake.client.restore();
      expect(fake.requests, isEmpty);
      expect(fake.client.user!.uid, 'alice_123');
      await expectLater(
        fake.client.verify('alice_123'),
        throwsA(_failure('unavailable')),
      );
      fake.respond = (_) => throw TimeoutException(_pass);
      await expectLater(
        fake.client.call({'action': 'pantryGet'}),
        throwsA(_failure('deadline-exceeded')),
      );
      expect(fake.client.user!.uid, 'alice_123');
      final restarted = _Fake();
      await restarted.client.restore();
      expect(restarted.client.user!.uid, 'alice_123');
      expect(restarted.requests, isEmpty);
    },
  );

  test(
    'ping is public, GET session and unwrapped rescue actions use the same bearer',
    () async {
      final fake = _Fake();
      fake.respond = (_) => _reply({'ok': true});
      expect(await fake.client.call({'action': 'ping'}), {'ok': true});
      expect(
        fake.requests.single.headers.containsKey('Authorization'),
        isFalse,
      );
      expect(fake.requests.single.limit, const Duration(seconds: 5));
      fake.respond = (_) => _reply(_session);
      await fake.login();
      expect(fake.requests.last.uri.path, '/api/login');
      expect(fake.requests.last.data, {
        'username': 'alice.test',
        'password': _pass,
      });
      expect(fake.requests.last.headers.containsKey('Authorization'), isFalse);
      await fake.client.verify('alice_123');
      final verified = fake.requests.last;
      expect(verified.uri.path, '/api/session');
      expect(verified.method, 'GET');
      expect(verified.data, isNull);
      expect(verified.headers['Authorization'], 'Bearer only-for-test-A');

      final bound = fake.client.bind('alice_123');
      fake.respond = (_) => _reply({'value': 42});
      for (final action in [
        'profile',
        'mailPull',
        'mailSend',
        'bridgePull',
        'pantryGet',
        'pantryPut',
      ]) {
        final data = {
          'action': action,
          'extra': {'ä': '✓'},
        };
        expect(await bound(data), {'value': 42});
        final sent = fake.requests.last;
        expect(sent.uri.toString(), 'https://rescue.dorfspy.de/api/rescue');
        expect(sent.method, 'POST');
        expect(sent.data, data);
        expect(sent.headers['Authorization'], 'Bearer only-for-test-A');
        expect(sent.headers['X-Rescue-Client'], 'app');
      }
      final before = fake.requests.length;
      await expectLater(
        fake.client.bind('bob-765')({'action': 'pantryGet'}),
        throwsA(_failure('unauthenticated')),
      );
      expect(fake.requests, hasLength(before));
    },
  );

  test(
    'offline logout clears the credential and still attempts authenticated revocation',
    () async {
      final fake = _Fake();
      await fake.login();
      fake.respond = (_) => throw const SocketException('offline');
      await fake.client.signOut();
      expect(fake.client.user, isNull);
      expect(await _vault.read(key: _key), isNull);
      expect(fake.requests.last.uri.path, '/api/logout');
      expect(fake.requests.last.data, isEmpty);
      expect(
        fake.requests.last.headers['Authorization'],
        'Bearer only-for-test-A',
      );
      final second = _Fake();
      await second.client.restore();
      expect(second.client.user, isNull);
      await expectLater(
        second.client.call({'action': 'teamGet'}),
        throwsA(_failure('unauthenticated')),
      );
      expect(second.requests, isEmpty);
    },
  );

  test(
    '401 invalidates only its active login and notifies the login screen',
    () async {
      final fake = _Fake();
      await fake.login();
      var updates = 0;
      fake.client.addListener(() => updates++);
      fake.respond = (_) => _error(403, 'permission-denied');
      await expectLater(
        fake.client.call({'action': 'teamGet'}),
        throwsA(_failure('permission-denied')),
      );
      expect(updates, 0);
      expect(fake.client.user, isNotNull);
      fake.respond = (_) => (status: 401, body: '<html>denied</html>');
      await expectLater(
        fake.client.verify('alice_123'),
        throwsA(_failure('unauthenticated')),
      );
      expect(updates, 1);
      expect(fake.client.user, isNull);
      expect(await _vault.read(key: _key), isNull);
      expect(fake.client.notice, contains('erneut'));
      fake.respond = (_) => _reply(_session);
      await fake.login();
      expect(updates, 2);
      expect(fake.client.notice, isNull);
    },
  );

  test(
    'responses from a previous login cannot log out or write into the next account',
    () async {
      final fake = _Fake();
      await fake.login();
      final old = fake.client.bind('alice_123');
      final slow = Completer<ServerReply>();
      fake.respond = (_) => slow.future;
      final lateResponse = old({'action': 'pantryGet'});
      fake.respond = (_) => _reply({'ok': true});
      await fake.client.signOut();
      fake.respond = (_) => _reply(_other);
      await fake.client.signIn(username: 'bob77', password: _pass);
      slow.complete(_error(401, 'unauthenticated'));
      await expectLater(lateResponse, throwsA(_failure('unauthenticated')));
      expect(fake.client.user!.uid, 'bob-765');
      expect(jsonDecode((await _vault.read(key: _key))!), _other);
      final count = fake.requests.length;
      await expectLater(
        old({'action': 'pantryPut'}),
        throwsA(_failure('unauthenticated')),
      );
      expect(fake.requests, hasLength(count));
      await fake.client.signOut();
      fake.respond = (_) => _reply(_session);
      await fake.login();
      await expectLater(
        old({'action': 'pantryPut'}),
        throwsA(_failure('unauthenticated')),
      );
    },
  );

  test(
    'invalid identity and unreadable saved sessions never become guest or other accounts',
    () async {
      await _vault.write(key: _key, value: 'broken');
      final fake = _Fake();
      await fake.client.restore();
      expect(fake.client.user, isNull);
      expect(fake.client.notice, isNotNull);
      for (final bad in [
        _other,
        {
          'user': {..._alice, 'uid': 'guest'},
          'token': 'token',
        },
        {'user': _alice, 'token': 'injected\nheader'},
      ]) {
        fake.respond = (_) => _reply(bad);
        await expectLater(fake.login(), throwsA(_failure('invalid-response')));
        expect(fake.client.user, isNull);
      }
      fake.respond = (_) => _reply(_session);
      await fake.login();
      fake.respond = (_) => _reply({'user': _bob});
      await expectLater(
        fake.client.verify('alice_123'),
        throwsA(_failure('unauthenticated')),
      );
      expect(fake.client.user, isNull);
    },
  );

  test(
    'server diagnostics and untrusted values stay out of authentication messages',
    () async {
      final fake = _Fake();
      for (final error in [
        _error(401, 'unauthenticated'),
        _error(429, 'too-many-requests'),
        _error(503, 'unavailable'),
        _error(400, _pass),
        (status: 200, body: 'not JSON'),
        (status: 307, body: jsonEncode(_session)),
      ]) {
        fake.respond = (_) => error;
        await expectLater(
          fake.login(),
          throwsA(
            isA<ServerFailure>()
                .having(authMessage, 'message', isNot(contains(_pass)))
                .having((e) => e.code, 'code', isNot(contains(_pass))),
          ),
        );
        expect(fake.client.user, isNull);
      }
    },
  );

  test('only a confirmed server deletion triggers local erasure', () async {
    final fake = _Fake();
    await fake.login();
    var deleted = false;
    Future<void> erase() async {
      deleted = true;
    }

    fake.respond = (_) => _error(401, 'wrong-password');
    await expectLater(
      fake.client.deleteAccount('wrong', erase),
      throwsA(_failure('wrong-password')),
    );
    expect(deleted, isFalse);
    expect(fake.client.user, isNotNull);
    fake.respond = (_) => _reply({'ok': false});
    await expectLater(
      fake.client.deleteAccount(_pass, erase),
      throwsA(_failure('invalid-response')),
    );
    expect(deleted, isFalse);
    fake.respond = (_) => _reply({'ok': true});
    await fake.client.deleteAccount(_pass, erase);
    expect(fake.requests.last.uri.path, '/api/delete');
    expect(fake.requests.last.data, {'password': _pass});
    expect(
      fake.requests.last.headers['Authorization'],
      'Bearer only-for-test-A',
    );
    expect(deleted, isTrue);
    expect(fake.client.user, isNull);
    expect(await _vault.read(key: _key), isNull);
  });

  test(
    'DORF initialization reads the vault without Firebase and binds the profile',
    () async {
      await _vault.write(key: _key, value: jsonEncode(_session));
      await cloud.initializeCloud();
      expect(cloud.dorfServer.user!.uid, 'alice_123');
      await expectLater(
        cloud.gatewayFor('bob-765')({'action': 'mailPull'}),
        throwsA(
          isA<FirebaseFunctionsException>().having(
            (e) => e.code,
            'code',
            'unauthenticated',
          ),
        ),
      );
    },
    skip: !dorf,
  );

  testWidgets(
    'DORF offers username login and guest mode without email recovery',
    (tester) async {
      var guest = false;
      await tester.pumpWidget(
        MaterialApp(home: Login(connected: true, guest: () => guest = true)),
      );
      expect(find.text('Benutzername'), findsOneWidget);
      expect(find.text('E-Mail'), findsNothing);
      expect(find.text('Passwort vergessen?'), findsNothing);
      await tester.ensureVisible(find.text('Neues Konto erstellen'));
      await tester.tap(find.text('Neues Konto erstellen'));
      await tester.pumpAndSettle();
      expect(find.text('Vorname oder Spitzname'), findsOneWidget);
      expect(find.textContaining('12–128'), findsOneWidget);
      await tester.ensureVisible(find.text('Dorfmodus ohne Anmeldung'));
      await tester.tap(find.text('Dorfmodus ohne Anmeldung'));
      expect(guest, isTrue);
    },
    skip: !dorf,
  );
}
