import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../mesh/mesh.dart';

/// Authenticated, pairwise delivery only. The mesh layer separately encrypts
/// each fragment. Never route a household snapshot to couriers or to mail.
class FamilyTransfer {
  FamilyTransfer(this.mesh, this.receive, {this.paused}) {
    _sub = mesh.liveFrames.listen(_input);
    mesh.addListener(_connectionsChanged);
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => pump());
  }
  final MeshService mesh;
  final bool Function()? paused;
  final bool Function(String peer, MeshMap data) receive;
  late final StreamSubscription<MeshLiveFrame> _sub;
  late final Timer _timer;
  final _pending = <String, ({String peer, Uint8List bytes, String digest})>{};
  final _received =
      <String, ({int length, int offset, Uint8List bytes, String digest})>{};
  final _acked = <String, String>{};
  Set<String> _connected = {};
  bool _sending = false, _closed = false;
  static const _header = 24, _limit = 65535;
  static String _digest(Uint8List bytes) =>
      base64Url.encode(sha256.convert(bytes).bytes.sublist(0, 16));

  Set<String> _connectedPeers() => {
    for (final item in _pending.values)
      if (mesh.canSendLive(item.peer)) item.peer,
  };

  // An acknowledgement belongs to one direct connection. A disconnect
  // shorter than the retry timer must still invalidate it, even during calls.
  void _connectionsChanged() {
    if (_closed) return;
    _received.removeWhere((peer, _) => !mesh.canSendLive(peer));
    final next = _connectedPeers();
    _acked.removeWhere((key, _) => !next.contains(_pending[key]?.peer));
    final added = next.difference(_connected).isNotEmpty;
    _connected = next;
    if (added) unawaited(pump());
  }

  void set(Map<String, ({String peer, MeshMap data})> packets) {
    if (_closed) return;
    _pending.removeWhere((k, _) => !packets.containsKey(k));
    for (final e in packets.entries) {
      final bytes = utf8.encode(jsonEncode(e.value.data));
      if (bytes.length > _limit) {
        _pending.remove(e.key);
        continue;
      }
      final old = _pending[e.key], digest = _digest(bytes);
      if (old?.peer != e.value.peer || old?.digest != digest) {
        _acked.remove(e.key);
      }
      _pending[e.key] = (peer: e.value.peer, bytes: bytes, digest: digest);
    }
    _acked.removeWhere((k, _) => !_pending.containsKey(k));
    _connected = _connectedPeers();
    unawaited(pump());
  }

  Future<void> pump() async {
    if (_closed || _sending || paused?.call() == true) return;
    _sending = true;
    var changed = false;
    try {
      for (final key in _pending.keys.toList()) {
        final item = _pending[key];
        if (_closed || item == null) continue;
        if (!mesh.canSendLive(item.peer)) {
          _acked.remove(key);
          _received.remove(item.peer);
          continue;
        }
        if (_acked[key] == item.digest) continue;
        final bytes = item.bytes;
        for (var i = 0; i < bytes.length; i += 850) {
          if (_closed || paused?.call() == true) break;
          final current = _pending[key];
          if (current?.peer != item.peer || current?.digest != item.digest) {
            changed = true;
            break;
          }
          final n = min(850, bytes.length - i);
          final block = Uint8List(_header + n)
            ..setAll(0, [0xf7, 0x27, 1, 1])
            ..setAll(4, base64Url.decode(item.digest))
            ..setRange(_header, _header + n, bytes, i);
          ByteData.sublistView(block)
            ..setUint16(20, bytes.length)
            ..setUint16(22, i);
          if (!mesh.sendLive(item.peer, block, signal: true)) break;
          if (i + n < bytes.length) {
            await Future<void>.delayed(
              Duration(
                milliseconds: mesh.liveTransport(item.peer) == 'WLAN'
                    ? 35
                    : 480,
              ),
            );
          }
        }
      }
    } finally {
      _sending = false;
      if (changed) unawaited(pump());
    }
  }

  void _input(MeshLiveFrame f) {
    final b = f.bytes;
    if (_closed ||
        !f.signal ||
        b.length < _header ||
        b[0] != 0xf7 ||
        b[1] != 0x27 ||
        b[2] != 1) {
      return;
    }
    final id = base64Url.encode(b.sublist(4, 20));
    if (b[3] == 2) {
      for (final e in _pending.entries) {
        if (e.value.peer == f.peerId && e.value.digest == id) {
          _acked[e.key] = id;
        }
      }
      return;
    }
    if (b[3] != 1 || b.length <= _header) return;
    final metadata = ByteData.sublistView(b);
    final len = metadata.getUint16(20), pos = metadata.getUint16(22);
    if (pos + b.length - _header > len) return;
    if (pos == 0) {
      _received[f.peerId] = (
        length: len,
        offset: 0,
        bytes: Uint8List(len),
        digest: id,
      );
    }
    final info = _received[f.peerId];
    if (info == null ||
        info.length != len ||
        info.digest != id ||
        info.offset != pos) {
      return;
    }
    info.bytes.setAll(pos, Uint8List.sublistView(b, _header));
    final end = pos + b.length - _header;
    if (end < len) {
      _received[f.peerId] = (
        length: len,
        offset: end,
        bytes: info.bytes,
        digest: id,
      );
      return;
    }
    _received.remove(f.peerId);
    if (_digest(info.bytes) != id) return;
    try {
      if (!receive(f.peerId, jsonDecode(utf8.decode(info.bytes)) as MeshMap)) {
        return;
      }
      final ack = Uint8List.fromList(b.sublist(0, _header))..[3] = 2;
      mesh.sendLive(f.peerId, ack, signal: true);
    } catch (_) {
      /* Reject malformed household packets without disrupting calls. */
    }
  }

  void dispose() {
    _closed = true;
    mesh.removeListener(_connectionsChanged);
    _timer.cancel();
    unawaited(_sub.cancel());
    _pending.clear();
    _received.clear();
    _acked.clear();
    _connected.clear();
  }
}
