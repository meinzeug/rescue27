import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'capture.dart';

/// 40 ms of 8 kHz mono PCM per independently decodable, 164-byte IMA block.
final class CallAudio extends CallCapture {
  CallAudio() : super(const MethodChannel('org.rescue27.app/call_audio'));

  static const sampleRate = 8000;
  static const frameSamples = 320;
  static const frameBytes = 164;
  static const frameDuration = Duration(milliseconds: 40);
  int _outstanding = 0;
  bool _muted = false;

  @override
  Uint8List? packet(Uint8List bytes) =>
      !_muted && bytes.length == 2 * frameSamples
      ? CallCodec.encode(bytes)
      : null;

  Future<void> mute(bool enabled) async {
    // Mute before crossing the platform channel and only unmute when Android
    // has discarded any captured samples from the muted interval.
    if (enabled) _muted = true;
    await send('mute', {'enabled': enabled});
    _muted = enabled;
  }

  Future<void> speaker(bool enabled) => send('speaker', {'enabled': enabled});

  Future<void> play(Uint8List frame) async {
    if (_outstanding >= 3 || !CallCodec.valid(frame)) return;
    _outstanding++;
    try {
      await send('play', {'bytes': CallCodec.decode(frame)});
    } finally {
      _outstanding--;
    }
  }

  @override
  Future<void> stop() {
    _muted = false;
    return super.stop();
  }
}

/// IMA ADPCM, low nibble first. Each packet contains its own initial signed
/// 16-bit LE predictor, step index, reserved zero and 319 sample codes. The
/// unused high nibble is zero. No state leaks across packet loss or calls.
abstract final class CallCodec {
  static const _steps = [
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    16,
    17,
    19,
    21,
    23,
    25,
    28,
    31,
    34,
    37,
    41,
    45,
    50,
    55,
    60,
    66,
    73,
    80,
    88,
    97,
    107,
    118,
    130,
    143,
    157,
    173,
    190,
    209,
    230,
    253,
    279,
    307,
    337,
    371,
    408,
    449,
    494,
    544,
    598,
    658,
    724,
    796,
    876,
    963,
    1060,
    1166,
    1282,
    1411,
    1552,
    1707,
    1878,
    2066,
    2272,
    2499,
    2749,
    3024,
    3327,
    3660,
    4026,
    4428,
    4871,
    5358,
    5894,
    6484,
    7132,
    7845,
    8630,
    9493,
    10442,
    11487,
    12635,
    13899,
    15289,
    16818,
    18500,
    20350,
    22385,
    24623,
    27086,
    29794,
    32767,
  ];
  static const _change = [-1, -1, -1, -1, 2, 4, 6, 8];

  static bool valid(Uint8List block) =>
      block.length == CallAudio.frameBytes &&
      block[2] < _steps.length &&
      block[3] == 0 &&
      block.last < 16;

  static int _predict(int value, int code, int step) {
    var diff = step >> 3;
    if (code & 4 != 0) diff += step;
    if (code & 2 != 0) diff += step >> 1;
    if (code & 1 != 0) diff += step >> 2;
    return (value + (code & 8 == 0 ? diff : -diff)).clamp(-32768, 32767);
  }

  static Uint8List encode(Uint8List pcm) {
    if (pcm.length != CallAudio.frameSamples * 2) {
      throw const FormatException('Ungültige PCM-Länge.');
    }
    final samples = ByteData.sublistView(pcm);
    int read(int i) => samples.getInt16(2 * i, Endian.little);
    var value = read(0);
    // Seed from the local onset, avoiding the slow ramp of index zero after
    // a lost packet while retaining a lossless zero block for silence.
    var index = 0;
    final onset = (read(1) - value).abs() * 2 ~/ 3;
    while (index < 88 && _steps[index] < onset) {
      index++;
    }
    final output = Uint8List(CallAudio.frameBytes);
    ByteData.sublistView(output).setInt16(0, value, Endian.little);
    output[2] = index;
    for (var i = 1; i < CallAudio.frameSamples; i++) {
      final step = _steps[index];
      final delta = read(i) - value;
      var code = delta < 0 ? 8 : 0;
      var rest = delta.abs();
      for (var bit = 0; bit < 3; bit++) {
        final part = step >> bit;
        if (rest >= part) {
          code |= 4 >> bit;
          rest -= part;
        }
      }
      value = _predict(value, code, step);
      index = (index + _change[code & 7]).clamp(0, 88);
      output[4 + ((i - 1) >> 1)] |= i.isOdd ? code : code << 4;
    }
    return output;
  }

  static Uint8List decode(Uint8List frame) {
    if (!valid(frame)) throw const FormatException('Ungültiger Audioblock.');
    final output = Uint8List(CallAudio.frameSamples * 2);
    final pcm = ByteData.sublistView(output);
    var value = ByteData.sublistView(frame).getInt16(0, Endian.little);
    var index = frame[2];
    pcm.setInt16(0, value, Endian.little);
    for (var i = 1; i < CallAudio.frameSamples; i++) {
      final packed = frame[4 + ((i - 1) >> 1)];
      final code = i.isOdd ? packed & 15 : packed >> 4;
      value = _predict(value, code, _steps[index]);
      index = (index + _change[code & 7]).clamp(0, 88);
      pcm.setInt16(2 * i, value, Endian.little);
    }
    return output;
  }
}
