import 'dart:async';
import 'dart:math';
import 'dart:typed_data' show Endian;

import 'package:app/calls/audio.dart';
import 'package:app/calls/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _pcm(int Function(int) sample) {
  final bytes = Uint8List(CallAudio.frameSamples * 2);
  final view = ByteData.sublistView(bytes);
  for (var i = 0; i < CallAudio.frameSamples; i++) {
    view.setInt16(2 * i, sample(i), Endian.little);
  }
  return bytes;
}

int _value(Uint8List bytes, int i) =>
    ByteData.sublistView(bytes).getInt16(2 * i, Endian.little);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const audio = MethodChannel('org.rescue27.app/call_audio');
  const camera = MethodChannel('org.rescue27.app/call_camera');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final events = <MethodCall>[];
  final ids = <String, int>{};

  Future<void> event(
    MethodChannel channel,
    String name,
    Map<String, Object> args,
  ) async {
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall(name, {'session': ids[channel.name], ...args}),
      ),
      null,
    );
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() {
    events.clear();
    ids.clear();
    for (final channel in [audio, camera]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        events.add(call);
        if (call.method == 'start') {
          ids[channel.name] = call.arguments['session'] as int;
        }
        return null;
      });
    }
  });

  test(
    '40 ms independent IMA frames preserve exact digital silence and sample count',
    () {
      final zero = Uint8List(640);
      final block = CallCodec.encode(zero);
      expect(block, Uint8List(164));
      expect(CallAudio.frameBytes, lessThanOrEqualTo(170));
      expect(
        CallAudio.frameDuration.inMilliseconds * CallAudio.sampleRate,
        320000,
      );
      expect(CallCodec.decode(block), zero);
      // Initial predictor -2, index 0, nibble +7 adds 11, then -7 subtracts 30.
      final reference = Uint8List(164)
        ..[0] = 0xfe
        ..[1] = 0xff
        ..[4] = 0xf7;
      final decoded = CallCodec.decode(reference);
      expect([for (var i = 0; i < 3; i++) _value(decoded, i)], [-2, 9, -21]);
    },
  );

  test(
    'speech-band waveform survives loss of previous frames and sublist offsets',
    () {
      final pcm = _pcm(
        (i) =>
            (12500 * sin(i * 2 * pi * 440 / 8000) +
                    6000 * sin(i * 2 * pi * 1100 / 8000))
                .round(),
      );
      final packet = CallCodec.encode(pcm);
      CallCodec.decode(
        CallCodec.encode(_pcm((i) => i.isEven ? -32768 : 32767)),
      );
      final padded = Uint8List(171)..setRange(3, 167, packet);
      final restored = CallCodec.decode(Uint8List.sublistView(padded, 3, 167));
      expect(restored, CallCodec.decode(packet));
      expect(_value(restored, 0), _value(pcm, 0));
      var signal = 0, noise = 0;
      for (var i = 0; i < 320; i++) {
        final original = _value(pcm, i), error = _value(restored, i) - original;
        signal += original * original;
        noise += error * error;
      }
      expect(10 * log(signal / noise) / ln10, greaterThan(16));
    },
  );

  test('malformed blocks cannot reach Android playback', () async {
    final device = CallAudio();
    addTearDown(device.dispose);
    await device.start();
    for (final invalid in [
      Uint8List(0),
      Uint8List(163),
      Uint8List(165),
      Uint8List(164)..[2] = 89,
      Uint8List(164)..[3] = 3,
      Uint8List(164)..[163] = 16,
    ]) {
      expect(() => CallCodec.decode(invalid), throwsFormatException);
      await device.play(invalid);
    }
    expect(events.map((e) => e.method), ['start']);
    await device.play(Uint8List(164));
    expect(events.last.method, 'play');
    expect(events.last.arguments['bytes'], Uint8List(640));
  });

  test(
    'mute, paused subscribers, route change and stale frames across calls',
    () async {
      final device = CallAudio();
      addTearDown(device.dispose);
      final received = <Uint8List>[];
      final sub = device.frames.listen(received.add);
      await device.start();
      await device.start();
      expect(events, hasLength(1));
      final oldId = ids[audio.name]!;
      final frame = {'bytes': Uint8List(640)};
      await event(audio, 'frame', frame);
      expect(received.single, Uint8List(164));
      await device.mute(true);
      await event(audio, 'frame', frame);
      expect(received, hasLength(1));
      await device.mute(false);
      sub.pause();
      for (var i = 0; i < 10; i++) {
        await event(audio, 'frame', frame);
      }
      sub.resume();
      await event(audio, 'frame', frame);
      expect(received, hasLength(2));
      await device.speaker(true);
      expect(events.last.method, 'speaker');
      expect(events.last.arguments['enabled'], true);
      await device.stop();
      await device.start();
      expect(ids[audio.name], isNot(oldId));
      await event(audio, 'frame', {'session': oldId, ...frame});
      expect(received, hasLength(2));
      await event(audio, 'frame', frame);
      expect(received, hasLength(3));
      await sub.cancel();
      await device.stop();
      await device.stop();
      expect(events.where((e) => e.method == 'stop'), hasLength(2));
    },
  );

  test(
    'a refused microphone fails start, releases ownership and never starts the camera',
    () async {
      final first = CallAudio(), retry = CallAudio();
      addTearDown(first.dispose);
      addTearDown(retry.dispose);
      messenger.setMockMethodCallHandler(audio, (call) async {
        if (call.method == 'start') {
          throw PlatformException(
            code: 'permission',
            message: 'Mikrofon gesperrt',
          );
        }
        return null;
      });
      await expectLater(
        first.start(),
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'permission'),
        ),
      );
      expect(ids.containsKey(camera.name), isFalse);
      messenger.setMockMethodCallHandler(audio, (call) async => null);
      await retry.start();
      await expectLater(
        first.start(),
        throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'busy')),
      );
    },
  );

  test(
    'camera JPEG size and error handling are independent of microphone',
    () async {
      final mic = CallAudio(), lens = CallCamera();
      addTearDown(lens.dispose);
      addTearDown(mic.dispose);
      final video = <Uint8List>[], speech = <Uint8List>[], errors = <Object>[];
      mic.frames.listen(speech.add);
      lens.frames.listen(video.add, onError: errors.add);
      await mic.start();
      await lens.start();
      Uint8List jpeg(int size) => Uint8List(size)
        ..[0] = 0xff
        ..[1] = 0xd8
        ..[size - 2] = 0xff
        ..[size - 1] = 0xd9;
      await event(camera, 'frame', {'bytes': jpeg(32769)});
      await event(camera, 'frame', {'bytes': Uint8List(50)});
      await event(camera, 'frame', {'bytes': jpeg(32768)});
      expect(video.single, hasLength(32768));
      await event(camera, 'interrupted', {
        'code': 'camera',
        'message': 'Kamera getrennt.',
      });
      expect(
        errors.single,
        isA<PlatformException>().having((e) => e.code, 'code', 'camera'),
      );
      await event(audio, 'frame', {'bytes': Uint8List(640)});
      expect(speech, hasLength(1));
      await lens.start();
      await lens.stop();
      await mic.stop();
    },
  );

  test(
    'stop during a permission prompt ignores a late grant and does not steal the new session',
    () async {
      final a = CallAudio(), b = CallAudio();
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      final lateGrant = Completer<void>();
      var starts = 0;
      messenger.setMockMethodCallHandler(audio, (call) async {
        if (call.method == 'start' && starts++ == 0) await lateGrant.future;
        return null;
      });
      final opening = a.start();
      await a.stop();
      await b.start();
      lateGrant.complete();
      await expectLater(
        opening,
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'cancelled'),
        ),
      );
      await expectLater(
        a.start(),
        throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'busy')),
      );
      await b.stop();
    },
  );
}
