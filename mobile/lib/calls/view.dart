import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'service.dart';

const _forest = Color(0xff143e32),
    _mint = Color(0xffebf2e7),
    _peach = Color(0xffffc27a);

class CallAccess extends InheritedWidget {
  const CallAccess({super.key, required this.service, required super.child});
  final CallService? service;
  static CallService? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CallAccess>()?.service;
  @override
  bool updateShouldNotify(CallAccess oldWidget) => oldWidget.service != service;
}

class PhoneButton extends StatelessWidget {
  const PhoneButton({super.key});
  @override
  Widget build(BuildContext context) {
    final service = CallAccess.of(context);
    if (service == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Sprach- oder Videoanruf',
      icon: const Icon(Icons.call_outlined),
      onPressed: () {
        unawaited(service.loadFriends());
        Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => CallBook(service)),
        );
      },
    );
  }
}

class CallBook extends StatelessWidget {
  const CallBook(this.phone, {super.key});
  final CallService phone;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Anrufen'),
      actions: [
        IconButton(
          tooltip: 'Aktualisieren',
          onPressed: phone.loadFriends,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: phone,
        builder: (ctx, _) {
          final direct = phone.peers;
          return ListView(
            padding: const EdgeInsets.fromLTRB(19, 12, 19, 32),
            children: [
              Container(
                padding: const EdgeInsets.all(19),
                decoration: BoxDecoration(
                  color: _forest,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.lock_outline, size: 17, color: _peach),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'PRIVATES GESPRÄCH',
                            style: TextStyle(
                              color: _peach,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      phone.online
                          ? 'Dorfspy verbunden'
                          : direct.any((p) => phone.transport(p) != null)
                          ? 'Direkt verbunden'
                          : 'Vor Ort telefonieren',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 7),
                    const Text(
                      'Beide Handys müssen RESCUE27 geöffnet haben. Bild und Ton werden nur live übertragen. Kein Notruf.',
                      style: TextStyle(color: Colors.white, height: 1.45),
                    ),
                  ],
                ),
              ),
              if (phone.gateway != null) ...[
                _heading('Freunde über Internet'),
                if (phone.loading) const LinearProgressIndicator(),
                if (!phone.online) ...[
                  const Text(
                    'Keine Verbindung zur Telefonie. Prüfe das Internet oder versuche es erneut.',
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: phone.loadFriends,
                      child: const Text('Neu verbinden'),
                    ),
                  ),
                ] else if (!phone.loading && phone.friends.isEmpty)
                  const Text(
                    'Füge unter „Freunde“ eine Person per Einladung hinzu.',
                  ),
                for (final p in phone.friends) _person(ctx, p),
              ],
              _heading('Direkt in der Nähe'),
              const Text(
                'Bestätige Kontakte per QR-Code im Dorfmodus. Aktiviere dort das Netz. Video benötigt eine direkte WLAN-Verbindung.',
              ),
              for (final p in direct) _person(ctx, p),
              if (direct.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: Text(
                    'Noch keine Kontakte vor Ort bestätigt.',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 25, bottom: 9),
    child: Text(
      title,
      style: const TextStyle(
        fontWeight: FontWeight.w800,
        fontSize: 19,
        letterSpacing: -.3,
      ),
    ),
  );
  Widget _person(BuildContext context, CallContact p) {
    final route = phone.transport(p);
    return Card(
      margin: const EdgeInsets.only(top: 10),
      color: Colors.white,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(15, 14, 9, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: _mint,
                  child: Icon(
                    p.local
                        ? Icons.holiday_village_outlined
                        : Icons.person_outline,
                    color: _forest,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                      Text(
                        route ?? 'Keine Live-Verbindung',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: [
                if (route != null)
                  TextButton.icon(
                    onPressed: () => phone.dial(p, video: false),
                    icon: const Icon(Icons.call_outlined),
                    label: const Text('Anrufen'),
                  ),
                if (route != null && phone.withVideo(p))
                  TextButton.icon(
                    onPressed: () => phone.dial(p, video: true),
                    icon: const Icon(Icons.videocam_outlined),
                    label: const Text('Videoanruf'),
                  ),
                if (p.local)
                  TextButton.icon(
                    onPressed: () => _message(context, p),
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('Nachricht'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _message(BuildContext context, CallContact p) async {
    var text = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Nachricht an ${p.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Verschlüsselt. Bei der nächsten Verbindung wird die Zustellung versucht.',
              ),
              TextField(
                autofocus: true,
                maxLength: 500,
                maxLines: 4,
                onChanged: (v) => text = v,
                decoration: const InputDecoration(hintText: 'Deine Nachricht'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Senden'),
          ),
        ],
      ),
    );
    if (confirmed != true || text.trim().isEmpty || !context.mounted) return;
    String hint;
    try {
      await phone.mesh.send(
        recipients: [p.id],
        kind: 'message',
        data: {'text': text.trim()},
      );
      hint = 'Zum Senden vorgemerkt.';
    } catch (_) {
      hint = 'Nachricht konnte nicht gespeichert werden.';
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(hint)));
    }
  }
}

Future<void> showCall(
  BuildContext context,
  CallService service,
  Conversation call,
) async {
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _CallScreen(service, call),
    ),
  );
  if (service.current == call) service.hangup();
}

class _CallScreen extends StatelessWidget {
  const _CallScreen(this.phone, this.c);
  final CallService phone;
  final Conversation c;
  void _close(BuildContext context) {
    if (phone.current == c) phone.hangup();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _close(context);
    },
    child: Scaffold(
      backgroundColor: const Color(0xff102f28),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: phone,
          builder: (ctx, _) {
            final inCall = c.phase == Phase.active;
            final status = switch (c.phase) {
              Phase.incoming =>
                c.video ? 'Eingehender Videoanruf' : 'Eingehender Sprachanruf',
              Phase.outgoing =>
                c.id == null ? 'Verbindung wird aufgebaut …' : 'Es klingelt …',
              Phase.joining => 'Verbindung wird gesichert …',
              Phase.active =>
                !c.mic
                    ? 'Mikrofon wird eingerichtet …'
                    : c.lastMedia.elapsed.inSeconds > 4
                    ? 'Verbindung schwach …'
                    : '${c.duration ~/ 60}:${(c.duration % 60).toString().padLeft(2, "0")}',
              Phase.finished => c.note ?? 'Gespräch beendet.',
            };
            return LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 20,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (box.maxHeight - 40).clamp(0, 2000),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        children: [
                          Text(
                            '${c.route}  ·  ${c.video ? "Videoanruf" : "Sprachanruf"}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: _peach,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            c.person.name,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 29,
                              fontWeight: FontWeight.bold,
                              letterSpacing: -.7,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            status,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      if (inCall && c.video)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(22),
                          child: SizedBox(
                            height: (box.maxHeight * .44).clamp(205, 500),
                            width: double.infinity,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _LivePicture(c.remoteImage),
                                if (c.cameraOn)
                                  Positioned(
                                    right: 12,
                                    bottom: 12,
                                    width: 84,
                                    height: 112,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: _LivePicture(
                                        c.localImage,
                                        mirror: true,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        )
                      else
                        CircleAvatar(
                          radius: 65,
                          backgroundColor: const Color(0xff265347),
                          child: Icon(
                            c.video
                                ? Icons.videocam_outlined
                                : Icons.person_outline_rounded,
                            color: Colors.white,
                            size: 70,
                          ),
                        ),
                      const SizedBox(height: 16),
                      Column(
                        children: [
                          if (inCall && c.note != null)
                            Text(
                              c.note!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: _peach),
                            ),
                          if (inCall && c.cipher != null)
                            Text(
                              'Prüfcode  ${c.cipher!.code}',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1,
                              ),
                            ),
                          if (inCall)
                            const Text(
                              'Zum Bestätigen getrennt vergleichen.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          if (c.phase == Phase.incoming && c.video)
                            const Text(
                              'Mit „Nur Ton“ bleibt deine Kamera aus.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white70),
                            ),
                          const SizedBox(height: 20),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 15,
                            runSpacing: 20,
                            children: [
                              if (c.phase == Phase.incoming) ...[
                                _action(
                                  ctx,
                                  'Ablehnen',
                                  Icons.call_end,
                                  () => _close(ctx),
                                  danger: true,
                                ),
                                _action(
                                  ctx,
                                  c.video ? 'Nur Ton' : 'Annehmen',
                                  Icons.call,
                                  () => phone.accept(video: false),
                                  on: true,
                                ),
                                if (c.video)
                                  _action(
                                    ctx,
                                    'Mit Video',
                                    Icons.videocam,
                                    () => phone.accept(video: true),
                                    on: true,
                                  ),
                              ] else if (c.phase == Phase.finished)
                                FilledButton.tonal(
                                  onPressed: () => _close(ctx),
                                  child: const Text('Schließen'),
                                )
                              else ...[
                                if (inCall && c.mic) ...[
                                  _action(
                                    ctx,
                                    c.muted ? 'Ton an' : 'Stumm',
                                    c.muted ? Icons.mic_off : Icons.mic,
                                    phone.mute,
                                    on: c.muted,
                                  ),
                                  _action(
                                    ctx,
                                    'Lautsprecher',
                                    c.speaker
                                        ? Icons.volume_up
                                        : Icons.volume_down,
                                    phone.speaker,
                                    on: c.speaker,
                                  ),
                                  if (c.video)
                                    _action(
                                      ctx,
                                      c.cameraOn ? 'Kamera aus' : 'Kamera an',
                                      c.cameraOn
                                          ? Icons.videocam
                                          : Icons.videocam_off,
                                      c.startingCamera
                                          ? null
                                          : () => phone.camera(!c.cameraOn),
                                      on: c.cameraOn,
                                    ),
                                ],
                                _action(
                                  ctx,
                                  'Auflegen',
                                  Icons.call_end,
                                  () => _close(ctx),
                                  danger: true,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  Widget _action(
    BuildContext ctx,
    String label,
    IconData icon,
    VoidCallback? action, {
    bool danger = false,
    bool on = false,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.filled(
        onPressed: action,
        icon: Icon(icon, size: 27),
        style: IconButton.styleFrom(
          minimumSize: const Size(57, 57),
          backgroundColor: danger
              ? const Color(0xffaf3024)
              : on
              ? _peach
              : const Color(0xff30584c),
          foregroundColor: on ? _forest : Colors.white,
        ),
      ),
      const SizedBox(height: 6),
      Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
    ],
  );
}

/// Render only the most recent frame, bypassing Flutter's persistent image cache.
class _LivePicture extends StatefulWidget {
  const _LivePicture(this.source, {this.mirror = false});
  final ValueNotifier<Uint8List?> source;
  final bool mirror;
  @override
  State<_LivePicture> createState() => _PictureState();
}

class _PictureState extends State<_LivePicture> {
  ui.Image? image;
  bool decoding = false;
  int version = 0;
  @override
  void initState() {
    super.initState();
    widget.source.addListener(_frame);
    _frame();
  }

  @override
  void dispose() {
    widget.source.removeListener(_frame);
    image?.dispose();
    super.dispose();
  }

  Future<void> _frame() async {
    final bytes = widget.source.value;
    if (bytes == null) {
      version++;
      image?.dispose();
      setState(() => image = null);
      return;
    }
    if (decoding) return;
    final rev = version;
    decoding = true;
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final next = (await codec.getNextFrame()).image;
      if (!mounted || rev != version) {
        next.dispose();
        return;
      }
      image?.dispose();
      setState(() => image = next);
    } catch (_) {
      /* A bad frame never interrupts speech. */
    } finally {
      codec?.dispose();
      decoding = false;
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xff081e19),
    child: image == null
        ? const Center(
            child: Icon(
              Icons.videocam_off_outlined,
              color: Colors.white60,
              size: 32,
            ),
          )
        : Transform.flip(
            flipX: widget.mirror,
            child: RawImage(image: image, fit: BoxFit.contain),
          ),
  );
}
