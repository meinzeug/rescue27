import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:pinenacl/x25519.dart' as nacl;

String _b(List<int> data) => base64Url.encode(data).replaceAll('=', '');
String newCallId() => _b(nacl.PineNaClUtils.randombytes(16));
bool validCallId(Object? id) =>
    id is String && RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(id);

enum MediaKind { sound, picture, alive, cameraOff }

/// One fresh key pair per call. The online signalling service authenticates
/// accounts. Compare the verification code over an independent channel when
/// server impersonation matters. The direct link is already peer authenticated.
class CallKeys {
  final _private = nacl.PrivateKey.generate();
  late final public = _b(_private.publicKey);
  static final _lowOrder = nacl.Box(
    myPrivateKey: nacl.PrivateKey.generate(),
    theirPublicKey: nacl.PublicKey(Uint8List(32)),
  ).key;
  CallCipher connect({
    required String peerKey,
    required String callId,
    required bool caller,
    required bool video,
  }) {
    if (peerKey.length != 43 || public == peerKey || !validCallId(callId)) {
      throw const FormatException('Telefonieschlüssel');
    }
    final peer = base64Url.decode(base64Url.normalize(peerKey));
    if (peer.length != 32 || _b(peer) != peerKey) {
      throw const FormatException('Telefonieschlüssel');
    }
    final shared = nacl.Box(
      myPrivateKey: _private,
      theirPublicKey: nacl.PublicKey(peer),
    ).key;
    var different = 0;
    for (var i = 0; i < 32; i++) {
      different |= shared[i] ^ _lowOrder[i];
    }
    if (different == 0) throw const FormatException('Telefonieschlüssel');
    final transcript = [
      'rescue27-call-v1',
      callId,
      caller ? public : peerKey,
      caller ? peerKey : public,
      video,
    ];
    Uint8List material(String scope) => Uint8List.fromList(
      Hmac(
        sha256,
        shared,
      ).convert(utf8.encode(jsonEncode([...transcript, scope]))).bytes,
    );
    final digits =
        (ByteData.sublistView(material('compare')).getUint32(0) % 100000000)
            .toString()
            .padLeft(8, '0');
    return CallCipher._(
      nacl.SecretBox(material(caller ? 'out' : 'in')),
      nacl.SecretBox(material(caller ? 'in' : 'out')),
      '${digits.substring(0, 4)} ${digits.substring(4)}',
      video,
    );
  }
}

class CallCipher {
  CallCipher._(this._out, this._in, this.code, this.video);
  final nacl.SecretBox _out, _in;
  final String code;
  final bool video;
  int _next = 0;
  final _last = <MediaKind, int>{};
  Uint8List seal(MediaKind kind, [Uint8List? bytes]) {
    final nonce = Uint8List(24);
    ByteData.sublistView(nonce).setUint64(16, ++_next);
    final payload = Uint8List(1 + (bytes?.length ?? 0))..[0] = kind.index;
    if (bytes != null) payload.setAll(1, bytes);
    return _out.encrypt(payload, nonce: nonce).asTypedList;
  }

  ({MediaKind kind, Uint8List data})? open(Uint8List wire) {
    if (wire.length < 41 ||
        wire.length > 32809 ||
        (!video && wire.length > 205)) {
      return null;
    }
    try {
      final clear = _in.decrypt(nacl.EncryptedMessage.fromList(wire));
      if (clear.isEmpty || clear.first >= MediaKind.values.length) return null;
      final kind = MediaKind.values[clear.first];
      final seq = ByteData.sublistView(wire).getUint64(16);
      final group = kind == MediaKind.cameraOff ? MediaKind.picture : kind;
      if (seq <= (_last[group] ?? 0)) return null;
      final data = Uint8List.sublistView(clear, 1);
      if (switch (kind) {
        MediaKind.sound => data.length != 164,
        MediaKind.picture => !video || !smallJpeg(data),
        MediaKind.cameraOff => !video || data.isNotEmpty,
        MediaKind.alive => data.isNotEmpty,
      }) {
        return null;
      }
      _last[group] = seq;
      return (kind: kind, data: data);
    } catch (_) {
      return null;
    }
  }
}

/// Allow only small baseline JPEGs with bounded decoded dimensions. Reject
/// unusual headers and progressive images before passing data to the UI.
bool smallJpeg(Uint8List b) {
  if (b.length < 180 ||
      b.length > 32768 ||
      b[0] != 255 ||
      b[1] != 216 ||
      b[b.length - 2] != 255 ||
      b.last != 217) {
    return false;
  }
  final view = ByteData.sublistView(b);
  var i = 2, found = false;
  while (i + 4 < b.length) {
    if (b[i++] != 255) return false;
    final type = b[i++];
    final n = view.getUint16(i);
    if (n < 2 || i + n > b.length) return false;
    if (type == 0xda) return found;
    if (type == 0xc0) {
      if (found || n < 8 || b[i + 2] != 8) return false;
      final h = view.getUint16(i + 3), w = view.getUint16(i + 5);
      if (h < 1 || w < 1 || h > 640 || w > 640 || h * w > 640 * 480) {
        return false;
      }
      found = true;
    } else if (!(type >= 0xe0 && type <= 0xef ||
        [0xdb, 0xc4, 0xdd, 0xfe].contains(type))) {
      return false;
    }
    i += n;
  }
  return false;
}
