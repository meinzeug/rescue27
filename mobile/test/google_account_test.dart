import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:app/auth.dart';
import 'package:app/google_account.dart';
import 'package:app/server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_android/google_sign_in_android.dart';
// Test the pinned plugin's real button request up to the Kotlin boundary.
// ignore: implementation_imports
import 'package:google_sign_in_android/src/messages.g.dart';

const _account = {
  'uid': 'google_0042',
  'name': 'Der Testhaushalt',
  'username': 'g-test42',
  'authProvider': 'google',
};
const _session = {'user': _account, 'token': 'only-for-test'};
const _client = '123456789-test.apps.googleusercontent.com';
const _vault = FlutterSecureStorage();
const _key = 'r27.dorf.session.v1';

class _CredentialHost extends GoogleSignInApi {
  final requests = <GetCredentialRequestParams>[];
  int clears = 0;
  GetCredentialFailureType? fail;
  Completer<void>? wait;
  @override
  Future<GetCredentialResult> getCredential(
    GetCredentialRequestParams params,
  ) async {
    requests.add(params);
    if (wait != null) await wait!.future;
    if (fail != null) {
      return GetCredentialFailure(
        type: fail!,
        message: 'private-test-diagnostic',
        details: 'private-id',
      );
    }
    return GetCredentialSuccess(
      credential: PlatformGoogleIdTokenCredential(
        email: 'private@example.test',
        uniqueId: 'private-id',
        idToken: 'credential-${params.nonce}',
      ),
    );
  }

  @override
  Future<void> clearCredentialState() async => clears++;
}

typedef _Request = ({
  String verb,
  Uri url,
  Map<String, String> headers,
  ServerJson? body,
});

class _Api {
  final host = _CredentialHost();
  final requests = <_Request>[];
  int number = 0;
  int loginStatus = 200, deleteStatus = 200, sessionStatus = 200;
  bool online = true;
  String? clientId = _client;
  String? invalidNonce;

  late final server = DorfServer(
    google: GoogleAccountClient(create: () => GoogleSignInAndroid(api: host)),
    transport: (verb, uri, headers, body, _) async {
      requests.add((
        verb: verb,
        url: uri,
        headers: headers,
        body: body == null ? null : jsonDecode(body) as ServerJson,
      ));
      if (!online) throw const SocketException('No test network');
      ServerReply send(ServerJson object, [int status = 200]) => (
        status: status,
        body: jsonEncode(
          status == 200
              ? object
              : {
                  'error': {
                    'code': status == 401
                        ? 'unauthenticated'
                        : 'permission-denied',
                    'message': 'sensitive-test-diagnostic',
                  },
                },
        ),
      );
      return switch (uri.path) {
        '/api/auth/google/config' => send({'clientId': clientId}),
        '/api/auth/google/challenge' => send({
          'nonce': invalidNonce ?? 'test-nonce-use-only-once-${++number}',
        }),
        '/api/auth/google' => send(_session, loginStatus),
        '/api/session' => send({'user': _account}, sessionStatus),
        '/api/delete' => send({'ok': true}, deleteStatus),
        '/api/logout' => send({'ok': true}),
        _ => throw StateError('Unexpected endpoint'),
      };
    },
  );
}

Matcher _code(String code) => isA<ServerFailure>()
    .having((error) => error.code, 'code', code)
    .having((error) => error.message, 'message', isNot(contains('diagnostic')));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'Android forwards the server nonce in the explicit Google button flow and stores only our session',
    () async {
      final api = _Api();
      await api.server.signInWithGoogle();
      expect(api.requests.map((r) => r.url.path), [
        '/api/auth/google/config',
        '/api/auth/google/challenge',
        '/api/auth/google',
      ]);
      for (final request in api.requests) {
        expect(request.url.origin, 'https://rescue.dorfspy.de');
        expect(request.url.query, isEmpty);
        expect(request.headers['X-Rescue-Client'], 'app');
        expect(request.headers.containsKey('Authorization'), isFalse);
        if (request.body != null) {
          expect(request.headers['Content-Type'], 'application/json');
        }
      }
      expect(api.requests.map((r) => r.verb), ['GET', 'POST', 'POST']);
      expect(api.requests[1].body, isEmpty);
      final request = api.host.requests.single;
      expect(request.useButtonFlow, isTrue);
      expect(request.serverClientId, _client);
      expect(request.nonce, 'test-nonce-use-only-once-1');
      expect(api.requests.last.body, {
        'credential': 'credential-${request.nonce}',
        'nonce': request.nonce,
      });
      expect(api.server.user!.google, isTrue);
      final session = await _vault.read(key: _key);
      expect(jsonDecode(session!), _session);
      expect(session, isNot(contains('credential-')));
      expect(session, isNot(contains('private')));
      final offline = _Api()..online = false;
      await offline.server.restore();
      expect(offline.requests, isEmpty);
      expect(offline.host.requests, isEmpty);
      expect(offline.server.user!.authProvider, 'google');
      await expectLater(
        offline.server.verify(_account['uid']!),
        throwsA(_code('unavailable')),
      );
      expect(offline.server.user!.uid, _account['uid']);
      await offline.server.signOut();
      expect(offline.host.clears, 1);
      expect(offline.server.user, isNull);
      expect(await _vault.read(key: _key), isNull);
    },
  );

  test(
    'Cancellation, expired proof and retry each use a fresh nonce and do not cache Google credentials',
    () async {
      final api = _Api();
      api.host.fail = GetCredentialFailureType.canceled;
      await expectLater(
        api.server.signInWithGoogle(),
        throwsA(_code('google-canceled')),
      );
      expect(api.server.user, isNull);
      expect(api.requests, hasLength(2));
      expect(await _vault.read(key: _key), isNull);
      api.host.fail = null;
      api.loginStatus = 401;
      await expectLater(
        api.server.signInWithGoogle(),
        throwsA(_code('google-invalid')),
      );
      expect(api.server.user, isNull);
      api.loginStatus = 200;
      await api.server.signInWithGoogle();
      await api.server.signOut();
      await api.server.signInWithGoogle();
      expect(api.host.requests.map((r) => r.nonce).toSet(), hasLength(4));
      expect(api.host.requests.every((r) => r.useButtonFlow), isTrue);
    },
  );

  test(
    'Invalid configuration, missing nonce and device errors never submit a proof',
    () async {
      final api = _Api()..clientId = null;
      await expectLater(
        api.server.signInWithGoogle(),
        throwsA(_code('google-config')),
      );
      api.clientId = 'https://example.test';
      await expectLater(
        api.server.signInWithGoogle(),
        throwsA(_code('google-config')),
      );
      api.clientId = _client;
      api.invalidNonce = 'too short';
      await expectLater(
        api.server.signInWithGoogle(),
        throwsA(_code('invalid-response')),
      );
      expect(api.host.requests, isEmpty);
      api.invalidNonce = null;
      api.host.fail = GetCredentialFailureType.unsupported;
      await expectLater(
        api.server.signInWithGoogle(),
        throwsA(_code('google-device')),
      );
      expect(
        api.requests.where((r) => r.url.path == '/api/auth/google'),
        isEmpty,
      );
    },
  );

  test(
    'A second tap cannot race the credential picker or start password sign-in',
    () async {
      final api = _Api();
      final pending = Completer<void>();
      api.host.wait = pending;
      final login = api.server.signInWithGoogle();
      await expectLater(
        api.server.signInWithGoogle(),
        throwsA(_code('failed-precondition')),
      );
      await expectLater(
        api.server.signIn(username: 'alice', password: 'only-for-test-123'),
        throwsA(_code('failed-precondition')),
      );
      pending.complete();
      await login;
      expect(api.host.requests, hasLength(1));
    },
  );

  test(
    'Only a matching fresh proof and a confirmed deletion may erase the Google profile',
    () async {
      final api = _Api();
      await api.server.signInWithGoogle();
      var erased = 0;
      Future<void> erase() async {
        erased++;
      }

      Future<void> remove() =>
          api.server.deleteAccount('never-send-this', erase);
      api.host.fail = GetCredentialFailureType.canceled;
      await expectLater(remove(), throwsA(_code('google-canceled')));
      expect(api.requests.where((r) => r.url.path == '/api/delete'), isEmpty);
      api.host.fail = null;
      api.deleteStatus = 403;
      await expectLater(remove(), throwsA(_code('google-account')));
      api.deleteStatus = 401;
      await expectLater(remove(), throwsA(_code('google-invalid')));
      expect(api.requests.last.url.path, '/api/session');
      expect(api.server.user!.google, isTrue);
      expect(erased, 0);
      expect(api.host.clears, 0);
      api.deleteStatus = 200;
      await remove();
      final challenges = api.requests
          .where((r) => r.url.path == '/api/auth/google/challenge')
          .toList();
      expect(challenges, hasLength(5));
      expect(challenges.first.body, isEmpty);
      expect(challenges.first.headers['Authorization'], isNull);
      for (final challenge in challenges.skip(1)) {
        expect(challenge.body, {'purpose': 'delete'});
        expect(challenge.headers['Authorization'], 'Bearer only-for-test');
      }
      final request = api.requests.last;
      expect(request.url.path, '/api/delete');
      expect(request.headers['Authorization'], 'Bearer only-for-test');
      expect(request.body, {
        'credential': 'credential-test-nonce-use-only-once-5',
        'nonce': 'test-nonce-use-only-once-5',
      });
      expect(erased, 1);
      expect(api.host.clears, 1);
      expect(api.server.user, isNull);
      expect(await _vault.read(key: _key), isNull);
    },
  );

  test(
    'A separately expired session ends the login without erasing household data',
    () async {
      final api = _Api()
        ..deleteStatus = 401
        ..sessionStatus = 401;
      await api.server.signInWithGoogle();
      await expectLater(
        api.server.deleteAccount('', () async {
          fail('No local deletion');
        }),
        throwsA(_code('unauthenticated')),
      );
      expect(api.server.user, isNull);
      expect(await _vault.read(key: _key), isNull);
    },
  );

  testWidgets(
    'DORF offers Google login and registration, with guest and password alternatives',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 680);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.45)),
            child: child!,
          ),
          home: Login(guest: () {}, connected: true),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.text('Mit Google fortfahren'),
        dorf ? findsOneWidget : findsNothing,
      );
      expect(find.text('Passwort'), findsOneWidget);
      expect(find.text('Dorfmodus ohne Anmeldung'), findsOneWidget);
      final create = find.text('Neues Konto erstellen');
      await t.ensureVisible(create);
      await t.pumpAndSettle();
      await t.tap(create);
      await t.pumpAndSettle();
      expect(find.text('Vorname oder Spitzname'), findsOneWidget);
      expect(
        find.text('Mit Google fortfahren'),
        dorf ? findsOneWidget : findsNothing,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Google account deletion requires explicit confirmation instead of a password',
    (t) async {
      await _vault.write(key: _key, value: jsonEncode(_session));
      await dorfServer.restore();
      var erased = false;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => deleteRemote(context, null, () async {
                  erased = true;
                }),
                child: const Text('Löschen'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Löschen'));
      await t.pumpAndSettle();
      expect(find.text('Passwort bestätigen'), findsNothing);
      expect(
        find.textContaining('Google-Konto bleibt bestehen'),
        findsOneWidget,
      );
      await t.tap(find.text('Abbrechen'));
      await t.pumpAndSettle();
      expect(erased, isFalse);
      expect(dorfServer.user!.uid, _account['uid']);
    },
    skip: !dorf,
  );
}
