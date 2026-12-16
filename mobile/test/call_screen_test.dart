import 'dart:async';
import 'dart:convert';

import 'package:app/calls/cipher.dart';
import 'package:app/calls/service.dart';
import 'package:app/calls/view.dart';
import 'package:app/mesh/mesh.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Peer extends Fake implements MeshPeer {
  @override
  String get id => 'local-peer';
  @override
  String get name => 'Alexandra von der Nachbarschaftshilfe';
}

/// A confirmed local peer with a controllable live transport. The actual
/// service, call routes, permission wrappers and key exchange remain in use.
class _LocalLink extends Fake implements MeshService {
  String? route = 'WLAN';
  final signals = <MeshMap>[];
  @override
  List<MeshPeer> get peers => [_Peer()];
  @override
  Stream<MeshLiveFrame> get liveFrames => const Stream.empty();
  @override
  String? liveTransport(String peerId) => route;
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
  @override
  bool sendLive(String peerId, Uint8List bytes, {bool signal = false}) {
    if (route == null) return false;
    if (signal) {
      signals.add(jsonDecode(utf8.decode(bytes)) as MeshMap);
    }
    return true;
  }
}

class _Screen {
  _Screen(this.tester);
  final WidgetTester tester;
  final link = _LocalLink();
  late final phone = CallService(link);
  final devices = <String>[];

  Future<void> open({double scale = 2, Size size = const Size(320, 480)}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(phone.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final device in ['audio', 'camera']) {
      final channel = MethodChannel('org.rescue27.app/call_$device');
      messenger.setMockMethodCallHandler(channel, (call) async {
        devices.add('$device.${call.method}');
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: CallAccess(
          service: phone,
          child: Builder(
            builder: (context) {
              phone.present = (call) => unawaited(showCall(context, phone, call));
              return const Scaffold(body: Center(child: PhoneButton()));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(Finder target) async {
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(target, 180);
    }
    expect(target, findsOneWidget);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Finder button(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate((widget) => widget is TextButton),
  );

  Future<void> contacts() => tap(find.byTooltip('Sprach- oder Videoanruf'));

  Future<void> incoming() async {
    final call = Conversation(
      phone.peers.single,
      true,
      Phase.incoming,
      'WLAN',
      id: newCallId(),
      remoteKey: CallKeys().public,
    );
    phone.current = call;
    phone.present!(call);
    await tester.pumpAndSettle();
    expect(find.text('Eingehender Videoanruf'), findsOneWidget);
    expect(find.text('Mit „Nur Ton“ bleibt deine Kamera aus.'), findsOneWidget);
    expect(devices, isEmpty);
  }
}

void main() {
  testWidgets('small phone: choose voice or video and return to the call book', (tester) async {
    final app = _Screen(tester);
    await app.open();
    await app.contacts();
    expect(find.text('Direkt verbunden'), findsOneWidget);
    for (final video in [false, true]) {
      await app.tap(app.button(video ? 'Videoanruf' : 'Anrufen'));
      expect(app.phone.current?.phase, Phase.outgoing);
      expect(app.phone.current?.video, video);
      expect(app.link.signals.last['type'], 'incoming');
      expect(app.link.signals.last['video'], video);
      expect(find.text(video ? 'WLAN  ·  Videoanruf' : 'WLAN  ·  Sprachanruf'), findsOneWidget);
      expect(find.text('Es klingelt …'), findsOneWidget);
      expect(app.devices, isEmpty);
      if (video) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      } else {
        await app.tap(find.byIcon(Icons.call_end));
      }
      expect(app.link.signals.last['type'], 'hangup');
      expect(app.phone.current, isNull);
      expect(find.byType(CallBook), findsOneWidget);
    }
    expect(app.link.signals.where((e) => e['type'] == 'hangup'), hasLength(2));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CallBook), findsNothing);
    expect(find.byType(PhoneButton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BLE offers speech without video and a finished conversation can be closed', (tester) async {
    final app = _Screen(tester);
    app.link.route = 'Bluetooth';
    await app.open(scale: 1.65);
    await app.contacts();
    await app.tap(app.button('Anrufen'));
    expect(app.phone.current?.video, isFalse);
    app.phone.foreground(false);
    await tester.pumpAndSettle();
    expect(find.text('App im Hintergrund · Gespräch beendet.'), findsOneWidget);
    await app.tap(find.text('Schließen'));
    expect(app.phone.current, isNull);
    expect(find.text('Bluetooth'), findsOneWidget);
    expect(find.text('Videoanruf'), findsNothing);
    expect(app.devices, isEmpty);
  });

  for (final video in [false, true]) {
    testWidgets('large text: incoming video answered with ${video ? 'camera' : 'voice only'}', (tester) async {
      final app = _Screen(tester);
      await app.open();
      await app.incoming();
      expect(find.text('Nur Ton'), findsOneWidget);
      expect(find.text('Mit Video'), findsOneWidget);
      await app.tap(find.byIcon(video ? Icons.videocam : Icons.call));
      expect(app.phone.current?.phase, Phase.active);
      expect(app.phone.current?.video, video);
      expect(app.link.signals.single['type'], 'accept');
      expect(app.link.signals.single['video'], video);
      expect(app.devices, ['audio.start', if (video) 'camera.start']);
      expect(find.textContaining('Prüfcode'), findsOneWidget);
      expect(find.text('Kamera aus'), video ? findsOneWidget : findsNothing);
      if (video) {
        await app.tap(find.byIcon(Icons.videocam));
        expect(app.devices.last, 'camera.stop');
        expect(find.text('Kamera an'), findsOneWidget);
        expect(app.phone.current?.mic, isTrue);
      }
      await app.tap(find.byIcon(Icons.mic));
      expect(find.text('Ton an'), findsOneWidget);
      expect(app.phone.current?.muted, isTrue);
      await app.tap(find.byIcon(Icons.volume_down));
      expect(app.phone.current?.speaker, isTrue);
      await app.tap(find.byIcon(Icons.call_end));
      expect(app.phone.current, isNull);
      expect(app.devices.last, 'audio.stop');
      expect(find.byType(PhoneButton), findsOneWidget);
    });
  }

  testWidgets('short landscape display: rejecting video never opens a device', (tester) async {
    final app = _Screen(tester);
    await app.open(size: const Size(480, 320), scale: 2);
    await app.incoming();
    await app.tap(find.byIcon(Icons.call_end));
    expect(app.phone.current, isNull);
    expect(app.devices, isEmpty);
    expect(app.link.signals.single['type'], 'decline');
    expect(find.byType(PhoneButton), findsOneWidget);
  });
}
