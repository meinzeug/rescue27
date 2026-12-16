import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'google_account.dart';

const dorf = bool.fromEnvironment('DORF');
const _host = 'rescue.dorfspy.de';
typedef ServerJson = Map<String, dynamic>;
typedef ServerReply = ({int status, String body});
typedef ServerTransport =
    Future<ServerReply> Function(
      String method,
      Uri uri,
      Map<String, String> headers,
      String? body,
      Duration limit,
    );

/// Pool TLS connections for mailbox, household and lending synchronization.
/// Never follow redirects with credentials, even within the same host.
final _http = HttpClient()
  ..connectionTimeout = const Duration(seconds: 8)
  ..idleTimeout = const Duration(seconds: 25)
  ..maxConnectionsPerHost = 6;

Future<ServerReply> _exchange(
  String method,
  Uri uri,
  Map<String, String> headers,
  String? body,
  Duration limit,
) async {
  HttpClientRequest? pending;
  bool expired = false;
  Future<ServerReply> send() async {
    final request = await _http.openUrl(method, uri);
    pending = request;
    if (expired) {
      request.abort();
      throw TimeoutException('Zeitlimit');
    }
    request.followRedirects = false;
    headers.forEach((k, v) => request.headers.set(k, v));
    if (body != null) request.add(utf8.encode(body));
    final response = await request.close();
    const maxBytes = 12 * 1024 * 1024;
    final bytes = BytesBuilder(copy: false);
    await for (final part in response) {
      if (expired || bytes.length + part.length > maxBytes) {
        throw const FormatException('Antwort zu groß');
      }
      bytes.add(part);
    }
    return (status: response.statusCode, body: utf8.decode(bytes.takeBytes()));
  }

  return send().timeout(
    limit,
    onTimeout: () {
      expired = true;
      pending?.abort();
      throw TimeoutException('Zeitlimit');
    },
  );
}

/// UI-visible identity. Credentials are kept out of widgets, error messages,
/// device records, invitations and radio packets.
class DorfUser {
  const DorfUser._(this.uid, this.name, this.username, this.authProvider);
  final String uid, name, username, authProvider;
  bool get google => authProvider == 'google';

  factory DorfUser._read(dynamic value) {
    if (value is! ServerJson) throw const ServerFailure('invalid-response');
    final uid = value['uid'],
        name = value['name'],
        username = value['username'],
        provider = value['authProvider'] ?? 'password';
    if (uid is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{1,160}$').hasMatch(uid) ||
        uid == 'guest' ||
        uid == 'demo' ||
        name is! String ||
        name.trim().isEmpty ||
        name.runes.length > 50 ||
        (provider != 'password' && provider != 'google') ||
        username is! String ||
        !_validUsername.hasMatch(username)) {
      throw const ServerFailure('invalid-response');
    }
    return DorfUser._(uid, name.trim(), username, provider as String);
  }
  ServerJson _encode() => {
    'uid': uid,
    'name': name,
    'username': username,
    if (google) 'authProvider': authProvider,
  };
}

final _validUsername = RegExp(r'^[a-z0-9][a-z0-9._-]{2,39}$');

/// Only locally defined codes reach the UI. Never surface server bodies,
/// request data, tokens, transport exceptions or credentials.
class ServerFailure implements Exception {
  const ServerFailure(this.code);
  final String code;
  String get message => switch (code) {
    'google-config' =>
      'Google-Anmeldung ist für diese App noch nicht eingerichtet. Du kannst dich mit deinem Benutzernamen anmelden oder den Gastzugang nutzen.',
    'google-canceled' => 'Google-Anmeldung abgebrochen.',
    'google-interrupted' =>
      'Google-Anmeldung unterbrochen. Versuche es erneut.',
    'google-device' =>
      'Die Google-Kontoauswahl ist nicht verfügbar. Prüfe Google Play-Dienste und dein Google-Konto auf diesem Handy.',
    'google-account' =>
      'Bitte bestätige mit demselben Google-Konto, mit dem du angemeldet bist.',
    'google-invalid' =>
      'Die Google-Bestätigung ist ungültig oder abgelaufen. Bitte starte die Kontoauswahl erneut.',
    'google-failed' =>
      'Google-Anmeldung fehlgeschlagen. Prüfe die Verbindung und versuche es erneut.',
    'invalid-username' =>
      'Benutzername mit 3 bis 40 Zeichen. Beginne mit einem Buchstaben oder einer Zahl. Erlaubt sind a–z, 0–9, Punkt, Unterstrich und Bindestrich.',
    'invalid-name' => 'Bitte gib einen Namen mit höchstens 50 Zeichen ein.',
    'weak-password' =>
      'Das Passwort braucht 12 bis 128 Zeichen. Leerzeichen sind erlaubt.',
    'already-exists' ||
    'username-taken' ||
    'username-already-in-use' => 'Dieser Benutzername ist bereits vergeben.',
    'invalid-credentials' ||
    'wrong-password' => 'Benutzername oder Passwort stimmt nicht.',
    'unauthenticated' =>
      'Deine Sitzung ist abgelaufen. Bitte melde dich erneut an.',
    'permission-denied' => 'Dafür fehlt dir die Berechtigung.',
    'not-found' => 'Dieser Eintrag ist nicht mehr verfügbar.',
    'invalid-argument' => 'Bitte prüfe deine Eingaben.',
    'failed-precondition' || 'aborted' || 'conflict' =>
      'Der Eintrag hat sich geändert. Aktualisiere die Ansicht und prüfe den Stand.',
    'resource-exhausted' || 'too-many-requests' =>
      'Zu viele Anfragen. Bitte versuche es später erneut.',
    'storage' =>
      'Der geschützte Speicher ist gesperrt. Entsperre dein Handy und versuche es erneut.',
    'invalid-response' =>
      'Der Server hat keine gültige Antwort gesendet. Bitte später erneut versuchen.',
    'deadline-exceeded' || 'unavailable' =>
      'Der Server ist gerade nicht erreichbar. Prüfe deine Verbindung.',
    _ => 'Die Anfrage ist fehlgeschlagen. Bitte versuche es erneut.',
  };
}

final dorfServer = DorfServer();

class DorfServer extends ChangeNotifier {
  DorfServer({ServerTransport? transport, GoogleAccountClient? google})
    : _transport = transport ?? _exchange,
      _google = google ?? GoogleAccountClient();
  final GoogleAccountClient _google;
  final ServerTransport _transport;
  static const _storage = FlutterSecureStorage();
  static const _key = 'r27.dorf.session.v1';
  DorfUser? _user;
  DorfUser? get user => _user;
  String? _token, notice;
  int _revision = 0;
  bool _signingIn = false;
  bool _deleting = false;
  bool _forgetting = false;

  /// Restoring the local session never blocks on a network probe. An expired
  /// token is rejected when an authenticated request actually reaches the server.
  Future<void> restore() async {
    if (_user != null || _signingIn || _forgetting) return;
    final revision = _revision;
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty || revision != _revision || _signingIn) {
        return;
      }
      final data = jsonDecode(raw) as ServerJson;
      final account = DorfUser._read(data['user']);
      final token = _readToken(data['token']);
      _user = account;
      _token = token;
      _revision++;
      notice = null;
      notifyListeners();
    } catch (_) {
      notice =
          'Gespeicherte Anmeldung nicht lesbar. Bitte entsperre das Handy oder melde dich erneut an.';
    }
  }

  String _readToken(dynamic value) {
    if (value is! String ||
        value.isEmpty ||
        value.length > 8192 ||
        !RegExp(r'^[\x21-\x7e]+$').hasMatch(value)) {
      throw const ServerFailure('invalid-response');
    }
    return value;
  }

  Future<ServerJson> _request(
    String endpoint, {
    ServerJson? data,
    String? bearer,
  }) async {
    final uri = Uri.https(_host, '/api/$endpoint');
    final headers = {
      'X-Rescue-Client': 'app',
      'Accept': 'application/json',
      if (data != null) 'Content-Type': 'application/json',
      if (bearer != null) 'Authorization': 'Bearer $bearer',
    };
    final limit = Duration(seconds: data?['action'] == 'ping' ? 5 : 20);
    ServerReply reply;
    try {
      reply = await _transport(
        data == null ? 'GET' : 'POST',
        uri,
        headers,
        data == null ? null : jsonEncode(data),
        limit,
      ).timeout(limit);
    } on TimeoutException {
      throw const ServerFailure('deadline-exceeded');
    } catch (_) {
      throw const ServerFailure('unavailable');
    }
    if (reply.status >= 500 ||
        reply.status == 408 ||
        reply.status < 200 ||
        (reply.status >= 300 && reply.status < 400)) {
      throw const ServerFailure('unavailable');
    }
    ServerJson? body;
    try {
      final decoded = jsonDecode(reply.body);
      if (decoded is ServerJson) body = decoded;
    } catch (_) {
      // The status still carries meaning if a proxy returned HTML.
    }
    if (reply.status >= 400) {
      final error = body?['error'];
      final code = error is ServerJson ? error['code'] : null;
      if (reply.status == 401) {
        throw ServerFailure(switch (endpoint) {
          'login' || 'register' => 'invalid-credentials',
          'auth/google' => 'google-invalid',
          'auth/google/challenge' when bearer == null => 'google-invalid',
          'delete'
              when code == 'wrong-password' || code == 'invalid-credentials' =>
            'wrong-password',
          _ => 'unauthenticated',
        });
      }
      if (reply.status == 429) throw const ServerFailure('resource-exhausted');
      if (code is String && RegExp(r'^[a-z][a-z-]{1,48}$').hasMatch(code)) {
        throw ServerFailure(code);
      }
      throw ServerFailure(switch (reply.status) {
        403 => 'permission-denied',
        404 => 'not-found',
        409 => endpoint == 'register' ? 'already-exists' : 'conflict',
        _ => 'invalid-argument',
      });
    }
    if (body == null) throw const ServerFailure('invalid-response');
    return body;
  }

  Future<void> signIn({
    required String username,
    required String password,
    String? name,
  }) async {
    if (_signingIn || _user != null || _deleting || _forgetting) {
      throw const ServerFailure('failed-precondition');
    }
    final handle = username.trim().toLowerCase();
    if (!_validUsername.hasMatch(handle)) {
      throw const ServerFailure('invalid-username');
    }
    if (name != null &&
        (name.trim().isEmpty || name.trim().runes.length > 50)) {
      throw const ServerFailure('invalid-name');
    }
    if (password.runes.length < 12 || password.runes.length > 128) {
      throw const ServerFailure('weak-password');
    }
    _signingIn = true;
    try {
      final result = await _request(
        name == null ? 'login' : 'register',
        data: {
          if (name != null) 'name': name.trim(),
          'username': handle,
          'password': password,
        },
      );
      await _accept(result, handle: handle);
    } finally {
      _signingIn = false;
    }
  }

  Future<void> _accept(ServerJson result, {String? handle}) async {
    final account = DorfUser._read(result['user']);
    final token = _readToken(result['token']);
    if (account.google != (handle == null) ||
        (handle != null && account.username != handle)) {
      unawaited(_revoke(token));
      throw const ServerFailure('invalid-response');
    }
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode({'user': account._encode(), 'token': token}),
      );
    } catch (_) {
      unawaited(_revoke(token));
      throw const ServerFailure('storage');
    }
    _revision++;
    _user = account;
    _token = token;
    notice = null;
    notifyListeners();
  }

  Future<ServerJson> _googleProof({String? deleteBearer}) async {
    final config = await _request('auth/google/config');
    final clientId = config['clientId'];
    if (clientId is! String ||
        clientId.length > 256 ||
        !RegExp(
          r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,196}\.apps\.googleusercontent\.com$',
        ).hasMatch(clientId)) {
      throw const ServerFailure('google-config');
    }
    final challenge = await _request(
      'auth/google/challenge',
      data: {if (deleteBearer != null) 'purpose': 'delete'},
      bearer: deleteBearer,
    );
    final nonce = challenge['nonce'];
    if (nonce is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{22,128}$').hasMatch(nonce)) {
      throw const ServerFailure('invalid-response');
    }
    try {
      final credential = await _google.authenticate(clientId, nonce);
      return {'credential': credential, 'nonce': nonce};
    } on GoogleAccountFailure catch (failure) {
      throw ServerFailure(failure.code);
    } catch (_) {
      throw const ServerFailure('google-failed');
    }
  }

  Future<void> signInWithGoogle() async {
    if (_signingIn || _user != null || _deleting || _forgetting) {
      throw const ServerFailure('failed-precondition');
    }
    _signingIn = true;
    try {
      final proof = await _googleProof();
      final result = await _request('auth/google', data: proof);
      await _accept(result);
    } finally {
      _signingIn = false;
    }
  }

  /// A request is tied to one specific login, including requests queued by
  /// a disposed screen for an account that later signs in again.
  Future<ServerJson> Function(ServerJson) bind(String profile) {
    final revision = _revision;
    return (request) async {
      if (profile != _user?.uid || revision != _revision || _deleting) {
        throw const ServerFailure('unauthenticated');
      }
      return call(request);
    };
  }

  /// No account, contact or location information is needed for product data.
  Future<ServerJson> product(ServerJson data) =>
      _request('product', data: {'barcode': data['barcode']});

  Future<ServerJson> call(ServerJson data) => data['action'] == 'ping'
      ? _request('rescue', data: data)
      : _authorized('rescue', data: data);

  Future<ServerJson> _authorized(String endpoint, {ServerJson? data}) async {
    final revision = _revision, bearer = _token;
    if (bearer == null || (_deleting && endpoint != 'delete')) {
      throw const ServerFailure('unauthenticated');
    }
    try {
      final answer = await _request(endpoint, data: data, bearer: bearer);
      if (revision != _revision) throw const ServerFailure('unauthenticated');
      return answer;
    } on ServerFailure catch (failure) {
      if (revision == _revision &&
          failure.code == 'unauthenticated' &&
          (!_deleting || endpoint == 'delete')) {
        await _forget(failure.message);
      }
      rethrow;
    }
  }

  /// Use the same session as the HTTPS client, never a URL token.
  Future<WebSocket> connectCalls(String profile) async {
    final revision = _revision, token = _token;
    if (token == null || _user?.uid != profile || _deleting) {
      throw const ServerFailure('unauthenticated');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    bool expired = false;
    try {
      final result =
          await WebSocket.connect(
                'wss://$_host/api/calls',
                headers: {
                  'Authorization': 'Bearer $token',
                  'X-Rescue-Client': 'app',
                  'X-Rescue-User': profile,
                },
                compression: CompressionOptions.compressionOff,
                customClient: client,
              )
              .then((socket) async {
                if (expired || revision != _revision || _deleting) {
                  unawaited(socket.close());
                  throw const ServerFailure('unauthenticated');
                }
                return socket;
              })
              .timeout(const Duration(seconds: 12));
      result.pingInterval = const Duration(seconds: 18);
      return result;
    } finally {
      expired = true;
      client.close(force: true);
    }
  }

  Future<void> verify(String profile) async {
    if (profile != _user?.uid) throw const ServerFailure('unauthenticated');
    final revision = _revision;
    final result = await _authorized('session');
    if (revision != _revision) throw const ServerFailure('unauthenticated');
    final verified = DorfUser._read(result['user']);
    if (verified.uid != profile ||
        verified.username != _user?.username ||
        verified.authProvider != _user?.authProvider) {
      await _forget(
        'Das Konto konnte nicht bestätigt werden. Bitte melde dich erneut an.',
      );
      throw const ServerFailure('unauthenticated');
    }
  }

  Future<void> _forget(String? reason) async {
    _forgetting = true;
    final google = _user?.google ?? false;
    _revision++;
    _token = null;
    _user = null;
    notice = reason;
    try {
      await _storage.delete(key: _key);
    } catch (_) {
      try {
        await _storage.write(key: _key, value: '');
      } catch (_) {
        notice =
            'Die lokale Anmeldung konnte nicht entfernt werden. Prüfe den geschützten Speicher.';
      }
    } finally {
      if (google) await _google.clear();
      _forgetting = false;
      notifyListeners();
    }
  }

  Future<void> _revoke(String token) async {
    try {
      await _request('logout', data: {}, bearer: token);
    } catch (_) {
      // Offline logout must still remove this device's credential.
    }
  }

  Future<void> signOut() async {
    final token = _token;
    if (token == null || _deleting) return;
    await _forget(null);
    unawaited(_revoke(token));
  }

  Future<ServerJson> _deleteGoogleAccount() async {
    final token = _token;
    if (token == null) throw const ServerFailure('unauthenticated');
    try {
      final proof = await _googleProof(deleteBearer: token);
      return await _request('delete', data: proof, bearer: token);
    } on ServerFailure catch (failure) {
      if (failure.code == 'permission-denied') {
        throw const ServerFailure('google-account');
      }
      if (failure.code != 'unauthenticated') rethrow;
      // Either the challenge or the session can expire while the credential
      // picker is open. Only a separate 401 for this bearer ends the session.
      try {
        await _request('session', bearer: token);
      } on ServerFailure catch (check) {
        if (check.code == 'unauthenticated') await _forget(check.message);
        rethrow;
      }
      throw const ServerFailure('google-invalid');
    }
  }

  Future<void> deleteAccount(
    String password,
    Future<void> Function() eraseLocal,
  ) async {
    if (_deleting || _user == null) {
      throw const ServerFailure('unauthenticated');
    }
    _deleting = true;
    try {
      final result = _user!.google
          ? await _deleteGoogleAccount()
          : await _authorized('delete', data: {'password': password});
      if (result['ok'] != true) throw const ServerFailure('invalid-response');
      String? message;
      try {
        await eraseLocal();
      } catch (_) {
        message =
            'Konto gelöscht. Lokale Daten konnten nicht vollständig entfernt werden.';
      } finally {
        await _forget(message);
      }
    } finally {
      _deleting = false;
    }
  }
}
