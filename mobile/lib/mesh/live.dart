part of 'mesh.dart';

/// The ID comes exclusively from the mutually authenticated direct link.
/// Signalling is confidential in transit. Media is additionally encrypted
/// with the calling protocol's per-call keys before entering this channel.
final class MeshLiveFrame {
  const MeshLiveFrame._(this.peerId, this.bytes, this.signal);
  final String peerId;
  final Uint8List bytes;
  final bool signal;
}

const _voiceLimit = 210;
const _signalLimit = 1024;
const _pictureLimit = 34 * 1024;
const _pictureChunk = 8192;
const _liveOverhead = 16 + 5; // SecretBox tag, record type, receive credit.
const _credit = 0, _signalling = 1, _voice = 2, _picture = 3;

class _LiveItem {
  _LiveItem(Uint8List data) : bytes = Uint8List.fromList(data);
  final Uint8List bytes;
  final age = Stopwatch()..start();
  int offset = 0;
}

/// A separate, volatile substream on a reliable ordered link. No call data
/// enters the signed-event protocol, relay bags, bridge or persistent storage.
/// The native BLE write callback only confirms acceptance by the platform.
/// Cumulative credit from the actual peer also bounds the native backlog.
class _LiveLink {
  _LiveLink(this.link);
  final _Link link;
  MeshService get mesh => link.mesh;
  int get rank => link.key.startsWith('ble:a:')
      ? 1
      : link.key.startsWith('ble:')
      ? 2
      : 0;
  String get transport => const ['WLAN', 'Wi-Fi Aware', 'Bluetooth'][rank];
  int get maxRecord =>
      _liveOverhead + (rank == 0 ? _pictureChunk + 4 : _signalLimit);
  bool get negotiated => _outgoing != null;
  bool get ready =>
      negotiated &&
      (link.radio.active || link.loopback) &&
      !link.closed &&
      link.confirmed &&
      !link.anonymous &&
      !mesh._closed &&
      !link.radio._suspended &&
      !link.radio.reserveReached &&
      mesh._now - link.last < 75000 &&
      mesh._contact(link.peer!) != null;

  nacl.SecretBox? _incoming, _outgoing;
  int _tx = 0, _rx = 0, _peerCredit = 0;
  final _unacknowledged = <int>[];
  final _controls = <_LiveItem>[];
  final _audio = <_LiveItem>[];
  _LiveItem? _current, _latest;
  Uint8List? _assembly;
  int _assembled = 0;
  bool _scheduled = false, _ackDue = false;
  Timer? _timer;
  final _window = Stopwatch()..start();
  int _records = 0;

  // Separate keys per direction and per connection. The two fresh random
  // challenges and both verified identities are bound into each key. Both
  // ends increment the implicit nonce only for records on the ordered wire.
  void authenticate() {
    _check(!link.anonymous && link.confirmed && _outgoing == null);
    final peer = link.peer!;
    nacl.SecretBox derive(String from, String to, String a, String b) =>
        nacl.SecretBox(link._mac(peer, [_netDomain, 'live-1', from, to, a, b]));
    _outgoing = derive(mesh.id, peer, link.challenge, link.remote!);
    _incoming = derive(peer, mesh.id, link.remote!, link.challenge);
  }

  Uint8List _nonce(int index) {
    _check(index > 0 && index <= 0xffffffff);
    final nonce = Uint8List(24);
    ByteData.sublistView(nonce).setUint32(20, index);
    return nonce;
  }

  bool enqueue(Uint8List data, bool signal) {
    if (!ready || data.isEmpty) return false;
    if (signal) {
      if (data.length > _signalLimit || _controls.length >= 4) return false;
      _controls.add(_LiveItem(data));
    } else if (data.length <= _voiceLimit) {
      if (_audio.length >= 3) _audio.removeAt(0);
      _audio.add(_LiveItem(data));
    } else {
      if (rank != 0 || data.length > _pictureLimit) return false;
      // Finish the current picture, but only keep the newest one after it.
      _latest = _LiveItem(data);
    }
    _schedule();
    return true;
  }

  // Controls have two reserved slots, voice has one. Video never fills the
  // window on its own. At most one future is appended to the shared writer.
  bool get _pending =>
      _ackDue ||
      (_controls.isNotEmpty && _unacknowledged.length < 5) ||
      (_audio.isNotEmpty && _unacknowledged.length < 3) ||
      ((_current != null || _latest != null) && _unacknowledged.length < 2);

  void _schedule() {
    if (_scheduled || !ready || !_pending) return;
    _scheduled = true;
    link._out = link._out.then((_) async {
      try {
        if (!ready) return;
        final data = _next();
        if (data != null) await link.send(data);
      } catch (_) {
        link.close();
      } finally {
        _scheduled = false;
        _schedule();
      }
    });
  }

  Uint8List? _next() {
    _controls.removeWhere((item) => item.age.elapsedMilliseconds > 3000);
    _audio.removeWhere((item) => item.age.elapsedMilliseconds > 160);
    final count = _unacknowledged.length;
    if (_controls.isNotEmpty && count < 5) {
      return _encode(_signalling, _controls.removeAt(0).bytes);
    }
    if (_audio.isNotEmpty && count < 3) {
      return _encode(_voice, _audio.removeAt(0).bytes);
    }
    if (count < 2) {
      if ((_current?.age.elapsedMilliseconds ?? 0) > 400) _current = null;
      if (_current == null) {
        _current = _latest;
        _latest = null;
      }
      final image = _current;
      if (image != null && image.age.elapsedMilliseconds <= 400) {
        final start = image.offset;
        final end = min(start + _pictureChunk, image.bytes.length);
        final data = Uint8List(4 + end - start);
        ByteData.sublistView(data)
          ..setUint16(0, image.bytes.length)
          ..setUint16(2, start);
        data.setRange(4, data.length, image.bytes, start);
        image.offset = end;
        if (end == image.bytes.length) _current = null;
        return _encode(_picture, data);
      }
      _current = null;
    }
    if (_ackDue) return _encode(_credit, Uint8List(0));
    return null;
  }

  Uint8List _encode(int type, Uint8List bytes) {
    final plain = Uint8List(5 + bytes.length);
    plain[0] = type;
    ByteData.sublistView(plain).setUint32(1, _rx);
    plain.setRange(5, plain.length, bytes);
    final ciphertext = _outgoing!
        .encrypt(plain, nonce: _nonce(++_tx))
        .cipherText;
    final wire = Uint8List(3 + ciphertext.length);
    ByteData.sublistView(wire).setUint16(1, ciphertext.length);
    wire.setRange(3, wire.length, ciphertext);
    if (type != _credit) _unacknowledged.add(_tx);
    _timer?.cancel();
    _timer = null;
    _ackDue = false;
    return wire;
  }

  void read(Uint8List ciphertext) {
    _check(ready);
    if (_window.elapsedMilliseconds >= 1000) {
      _window.reset();
      _records = 0;
    }
    _check(++_records <= 256);
    final data = _incoming!.decrypt(
      nacl.EncryptedMessage(nonce: _nonce(++_rx), cipherText: ciphertext),
    );
    final type = data[0];
    final credit = ByteData.sublistView(data).getUint32(1);
    _check(credit >= _peerCredit && credit <= _tx);
    _peerCredit = credit;
    _unacknowledged.removeWhere((n) => n <= credit);
    final bytes = Uint8List.sublistView(data, 5);
    switch (type) {
      case _credit:
        _check(bytes.isEmpty);
      case _signalling:
      case _voice:
        _check(
          bytes.isNotEmpty &&
              bytes.length <= (type == _voice ? _voiceLimit : _signalLimit),
        );
        _emit(bytes, type == _signalling);
      case _picture:
        _fragment(bytes);
      default:
        throw const FormatException('Unbekannter Direktkanal.');
    }
    link._touch();
    if (type == _signalling || type == _picture) {
      _ackDue = true;
    } else if (type == _voice) {
      // Piggyback on return speech or acknowledge a one-way stream.
      _timer ??= Timer(const Duration(milliseconds: 45), () {
        _ackDue = true;
        _schedule();
      });
    }
    _schedule();
  }

  void _fragment(Uint8List data) {
    _check(rank == 0 && data.length > 4 && data.length <= _pictureChunk + 4);
    final fields = ByteData.sublistView(data);
    final total = fields.getUint16(0), offset = fields.getUint16(2);
    _check(
      total > _voiceLimit &&
          total <= _pictureLimit &&
          offset + data.length - 4 <= total,
    );
    if (offset == 0) {
      _assembly = Uint8List(total);
      _assembled = 0;
    }
    _check(_assembly?.length == total && _assembled == offset);
    _assembled += data.length - 4;
    _assembly!.setRange(offset, _assembled, data, 4);
    if (_assembled == total) {
      _emit(_assembly!, false);
      _assembly = null;
      _assembled = 0;
    }
  }

  void _emit(Uint8List data, bool signal) {
    if (mesh._liveFrames.hasListener) {
      mesh._liveFrames.add(
        MeshLiveFrame._(link.peer!, data.asUnmodifiableView(), signal),
      );
    }
  }

  void close() {
    _timer?.cancel();
    _outgoing = _incoming = null;
    _controls.clear();
    _audio.clear();
    _unacknowledged.clear();
    _current = _latest = null;
    _assembly = null;
  }
}
