import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'mesh/mesh.dart';

/// An optional IP leg for consenting carriers. Connectivity comes from the
/// phone's active Internet route (satellite router, Wi-Fi, Ethernet or cellular).
/// No account credentials or contacts are forwarded to neighbouring devices.
class InternetBridge {
  InternetBridge(this.profile, this.mesh, this.call);
  final MeshService mesh;
  final String profile;
  final Future<MeshMap> Function(MeshMap) call;
  static const store = FlutterSecureStorage();
  String get key => 'r27.gateway.1.$profile';
  bool enabled = false, closed = false;
  final _uploaded = <String>{};
  final _cursors = <String, String>{};
  int _offset = 0;
  DateTime? lastSuccess;
  bool get offering =>
      !closed &&
      enabled &&
      mesh.relay &&
      mesh.networkEnabled &&
      !mesh.atReserve;
  Future<void> read() async {
    enabled = await store.read(key: key) == 'yes';
  }

  Future<void> enable(bool setting) async {
    enabled = setting;
    if (!setting) mesh.bridgeLookup = null;
    await store.write(key: key, value: setting ? 'yes' : 'no');
  }

  void close() {
    closed = true;
    mesh.bridgeLookup = null;
  }

  Future<void> erase() async {
    close();
    await store.delete(key: key);
  }

  Future<List<MeshMap>> _fetch(List<String> buckets) async {
    if (closed || buckets.isEmpty) return [];
    final scope = buckets.join('.');
    final page = await call({
      'action': 'bridgePull',
      'buckets': buckets,
      if (_cursors.containsKey(scope)) 'cursor': _cursors[scope],
    });
    if (_cursors.length >= 128) _cursors.clear();
    if (page['cursor'] is String) {
      _cursors[scope] = page['cursor'];
    } else {
      _cursors.remove(scope);
    }
    final result = <MeshMap>[];
    for (final item in (page['items'] as List).take(25)) {
      try {
        final p = jsonDecode(item['parcel']) as MeshMap;
        if (p['id'] == item['id'] &&
            buckets.contains(p['bucket']) &&
            p['expires'] == item['expires']) {
          result.add(p);
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }

  /// Process at most one page per poll. A failing gateway cannot stall local
  /// delivery, add a friend, or manufacture a delivery confirmation.
  Future<void> sync() async {
    if (closed || !mesh.networkEnabled || mesh.atReserve) {
      mesh.bridgeLookup = null;
      return;
    }
    mesh.bridgeLookup = offering
        ? (codes) async => offering ? await _fetch(codes) : <MeshMap>[]
        : null;
    try {
      if (offering) {
        final bag = mesh.bridgeParcels;
        _uploaded.retainAll(bag.map((e) => e['id'] as String));
        for (final parcel
            in bag.where((e) => !_uploaded.contains(e['id'])).take(8)) {
          if (!offering) break;
          final result = await call({
            'action': 'bridgePut',
            'id': parcel['id'],
            'expires': parcel['expires'],
            'bucket': parcel['bucket'],
            'parcel': jsonEncode(parcel),
          });
          if (result['ok'] == true) _uploaded.add(parcel['id']);
        }
      }
      if (closed) return;
      final codes = mesh.bridgeBuckets;
      if (codes.isNotEmpty) {
        if (_offset >= codes.length) _offset = 0;
        final chunk = codes.skip(_offset).take(25).toList();
        _offset += chunk.length;
        for (final p in await _fetch(chunk)) {
          if (closed) return;
          await mesh.fromBridge(p);
        }
      }
      lastSuccess = DateTime.now();
    } catch (_) {
      mesh.bridgeLookup = null;
    }
  }
}
