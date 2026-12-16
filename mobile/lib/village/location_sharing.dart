part of 'places.dart';

/// The native service only keeps the user-approved foreground session visible.
/// Geolocator performs bounded single measurements, never a movement stream.
class PlaceDevice {
  const PlaceDevice();
  static const _location = MethodChannel('org.rescue27.app/location');
  static const _power = MethodChannel('org.rescue27.app/radio');
  DateTime get now => DateTime.now();
  bool get supportsBackground => Platform.isAndroid;
  bool get visible =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  Future<bool> permitted() async {
    try {
      final permission = await Geolocator.checkPermission();
      return (permission == LocationPermission.always ||
              permission == LocationPermission.whileInUse) &&
          await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      return false;
    }
  }

  Future<bool> aboveReserve(MeshService mesh) async {
    if (mesh.atReserve) return false;
    try {
      final power = await _power.invokeMapMethod<String, dynamic>('power');
      final battery = power?['battery'] as int? ?? -1;
      return power?['charging'] == true ||
          battery < 0 ||
          battery > mesh.reserve;
    } catch (_) {
      return !mesh.atReserve;
    }
  }

  Future<PlaceFix?> measure(bool precise) =>
      _locate(precise: precise, request: false);

  Future<bool> background(String command) async {
    if (!supportsBackground) return false;
    try {
      return await _location.invokeMethod<bool>(command) == true;
    } catch (_) {
      return false;
    }
  }

  void listen(Future<void> Function(MethodCall)? callback) {
    if (supportsBackground) _location.setMethodCallHandler(callback);
  }
}

/// One ongoing consent per recipient. Coordinates live only in the current
/// encrypted mesh event. This structure contains no position or path.
class _Consent {
  _Consent(this.precise, this.desk, this.background, this.measured);
  final bool precise, desk, background;
  DateTime measured;
  String? eventId;
  int version = 0;
}

class LocationSharing extends ChangeNotifier with WidgetsBindingObserver {
  LocationSharing._(this.mesh, this.allowed, this.device);
  final MeshService mesh;
  final bool Function() allowed;
  final PlaceDevice device;
  static LocationSharing? _session;
  static LocationSharing? of(MeshService mesh) =>
      identical(_session?.mesh, mesh) ? _session : null;

  static LocationSharing bind(
    MeshService mesh, {
    required bool Function() allowed,
    PlaceDevice device = const PlaceDevice(),
  }) {
    _session?.dispose();
    final s = LocationSharing._(mesh, allowed, device);
    _session = s;
    WidgetsBinding.instance.addObserver(s);
    mesh.addListener(s._checkContacts);
    device.listen(s._native);
    return s;
  }

  /// Invalidate in-flight measurements synchronously, before any storage I/O.
  static Future<void> stop(MeshService mesh) async {
    await of(mesh)?._end(includingOneOff: true);
  }

  static void detach(MeshService mesh) => of(mesh)?.dispose();

  final _rules = <String, _Consent>{};
  Timer? _timer;
  bool _closed = false, _checking = false, _service = false;
  int _epoch = 0;
  String? issue;
  bool get active => _rules.isNotEmpty;
  bool get _enabled => !_closed && identical(_session, this) && allowed();
  bool get _inBackground => _rules.values.any((r) => r.background);
  bool ongoing(String recipient) => _rules.containsKey(recipient);
  int get epoch => _epoch;
  DateTime? _lastAttempt;

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    _epoch++;
    _timer?.cancel();
    _rules.clear();
    mesh.removeListener(_checkContacts);
    WidgetsBinding.instance.removeObserver(this);
    if (identical(_session, this)) {
      _session = null;
      device.listen(null);
      if (_service || _requesting) unawaited(device.background('stop'));
    }
    super.dispose();
  }

  void _update() {
    if (_closed) return;
    if (active) {
      _timer ??= Timer.periodic(
        const Duration(seconds: 45),
        (_) => unawaited(check()),
      );
    } else {
      _timer?.cancel();
      _timer = null;
      _lastAttempt = null;
    }
    if (!_inBackground && _service && !_requesting) {
      _service = false;
      unawaited(device.background('stop'));
    }
    notifyListeners();
  }

  void _checkContacts() {
    if (_closed || !active) return;
    if (!_enabled || mesh.atReserve) {
      unawaited(
        _end(
          reason: mesh.atReserve
              ? 'Akkureserve erreicht. Freigabe beendet.'
              : null,
        ),
      );
      return;
    }
    final ids = mesh.peers.map((p) => p.id).toSet();
    final before = _rules.length;
    _rules.removeWhere((id, rule) => !ids.contains(id));
    if (_rules.length != before) {
      _epoch++;
      _update();
    }
  }

  Future<void> _native(MethodCall call) async {
    if (_closed) return;
    if (call.method == 'stopped') {
      _service = false;
      await _end(reason: 'Standortfreigabe beendet.');
    } else if (call.method == 'tick' && _service) {
      await check();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && active) unawaited(check());
  }

  MeshEvent? _current(String recipient) => mesh.events
      .where(
        (e) =>
            e.author == mesh.id &&
            e.kind == 'location' &&
            !e.revoked &&
            e.recipient == recipient,
      )
      .lastOrNull;

  bool _requesting = false;
  Future<void> publish({
    required String recipient,
    required int consentEpoch,
    required bool desk,
    required bool precise,
    required bool repeat,
    required bool background,
    PlaceFix? fix,
    MeshMap? meeting,
    int minutes = 15,
    bool Function()? stillOpen,
  }) async {
    bool valid() =>
        consentEpoch == _epoch &&
        _enabled &&
        (stillOpen == null || stillOpen()) &&
        device.visible &&
        mesh.peers.any((p) => p.id == recipient);
    if (_requesting ||
        !valid() ||
        (meeting == null) == (fix == null) ||
        (meeting != null && (repeat || ![15, 30, 60].contains(minutes))) ||
        (background && (!repeat || !device.supportsBackground))) {
      throw StateError('Freigabe nicht mehr gültig.');
    }
    if (fix != null &&
        (!fix.validAt(device.now) ||
            !await device.permitted() ||
            !await device.aboveReserve(mesh) ||
            !valid())) {
      throw StateError('Standortfreigabe und Akkureserve prüfen.');
    }
    if (background && !_service) {
      _requesting = true;
      final started = await device.background('start');
      if (started && !device.visible) {
        // Android may dispatch the permission result just before onResume.
        for (var n = 0; n < 10 && !device.visible && !_closed; n++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      _requesting = false;
      if (!started || !valid()) {
        if (started && !_closed) await device.background('stop');
        throw StateError(
          'Hintergrundfreigabe nicht bestätigt. Standort und Mitteilungen prüfen.',
        );
      }
      _service = true;
    }
    if (background &&
        (!await device.background('status') ||
            !await device.permitted() ||
            !await device.aboveReserve(mesh))) {
      if (!_closed) {
        await _end(reason: 'Standortfreigabe beendet. Berechtigungen prüfen.');
      }
      throw StateError('Die Hintergrundfreigabe wurde nicht bestätigt.');
    }
    if (!valid() || (fix != null && !fix.validAt(device.now))) {
      _update();
      throw StateError('Messung oder Auswahl nicht mehr gültig.');
    }
    final old = _current(recipient);
    final rule = repeat
        ? _Consent(precise, desk, background, fix!.measured)
        : null;
    _rules.remove(recipient);
    if (rule != null) _rules[recipient] = rule;
    issue = null;
    _update();
    try {
      await _send(
        recipient,
        rule,
        fix: fix,
        meeting: meeting,
        precise: precise,
        desk: desk,
        minutes: minutes,
        old: old,
      );
    } catch (_) {
      if (identical(_rules[recipient], rule)) _rules.remove(recipient);
      _update();
      rethrow;
    }
  }

  Future<void> _send(
    String recipient,
    _Consent? rule, {
    required PlaceFix? fix,
    MeshMap? meeting,
    required bool precise,
    required bool desk,
    int minutes = 15,
    MeshEvent? old,
  }) async {
    final data = fix == null
        ? Map<String, dynamic>.from(meeting!)
        : fix.message(precise);
    data['desk'] = desk;
    final ttl = fix == null
        ? Duration(minutes: minutes)
        : fix.measured.add(const Duration(minutes: 15)).difference(device.now);
    if (fix != null && (!fix.validAt(device.now) || ttl <= Duration.zero)) {
      throw StateError('Messung abgelaufen.');
    }
    final version = (old?.version ?? rule?.version ?? 0) + 1;
    final id = await mesh.send(
      recipients: [recipient],
      kind: 'location',
      id: old?.id ?? rule?.eventId,
      version: version,
      data: data,
      ttl: ttl,
    );
    if (rule != null) {
      rule.eventId = id;
      rule.version = version;
      rule.measured = fix!.measured;
    }
  }

  Future<void> _withdraw(MeshEvent event) => mesh.send(
    recipients: [event.recipient],
    kind: 'location',
    id: event.id,
    version: event.version + 1,
    revoked: true,
    data: {},
    ttl: const Duration(hours: 2),
  );

  Future<void> revoke(String recipient) async {
    if (_closed) return;
    _epoch++;
    _rules.remove(recipient);
    _update();
    final event = _current(recipient);
    if (event != null) await _withdraw(event);
  }

  Future<void> _end({bool includingOneOff = false, String? reason}) async {
    if (_closed) return;
    _epoch++;
    final targets = _rules.keys.toSet();
    _rules.clear();
    issue = reason;
    if (_requesting) unawaited(device.background('stop'));
    _update();
    final events = mesh.events
        .where(
          (e) =>
              e.kind == 'location' &&
              !e.revoked &&
              e.author == mesh.id &&
              (includingOneOff || targets.contains(e.recipient)),
        )
        .toList();
    // Queue all tombstones now, before another measurement could be approved.
    await Future.wait(
      events.map((e) async {
        try {
          await _withdraw(e);
        } catch (_) {
          issue =
              'Messungen gestoppt. Widerruf nicht gespeichert. Vorige Angaben laufen ab.';
          _update();
        }
      }),
    );
  }

  Future<void> check() async {
    if (!active || _checking || _closed) return;
    if (!_enabled) {
      await _end();
      return;
    }
    if (!device.visible && !_inBackground) return;
    _checking = true;
    final stamp = _epoch;
    bool valid() => !_closed && stamp == _epoch && _enabled;
    try {
      if (!await device.permitted() ||
          !await device.aboveReserve(mesh) ||
          (_inBackground &&
              (!_service || !await device.background('status')))) {
        if (valid()) {
          await _end(
            reason: 'Freigabe beendet. Berechtigungen und Akkureserve prüfen.',
          );
        }
        return;
      }
      if (!valid()) return;
      final now = device.now;
      final interval = Duration(minutes: mesh.savingPower ? 8 : 5);
      final due = Map<String, _Consent>.fromEntries(
        _rules.entries.where(
          (e) =>
              (device.visible || e.value.background) &&
              now.difference(e.value.measured) >= interval,
        ),
      );
      if (due.isEmpty ||
          (_lastAttempt != null &&
              now.difference(_lastAttempt!) < const Duration(minutes: 1))) {
        return;
      }
      _lastAttempt = now;
      final fix = await device.measure(due.values.any((r) => r.precise));
      if (!valid()) return;
      if (!await device.permitted() ||
          !await device.aboveReserve(mesh) ||
          (_inBackground &&
              (!_service || !await device.background('status')))) {
        if (valid()) {
          await _end(
            reason: 'Freigabe beendet. Berechtigungen und Akkureserve prüfen.',
          );
        }
        return;
      }
      if (!valid()) return;
      if (fix == null || !fix.validAt(device.now)) {
        issue =
            'Keine frische Messung. Die letzte Position läuft von selbst ab.';
        _update();
        return;
      }
      for (final entry in due.entries) {
        final rule = entry.value;
        if (!valid() ||
            !identical(_rules[entry.key], rule) ||
            (!device.visible && !rule.background) ||
            !fix.measured.isAfter(rule.measured)) {
          continue;
        }
        final event = _current(entry.key);
        if (event != null && event.id != rule.eventId) continue;
        await _send(
          entry.key,
          rule,
          fix: fix,
          precise: rule.precise,
          desk: rule.desk,
          old: event,
        );
      }
      if (valid()) {
        issue = null;
        _update();
      }
    } catch (_) {
      if (valid()) {
        issue = 'Aktualisierung fehlgeschlagen. Die vorige Messung läuft ab.';
        _update();
      }
    } finally {
      _checking = false;
    }
  }
}

class LocationSharingBanner extends StatelessWidget {
  const LocationSharingBanner({super.key, required this.mesh});
  final MeshService mesh;

  @override
  Widget build(BuildContext context) {
    final sharing = LocationSharing.of(mesh);
    if (sharing == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: sharing,
      builder: (context, _) {
        if (!sharing.active && sharing.issue == null) {
          return const SizedBox.shrink();
        }
        final contacts = {for (final p in mesh.peers) p.id: p.name};
        return Card(
          color: const Color(0xffe6f1e8),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sharing.active) ...[
                  Row(
                    children: [
                      const Icon(Icons.share_location, color: _green),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Standortfreigabe aktiv',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      TextButton(
                        onPressed: () => sharing._end(),
                        child: const Text('Stoppen'),
                      ),
                    ],
                  ),
                  for (final entry in sharing._rules.entries.toList())
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(contacts[entry.key] ?? 'Kontakt'),
                      subtitle: Text(
                        [
                          entry.value.precise ? 'Genau' : 'Grober Bereich',
                          entry.value.background
                              ? 'Auch im Hintergrund'
                              : 'Nur bei geöffneter App',
                          if (entry.value.desk) 'Lageansicht',
                          'Messung ${_stamp(entry.value.measured)}',
                        ].join(' · '),
                      ),
                      trailing: IconButton(
                        tooltip:
                            'Freigabe für ${contacts[entry.key] ?? 'Kontakt'} stoppen',
                        icon: const Icon(Icons.location_off_outlined),
                        onPressed: () async {
                          try {
                            await sharing.revoke(entry.key);
                          } catch (_) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Messungen gestoppt. Widerruf erneut versuchen.',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                      ),
                    ),
                ],
                if (sharing.issue != null) Text(sharing.issue!),
              ],
            ),
          ),
        );
      },
    );
  }
}
