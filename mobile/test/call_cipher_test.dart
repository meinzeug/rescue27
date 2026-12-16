import 'dart:convert';
import 'dart:typed_data';
import 'package:app/calls/cipher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  final a = CallKeys(), b = CallKeys(), id = newCallId();
  CallCipher setup(bool caller, {bool video = true, String? session}) =>
      (caller ? a : b).connect(
        peerKey: (caller ? b : a).public,
        callId: session ?? id,
        caller: caller,
        video: video,
      );
  test(
    'Beide Richtungen haben denselben Prüfcode, aber getrennte Schlüssel',
    () {
      final sender = setup(true), receiver = setup(false);
      expect(sender.code, receiver.code);
      final data = Uint8List.fromList(List.generate(164, (i) => i));
      final sound = sender.seal(MediaKind.sound, data);
      expect(sound.length, 205);
      expect(sender.open(sound), isNull);
      expect(receiver.open(sound)!.data, data);
      expect(receiver.open(sound), isNull);
      expect(
        sender.open(receiver.seal(MediaKind.alive))!.kind,
        MediaKind.alive,
      );
      expect(setup(false, video: false).open(sound), isNull);
      expect(setup(false, session: newCallId()).open(sound), isNull);
    },
  );
  test('Manipulation und ungültige Schlüsselpunkte werden abgewiesen', () {
    final receiver = setup(false), frame = setup(true).seal(MediaKind.alive);
    for (final offset in [0, 20, 24, frame.length - 1]) {
      final corrupted = Uint8List.fromList(frame);
      corrupted[offset] ^= 1;
      expect(receiver.open(corrupted), isNull);
    }
    expect(receiver.open(frame), isNotNull);
    for (final val in [0, 1]) {
      final weak = base64Url
          .encode(Uint8List(32)..[0] = val)
          .replaceAll('=', '');
      expect(
        () => a.connect(peerKey: weak, callId: id, caller: true, video: true),
        throwsFormatException,
      );
    }
  });
  test(
    'Bild, Ton und das Ausschalten der Kamera verarbeiten getrennte Folgen',
    () {
      final sender = setup(true), receiver = setup(false);
      final bytes = img.encodeJpg(img.Image(width: 240, height: 320));
      final photo = sender.seal(MediaKind.picture, bytes);
      final voice = sender.seal(MediaKind.sound, Uint8List(164));
      expect(receiver.open(voice)!.kind, MediaKind.sound);
      expect(receiver.open(photo)!.data, bytes);
      final stale = sender.seal(MediaKind.picture, bytes);
      expect(
        receiver.open(sender.seal(MediaKind.cameraOff))!.kind,
        MediaKind.cameraOff,
      );
      expect(receiver.open(stale), isNull);
      expect(
        setup(
          false,
          video: false,
        ).open(setup(true, video: false).seal(MediaKind.picture, bytes)),
        isNull,
      );
      expect(
        receiver.open(sender.seal(MediaKind.picture, Uint8List(600))),
        isNull,
      );
      expect(
        smallJpeg(img.encodeJpg(img.Image(width: 880, height: 100))),
        isFalse,
      );
    },
  );
}
