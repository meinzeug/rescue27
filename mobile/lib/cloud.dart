import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'mesh/mesh.dart';
import 'bridge.dart';
import 'server.dart';
export 'server.dart' show dorf, dorfServer, DorfUser, ServerFailure;

typedef JsonMap = Map<String, dynamic>;
typedef Gateway = Future<JsonMap> Function(JsonMap request);
const vault = FlutterSecureStorage();
const demo = bool.fromEnvironment('DEMO');
const localBackend = bool.fromEnvironment('LOCAL_BACKEND');
String get _authHost => const String.fromEnvironment('EMULATOR_HOST').isNotEmpty
    ? const String.fromEnvironment('EMULATOR_HOST')
    : Platform.isAndroid
    ? '10.0.2.2'
    : '127.0.0.1';

Future<void> initializeCloud({FirebaseOptions? options}) async {
  if (dorf) {
    if (demo || localBackend) {
      throw StateError('Getrennte Servervarianten erforderlich');
    }
    await dorfServer.restore();
    return;
  }
  if (demo) return;
  if (localBackend) {
    await Firebase.initializeApp(
      options: FirebaseOptions(
        projectId: 'demo-rescue27',
        appId: Platform.isIOS
            ? '1:123456789:ios:1234567890abcdef'
            : '1:123456789:android:1234567890abcdef',
        apiKey: 'demo-rescue27-only',
        messagingSenderId: '123456789',
      ),
    );
    await FirebaseAuth.instance.useAuthEmulator(_authHost, 9099);
    functions.useFunctionsEmulator(_authHost, 5001);
  } else {
    if (options == null) throw StateError('Firebase-Konfiguration fehlt');
    await Firebase.initializeApp(options: options);
  }
}

FirebaseFunctions get functions =>
    FirebaseFunctions.instanceFor(region: 'europe-west3');
Future<JsonMap> callCloud(JsonMap request) async {
  if (dorf) return _serverCall(dorfServer.call, request);
  final res = await functions
      .httpsCallable(
        'rescue',
        options: HttpsCallableOptions(
          timeout: Duration(seconds: request['action'] == 'ping' ? 5 : 30),
        ),
      )
      .call(request);
  return jsonDecode(jsonEncode(res.data)) as JsonMap;
}

Gateway gatewayFor(String profile) {
  if (!dorf) return callCloud;
  final bound = dorfServer.bind(profile);
  return (request) => _serverCall(bound, request);
}

// Keep the error contract used by lending and team repositories. Constructing
// the exception is local and does not initialize or contact Firebase.
Future<JsonMap> _serverCall(Gateway send, JsonMap request) async {
  try {
    return await send(request);
  } on ServerFailure catch (e) {
    final retry = const {
      'invalid-response',
      'resource-exhausted',
      'too-many-requests',
    }.contains(e.code);
    throw FirebaseFunctionsException(
      code: retry ? 'unavailable' : e.code,
      message: e.message,
    );
  }
}

Future<bool> probe(Gateway gateway) async {
  try {
    return (await gateway({
          'action': 'ping',
        }).timeout(const Duration(seconds: 6)))['ok'] ==
        true;
  } on FirebaseFunctionsException catch (e) {
    return {'unauthenticated', 'permission-denied'}.contains(e.code);
  } on FirebaseAuthException catch (e) {
    return {
      'invalid-user-token',
      'user-token-expired',
      'user-disabled',
    }.contains(e.code);
  } catch (_) {
    return false;
  }
}

/// The service can carry opaque packets but cannot issue a delivery receipt.
/// A key belongs to a mutually confirmed village contact. Reconcile withdrawals
/// before sending mail and never import a key as an extra lending friendship.
class Mailbox {
  Mailbox(this.profile, this.mesh, this.gateway);
  final MeshService mesh;
  late final bridge = InternetBridge(profile, mesh, gateway);
  final Gateway gateway;
  final String profile;
  final owners = <String, String>{};
  final sent = <String>{};
  List<JsonMap> friends = [];
  bool _registered = false, closed = false;
  String? warning;
  Future<void>? _running;
  String get key => 'r27.mail.1.$profile';
  Future<void> read() async {
    await bridge.read();
    final raw = await vault.read(key: key);
    if (raw != null) owners.addAll(Map<String, String>.from(jsonDecode(raw)));
  }

  Future<void> erase() async {
    closed = true;
    await bridge.erase();
    await _running;
    await vault.delete(key: key);
  }

  Future<void> sync() => _running ??= _sync().whenComplete(() {
    _running = null;
  });
  Future<void> _sync() async {
    if (closed) return;
    try {
      if (!_registered) {
        await gateway({'action': 'profile'});
        if (closed) return;
        await gateway({
          'action': 'registerKey',
          'keyId': mesh.id,
          'card': mesh.publicCard,
        });
        _registered = true;
      }
      final data = await gateway({'action': 'friends'});
      if (closed) return;
      friends = (data['friends'] as List).cast<JsonMap>();
      final mutual = friends
          .where((f) => f['mutual'] == true)
          .map((f) => f['uid'] as String)
          .toSet();
      Future<void> remove(String id) async {
        owners.remove(id);
        await mesh.forget(id);
      }

      for (final id in owners.keys.toList()) {
        if (!mutual.contains(owners[id])) await remove(id);
      }
      for (final uid in mutual) {
        final keys =
            (await gateway({'action': 'keys', 'uid': uid}))['keys'] as List;
        if (closed) return;
        final valid = <String>{};
        for (final k in keys) {
          final card = k['card'] as String;
          String id;
          try {
            id = mesh.cardId(card);
          } catch (_) {
            continue;
          }
          if (id != k['keyId'] ||
              id == mesh.id ||
              owners[id] != null && owners[id] != uid) {
            continue;
          }
          valid.add(id);
          if (!mesh.peers.any((p) => p.id == id)) await mesh.trustCard(card);
          owners[id] = uid;
        }
        for (final id
            in owners.keys
                .where((id) => owners[id] == uid && !valid.contains(id))
                .toList()) {
          await remove(id);
        }
      }
      await vault.write(key: key, value: jsonEncode(owners));
      if (!closed) await bridge.sync();
      if (closed || mutual.isEmpty) {
        warning = null;
        return;
      }
      final incoming =
          (await gateway({'action': 'mailPull', 'keyId': mesh.id}))['items']
              as List;
      for (final item in incoming) {
        if (closed) return;
        JsonMap packet;
        try {
          packet = jsonDecode(item['envelope']);
        } catch (_) {
          continue;
        }
        if (packet['to'] != mesh.id ||
            owners[packet['from']] != item['uid'] ||
            packet['id'] != item['id']) {
          continue;
        }
        if (await mesh.receivePacket(packet)) {
          await gateway({
            'action': 'mailDelete',
            'id': item['id'],
            'uid': item['uid'],
          });
        }
      }
      final out = mesh.pendingCloudPackets
        ..sort((a, b) => (a['priority'] as int).compareTo(b['priority']));
      sent.retainAll(out.map((p) => p['id'] as String));
      for (final p
          in out
              .where(
                (p) => !sent.contains(p['id']) && owners.containsKey(p['to']),
              )
              .take(20)) {
        if (closed) return;
        await gateway({
          'action': 'mailSend',
          'uid': owners[p['to']],
          'id': p['id'],
          'envelope': jsonEncode(p),
          'expires': p['expires'],
        });
        sent.add(p['id']);
        await mesh.markSent(p['id']);
      }
      warning = null;
    } catch (_) {
      warning = 'Dorf-Abgleich ausstehend';
    }
  }

  Future<bool> toggle(String uid, bool enabled) async {
    try {
      await _running;
      await gateway({'action': 'village', 'uid': uid, 'enabled': enabled});
      await sync();
      return warning == null;
    } catch (_) {
      return false;
    }
  }
}
