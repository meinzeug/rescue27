import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';

import '../mesh/mesh.dart';

part 'location_sharing.dart';

const _vault = FlutterSecureStorage();
const _green = Color(0xff173f32);
const _ink = Color(0xff223f36);
const _orange = Color(0xffa24518);
String _key(String uid, String part) =>
    'rescue27.places.$part.${sha256.convert(utf8.encode(uid))}';
String _two(int n) => n.toString().padLeft(2, '0');
String _stamp(DateTime at) =>
    '${_two(at.day)}.${_two(at.month)}. ${_two(at.hour)}:${_two(at.minute)}';
String _fullDate(DateTime at) => '${_two(at.day)}.${_two(at.month)}.${at.year}';

/// This is a single measurement, never a tracking subscription. Only rounded
/// coordinates leave the device when approximate sharing is selected.
class PlaceFix {
  const PlaceFix(this.latitude, this.longitude, this.accuracy, this.measured);
  final double latitude, longitude, accuracy;
  final DateTime measured;
  Offset get point => Offset(longitude, latitude);
  bool validAt(DateTime now) =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude.abs() <= 90 &&
      longitude.abs() <= 180 &&
      accuracy.isFinite &&
      accuracy > 0 &&
      accuracy <= 10000 &&
      !measured.isAfter(now) &&
      now.difference(measured) < const Duration(minutes: 10);
  PlaceFix coarse() => PlaceFix(
    (latitude * 50).round() / 50,
    (longitude * 50).round() / 50,
    1600 + (accuracy / 100).ceil() * 100.0,
    measured,
  );
  double? metersFrom(PlaceFix? other, DateTime now) {
    if (other == null || !validAt(now) || !other.validAt(now)) return null;
    return Geolocator.distanceBetween(
      latitude,
      longitude,
      other.latitude,
      other.longitude,
    );
  }

  MeshMap message(bool precise) {
    final q = precise ? this : coarse();
    final kind = precise ? 'Position' : 'Grober Bereich';
    return {
      'lat': q.latitude,
      'lon': q.longitude,
      'accuracy': q.accuracy,
      'measured': q.measured.millisecondsSinceEpoch,
      'mode': precise ? 'exact' : 'area',
      'text': '$kind · ±${q.accuracy.ceil()} m · ${_stamp(q.measured)}',
    };
  }

  static PlaceFix? parse(MeshMap data) {
    final lat = data['lat'],
        lon = data['lon'],
        accuracy = data['accuracy'],
        time = data['measured'];
    if (!['area', 'exact'].contains(data['mode']) ||
        lat is! num ||
        lon is! num ||
        accuracy is! num ||
        time is! int ||
        time < 0 ||
        time > 8640000000000000) {
      return null;
    }
    return PlaceFix(
      lat.toDouble(),
      lon.toDouble(),
      accuracy.toDouble(),
      DateTime.fromMillisecondsSinceEpoch(time),
    );
  }
}

Future<PlaceFix?> _locate({required bool precise, bool request = true}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (request && permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission != LocationPermission.whileInUse &&
        permission != LocationPermission.always) {
      return null;
    }
    final p = await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: precise ? LocationAccuracy.high : LocationAccuracy.medium,
        timeLimit: const Duration(seconds: 18),
      ),
    );
    final fix = PlaceFix(p.latitude, p.longitude, p.accuracy, p.timestamp);
    return fix.validAt(DateTime.now()) ? fix : null;
  } catch (_) {
    return null;
  }
}

Future<Map<String, dynamic>?> _read(String key) async {
  final raw = await _vault.read(key: key);
  return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
}

/// A personal note tied to a source and date. It does not assert that a
/// facility is staffed, that its route is safe or that help is on its way.
class HelpPoint extends StatelessWidget {
  const HelpPoint({super.key, required this.profile});
  final String profile;
  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>?>(
    future: _read(_key(profile, 'help')),
    builder: (context, snapshot) {
      final point = snapshot.data;
      if (point == null) {
        return Text(
          snapshot.hasError
              ? 'Anlaufstelle nicht lesbar.'
              : 'Keine örtliche Anlaufstelle hinterlegt.',
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(point['place'], style: Theme.of(context).textTheme.titleMedium),
          Text('Quelle: ${point['source']} · Stand ${point['date']}'),
          const SizedBox(height: 6),
          const Text(
            'Eigener Eintrag. Ob der Ort besetzt und der Weg sicher ist, ist unbekannt.',
          ),
        ],
      );
    },
  );
}

enum PlaceView { map, location, meeting, helpPoint }

class PlacesPage extends StatefulWidget {
  const PlacesPage({
    super.key,
    required this.mesh,
    required this.profile,
    this.initialView = PlaceView.map,
  });
  final MeshService mesh;
  final String profile;
  final PlaceView initialView;
  static Future<void> prepareMap() async {
    await _Atlas.load();
  }

  static Future<void> erase(String profile) async {
    for (final part in ['help', 'map']) {
      await _vault.delete(key: _key(profile, part));
    }
  }

  @override
  State<PlacesPage> createState() => _PlacesPageState();
}

const _origin = Offset(10.3, 51.25);

class _PlacesPageState extends State<PlacesPage> with WidgetsBindingObserver {
  final _atlas = _Atlas.load();
  MeshService get mesh => widget.mesh;
  Offset center = _origin;
  double zoom = 1;
  bool locating = false, linkedOnly = false, showMap = true, saved = false;
  int radius = 0;
  PlaceFix? myFix;
  Timer? timer;
  String keyFor(String part) => _key(widget.profile, part);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    mesh.addListener(refresh);
    _openInitialView();
  }

  Future<void> _openInitialView() async {
    await restore();
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    switch (widget.initialView) {
      case PlaceView.map:
        return;
      case PlaceView.location:
        await share(location: true);
      case PlaceView.meeting:
        await share();
      case PlaceView.helpPoint:
        await help();
    }
  }

  Future<void> restore() async {
    try {
      final map = await _read(keyFor('map'));
      if (map != null && mounted) {
        setState(() {
          center = Offset(map['lon'], map['lat']);
          zoom = map['zoom'];
          saved = true;
        });
      }
    } catch (_) {
      if (mounted) notice('Gespeicherte Karte nicht lesbar.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  void refresh() {
    if (!mounted) return;
    if (myFix?.validAt(DateTime.now()) == false) myFix = null;
    setState(() {});
  }

  @override
  void dispose() {
    timer?.cancel();
    _scroll.dispose();
    mesh.removeListener(refresh);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> store(String part, MeshMap? value) async {
    try {
      if (value == null) {
        await _vault.delete(key: keyFor(part));
      } else {
        await _vault.write(key: keyFor(part), value: jsonEncode(value));
      }
      if (!mounted) return;
      setState(() {
        if (part == 'map') saved = value != null;
      });
      notice(value == null ? 'Gelöscht.' : 'Nur auf diesem Handy gespeichert.');
    } catch (_) {
      notice('Speichern fehlgeschlagen. Bitte erneut versuchen.');
    }
  }

  void focus(Offset point, [double scale = 20]) => setState(() {
    center = point;
    zoom = scale;
    showMap = true;
  });
  Future<void> locate() async {
    setState(() => locating = true);
    final point = await _locate(precise: true);
    if (!mounted) return;
    setState(() {
      locating = false;
      myFix = point;
    });
    if (point == null) {
      notice('Keine aktuelle Position. Karte und Treffpunkt bleiben nutzbar.');
    } else {
      focus(point.point);
      notice('Nur für dich. Dein Standort wird nicht gesendet.');
    }
  }

  Future<void> help() async {
    try {
      final current = await _read(keyFor('help'));
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final result = await showDialog<MeshMap>(
        context: context,
        builder: (_) => _PointDialog(current),
      );
      if (result != null && mounted) {
        await store('help', result.isEmpty ? null : result);
      }
    } catch (_) {
      notice('Anlaufstelle nicht lesbar.');
    }
  }

  Future<void> share({bool location = false}) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _SharePage(mesh: mesh, center: center, location: location),
      ),
    );
    if (mounted && result == true) {
      notice('Freigabe vorgemerkt. Der Empfang hängt von der Verbindung ab.');
    }
  }

  Future<void> findCity() async {
    try {
      final atlas = await _atlas;
      if (!mounted) return;
      final result = await showSearch<Offset?>(
        context: context,
        delegate: _TownSearch(atlas.cities),
      );
      if (mounted && result != null) focus(result, 12);
    } catch (_) {
      notice('Ortsliste nicht verfügbar.');
    }
  }

  Future<void> revoke(MeshEvent event) async {
    try {
      await LocationSharing.of(mesh)!.revoke(event.recipient);
      notice(
        'Widerruf vorgemerkt. Er wirkt beim Empfänger nach Empfang, spätestens beim Ablauf der Freigabe.',
      );
    } catch (_) {
      notice('Widerruf fehlgeschlagen. Bitte erneut versuchen.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now(), peers = mesh.peers;
    final shares = mesh.events.where(
      (e) => e.kind == 'location' && !e.revoked && e.expires.isAfter(now),
    );
    // Wake on expiry without polling storage or redrawing every second.
    var next = now.add(const Duration(seconds: 30));
    void schedule(DateTime? t) {
      if (t != null && t.isAfter(now) && t.isBefore(next)) {
        next = t;
      }
    }

    schedule(myFix?.measured.add(const Duration(minutes: 10)));
    for (final event in shares) {
      schedule(event.expires);
      schedule(
        PlaceFix.parse(event.data)?.measured.add(const Duration(minutes: 10)),
      );
    }
    timer?.cancel();
    timer = Timer(next.difference(now), refresh);
    final mine = shares.where((e) => e.author == mesh.id).toList();
    final incoming = <String, MeshEvent>{};
    for (final event in shares.where((e) => e.recipient == mesh.id)) {
      if (incoming[event.author]?.created.isAfter(event.created) != true) {
        incoming[event.author] = event;
      }
    }
    final shown = <Widget>[], unknown = <Widget>[];
    final markers = <(Offset, String, bool)>[];
    for (final p in peers) {
      final reachable = p.direct || p.viaRelay;
      if (linkedOnly && !reachable) continue;
      final event = incoming[p.id], data = event?.data ?? <String, dynamic>{};
      final point = PlaceFix.parse(data);
      final fresh = point != null && point.validAt(now);
      final distance = point?.metersFrom(myFix, now);
      final isMeeting = data['mode'] == 'meeting';
      final manual = meetingPoint(data);
      final pin = fresh ? point.point : manual;
      if (radius > 0 && distance != null && (distance > radius || !reachable)) {
        continue;
      }
      if (pin != null) markers.add((pin, p.name, isMeeting));
      final reach = p.direct
          ? 'Direkt erreichbar'
          : p.viaRelay
          ? 'Über andere erreichbar'
          : p.lastSeen == null
          ? 'Noch kein Funkkontakt'
          : 'Zuletzt gesehen ${_stamp(p.lastSeen!)}';
      final details = <String>[reach];
      if (distance != null) {
        final margin = (point!.accuracy + myFix!.accuracy).ceil();
        details.add(
          'ca. ${_meters(distance)} Luftlinie · Unsicherheit ca. ${_meters(margin.toDouble())}',
        );
      }
      if (event != null) {
        if (data['text'] is String) details.add(data['text']);
        details.add('${_stamp(event.created)} · bis ${_stamp(event.expires)}');
        if (!isMeeting && !fresh) {
          details.add('Position nicht aktuell. Keine Entfernung berechnet.');
        }
        if (pin != null) {
          details.add(
            '${pin.dy.toStringAsFixed(5)}°, ${pin.dx.toStringAsFixed(5)}°',
          );
        }
      }
      (distance == null ? unknown : shown).add(
        Card(
          child: ListTile(
            leading: Icon(
              isMeeting
                  ? Icons.flag_outlined
                  : reachable
                  ? Icons.sensors
                  : Icons.person_outline,
            ),
            title: Text(p.name),
            subtitle: Text(details.join('\n')),
            trailing: pin == null
                ? null
                : IconButton(
                    tooltip: '${p.name} auf Karte',
                    icon: const Icon(Icons.map_outlined),
                    onPressed: () {
                      focus(pin);
                      _scroll.animateTo(
                        0,
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOut,
                      );
                    },
                  ),
          ),
        ),
      );
    }
    final title = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Karte und Orte'),
        actions: [
          IconButton(
            tooltip: 'Ort suchen',
            onPressed: findCity,
            icon: const Icon(Icons.search),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
          children: [
            LocationSharingBanner(mesh: mesh),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Karte'),
                  selected: showMap,
                  onSelected: (_) => setState(() => showMap = true),
                ),
                ChoiceChip(
                  label: const Text('Liste'),
                  selected: !showMap,
                  onSelected: (_) => setState(() => showMap = false),
                ),
              ],
            ),
            if (showMap) ...[
              const SizedBox(height: 10),
              FutureBuilder<_Atlas>(
                future: _atlas,
                initialData: _Atlas.cached,
                builder: (context, s) {
                  if (s.hasError) {
                    return const Text(
                      'Kartendaten fehlen. Die Liste funktioniert weiterhin.',
                    );
                  }
                  if (!s.hasData) {
                    return const SizedBox(
                      height: 270,
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  return _OfflineMap(
                    atlas: s.data!,
                    center: center,
                    zoom: zoom,
                    markers: markers,
                    me: myFix?.point,
                    onMove: focus,
                  );
                },
              ),
              Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () => store('map', {
                      'lon': center.dx,
                      'lat': center.dy,
                      'zoom': zoom,
                    }),
                    label: const Text('Ausschnitt merken'),
                    icon: const Icon(Icons.bookmark_border),
                  ),
                  if (saved)
                    IconButton(
                      tooltip: 'Gespeicherten Ausschnitt löschen',
                      onPressed: () => store('map', null),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  TextButton(
                    onPressed: () => showLicense(context),
                    child: const Text('Kartendaten'),
                  ),
                ],
              ),
              const Text(
                'Offlineübersicht · Natural Earth und © GeoNames (CC BY 4.0). Keine Straßen oder Wegempfehlungen.',
                style: TextStyle(fontSize: 12),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: share,
              icon: const Icon(Icons.share_location),
              label: const Text('Treffpunkt oder Position teilen'),
            ),
            if (mine.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text('Deine Freigaben', style: title),
              for (final e in mine)
                Card(
                  child: ListTile(
                    title: Text(
                      peers
                              .where((p) => p.id == e.recipient)
                              .firstOrNull
                              ?.name ??
                          'Kontakt',
                    ),
                    subtitle: Text(
                      '${e.data['text'] ?? 'Ort'}\n${e.status} · bis ${_stamp(e.expires)}${e.data['desk'] == true ? ' · Lageansicht' : ''}',
                    ),
                    trailing: IconButton(
                      tooltip: 'Freigabe widerrufen',
                      icon: const Icon(Icons.location_off_outlined),
                      onPressed: () => revoke(e),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 22),
            Text('Freunde in der Nähe', style: title),
            const SizedBox(height: 4),
            const Text(
              'Entfernungen brauchen zwei weniger als zehn Minuten alte Messungen. Die eigene Messung hier bleibt auf deinem Handy.',
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: locating ? null : locate,
              icon: const Icon(Icons.my_location),
              label: Text(
                locating ? 'Suche Position …' : 'Nur für mich einmal orten',
              ),
            ),
            if (myFix != null) ...[
              Text(
                'Deine Messung · ${_stamp(myFix!.measured)} · ±${myFix!.accuracy.ceil()} m',
              ),
              TextButton(
                onPressed: () => setState(() => myFix = null),
                child: const Text('Eigene Messung verwerfen'),
              ),
            ],
            if (peers.isEmpty)
              const Text('Noch keine Kontakte für dein Dorf verbunden.'),
            if (peers.isNotEmpty) ...[
              FilterChip(
                label: const Text('Nur erreichbar'),
                selected: linkedOnly,
                onSelected: (v) => setState(() => linkedOnly = v),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final n in [0, 500, 2000, 10000])
                    ChoiceChip(
                      label: Text(n == 0 ? 'Alle' : _meters(n.toDouble())),
                      selected: radius == n,
                      onSelected: (_) => setState(() => radius = n),
                    ),
                ],
              ),
              if (radius > 0)
                const Text(
                  'Umkreis nach geschätzter Luftlinie, nur erreichbare Freunde. Unbekannte Entfernungen stehen separat.',
                ),
              ...shown,
              if (unknown.isNotEmpty) ...[
                Text('Entfernung unbekannt', style: title),
                ...unknown,
              ],
              if (shown.isEmpty && unknown.isEmpty)
                const Text('Keine passenden Kontakte.'),
            ],
            const Divider(height: 36),
            Text('Örtliche Anlaufstelle', style: title),
            const SizedBox(height: 6),
            HelpPoint(profile: widget.profile),
            TextButton.icon(
              onPressed: help,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Anlaufstelle bearbeiten'),
            ),
          ],
        ),
      ),
    );
  }

  final _scroll = ScrollController();
  Future<void> showLicense(BuildContext context) async {
    final sources = await rootBundle.loadString('assets/maps/QUELLEN.txt');
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kartendaten'),
        scrollable: true,
        content: SelectableText(sources),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Schließen'),
          ),
        ],
      ),
    );
  }
}

Offset? meetingPoint(MeshMap data) {
  final lon = data['lon'], lat = data['lat'];
  if (data['mode'] != 'meeting' ||
      lon is! num ||
      lat is! num ||
      !lon.isFinite ||
      !lat.isFinite ||
      lon.abs() > 180 ||
      lat.abs() > 90) {
    return null;
  }
  return Offset(lon.toDouble(), lat.toDouble());
}

String _meters(double meters) => meters < 1000
    ? '${meters.round()} m'
    : '${(meters / 1000).toStringAsFixed(meters % 1000 == 0 ? 0 : 1).replaceAll('.', ',')} km';

class _PointDialog extends StatefulWidget {
  const _PointDialog(this.current);
  final MeshMap? current;
  @override
  State<_PointDialog> createState() => _PointDialogState();
}

class _PointDialogState extends State<_PointDialog> {
  final form = GlobalKey<FormState>();
  late String place = widget.current?['place'] ?? '',
      source = widget.current?['source'] ?? '';
  late String? date = widget.current?['date'];
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Örtliche Anlaufstelle'),
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Nutze eine Veröffentlichung deiner Gemeinde. Der Eintrag bleibt privat.',
          ),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: place,
            maxLength: 140,
            decoration: const InputDecoration(labelText: 'Name und Anschrift'),
            onChanged: (v) => place = v,
            validator: (v) => v!.trim().isEmpty ? 'Ort ergänzen' : null,
          ),
          TextFormField(
            initialValue: source,
            maxLength: 240,
            decoration: const InputDecoration(
              labelText: 'Quelle, z. B. Gemeindeinfo',
            ),
            onChanged: (v) => source = v,
            validator: (v) => v!.trim().isEmpty ? 'Quelle ergänzen' : null,
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(date == null ? 'Stand auswählen' : 'Stand $date'),
            onPressed: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                firstDate: DateTime(2000),
                lastDate: now,
                initialDate: now,
              );
              if (mounted && picked != null) {
                setState(() => date = _fullDate(picked));
              }
            },
          ),
        ],
      ),
    ),
    actions: [
      if (widget.current != null)
        TextButton(
          onPressed: () => Navigator.pop(context, <String, dynamic>{}),
          child: const Text('Löschen'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      FilledButton(
        onPressed: date == null
            ? null
            : () {
                if (form.currentState!.validate()) {
                  Navigator.pop(context, {
                    'place': place.trim(),
                    'source': source.trim(),
                    'date': date,
                  });
                }
              },
        child: const Text('Speichern'),
      ),
    ],
  );
}

class _SharePage extends StatefulWidget {
  const _SharePage({
    required this.mesh,
    required this.center,
    required this.location,
  });
  final MeshService mesh;
  final Offset center;
  final bool location;
  @override
  State<_SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<_SharePage> {
  final recipients = <String>{};
  final details = TextEditingController();
  late String mode = widget.location ? 'area' : 'meeting';
  int duration = 15;
  bool pin = false, locating = false, sending = false;
  bool desk = false, background = false;
  late final LocationSharing? _controller;
  late final int _epoch;
  String? issue;
  PlaceFix? fix;
  @override
  void initState() {
    super.initState();
    _controller = LocationSharing.of(widget.mesh);
    _epoch = _controller?.epoch ?? -1;
  }

  @override
  void dispose() {
    details.dispose();
    super.dispose();
  }

  Future<void> measure() async {
    setState(() {
      locating = true;
      issue = null;
      fix = null;
    });
    final value = await _locate(precise: mode == 'exact');
    if (!mounted) return;
    setState(() {
      locating = false;
      fix = value;
      if (value == null) {
        issue =
            'Keine aktuelle Position. Nutze einen Treffpunkt oder prüfe die Standortfreigabe in den Systemeinstellungen.';
      }
    });
  }

  Future<void> send() async {
    final data = <String, dynamic>{};
    final now = DateTime.now();
    if (mode == 'meeting') {
      if (details.text.trim().isEmpty) {
        setState(() => issue = 'Gib deinen Treffpunkt an.');
        return;
      }
      data.addAll({
        'mode': 'meeting',
        'text': 'Treffpunkt · ${details.text.trim()}',
        if (pin) 'lat': widget.center.dy,
        if (pin) 'lon': widget.center.dx,
      });
    } else {
      if (fix?.validAt(now) != true) {
        setState(() => issue = 'Bitte bestimme die Position noch einmal.');
        return;
      }
    }
    setState(() {
      sending = true;
      issue = null;
    });
    try {
      final controller = _controller;
      if (controller == null) throw StateError('Bitte öffne den Dorfmodus.');
      for (final recipient in recipients.toList()) {
        await controller.publish(
          recipient: recipient,
          consentEpoch: _epoch,
          desk: desk,
          precise: mode == 'exact',
          repeat: duration == 0,
          background: duration == 0 && background,
          minutes: duration,
          meeting: mode == 'meeting' ? data : null,
          fix: mode == 'meeting' ? null : fix,
          stillOpen: () => mounted && ModalRoute.of(context)?.isCurrent == true,
        );
        recipients.remove(recipient);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          sending = false;
          issue = error is StateError
              ? error.message
              : 'Nicht alle Freigaben konnten vorgemerkt werden. Prüfe die noch markierten Empfänger.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = locating || sending,
        title = Theme.of(context).textTheme.titleMedium;
    final sharing = mode == 'exact' ? fix : fix?.coarse();
    final peers = widget.mesh.peers;
    return Scaffold(
      appBar: AppBar(title: const Text('Ort teilen')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 40),
          children: [
            const Text(
              'Nur die ausgewählten Personen erhalten deinen Ort. Eine neue Messung ersetzt die vorherige.',
            ),
            const SizedBox(height: 18),
            Text('Was möchtest du teilen?', style: title),
            Wrap(
              spacing: 6,
              children: [
                for (final option in const {
                  'meeting': 'Treffpunkt',
                  'area': 'Grober Bereich',
                  'exact': 'Genaue Position',
                }.entries)
                  ChoiceChip(
                    label: Text(option.value),
                    selected: mode == option.key,
                    onSelected: busy
                        ? null
                        : (_) => setState(() {
                            mode = option.key;
                            fix = null;
                            issue = null;
                            pin = false;
                            duration = 15;
                            background = desk = false;
                          }),
                  ),
              ],
            ),
            if (mode == 'meeting') ...[
              const SizedBox(height: 8),
              TextField(
                controller: details,
                maxLength: 180,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: 'Treffpunkt',
                  hintText: 'Zum Beispiel vor dem Rathaus',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: pin,
                onChanged: busy ? null : (v) => setState(() => pin = v),
                title: const Text('Kartenmitte als Pin mitsenden'),
                subtitle: Text(
                  '${widget.center.dy.toStringAsFixed(5)}°, ${widget.center.dx.toStringAsFixed(5)}°. Den Ausschnitt kannst du auf der Karte verschieben.',
                ),
              ),
            ] else ...[
              Text(
                mode == 'exact'
                    ? 'Der Empfänger sieht die gemessenen Koordinaten und die Genauigkeit.'
                    : 'Die App rundet vor dem Senden auf ein Raster von etwa zwei Kilometern.',
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy ? null : measure,
                icon: const Icon(Icons.my_location),
                label: Text(locating ? 'Suche Position …' : 'Einmal orten'),
              ),
              if (sharing != null)
                Text(
                  'Vorschau · ${sharing.latitude.toStringAsFixed(5)}°, ${sharing.longitude.toStringAsFixed(5)}° · ±${sharing.accuracy.ceil()} m',
                ),
            ],
            const SizedBox(height: 16),
            Text('Wie lange?', style: title),
            Wrap(
              spacing: 6,
              children: [
                for (final n in mode == 'meeting' ? [15, 30, 60] : [15, 0])
                  ChoiceChip(
                    label: Text(
                      n == 0
                          ? 'Bis auf Widerruf'
                          : mode == 'meeting'
                          ? '$n Min.'
                          : 'Einmal · max. 15 Min.',
                    ),
                    selected: duration == n,
                    onSelected: busy
                        ? null
                        : (_) => setState(() {
                            duration = n;
                            background = false;
                          }),
                  ),
              ],
            ),
            if (duration == 0) ...[
              const Text(
                'In dieser Dorfsitzung etwa alle fünf Minuten neu messen. Jede Position gilt höchstens 15 Minuten und wird nach zehn Minuten als veraltet behandelt. Die Freigabe endet auch bei Modusende, Abmeldung oder App-Neustart.',
              ),
              if (_controller?.device.supportsBackground == true)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: background,
                  title: const Text('Auch bei gesperrtem Display messen'),
                  subtitle: const Text(
                    'Android zeigt eine eigene Mitteilung mit Stopp-Taste. Der Funk braucht eine separate Freigabe. Android kann den Betrieb unterbrechen.',
                  ),
                  onChanged: busy
                      ? null
                      : (v) => setState(() => background = v),
                ),
              if (!background)
                const Text(
                  'Nur bei geöffneter App. Im Hintergrund pausieren die Messungen.',
                ),
            ],
            const SizedBox(height: 16),
            Text('Für wen?', style: title),
            if (peers.isEmpty)
              const Text('Verbinde erst einen Freund mit deinem Dorf.'),
            for (final peer in peers)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(peer.name),
                value: recipients.contains(peer.id),
                onChanged: busy
                    ? null
                    : (on) => setState(() {
                        if (on == true) {
                          recipients.add(peer.id);
                        } else {
                          recipients.remove(peer.id);
                        }
                      }),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Auch für die Lageansicht der ausgewählten Teammitglieder',
              ),
              subtitle: const Text(
                'Die Freigabe gilt nur für die hier gewählten Personen.',
              ),
              value: desk,
              onChanged: busy ? null : (v) => setState(() => desk = v),
            ),
            if (issue != null)
              Text(
                issue!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed:
                  busy || recipients.isEmpty || mode != 'meeting' && fix == null
                  ? null
                  : send,
              icon: const Icon(Icons.send_outlined),
              label: Text(
                duration == 0
                    ? 'Für ${recipients.length} bis auf Widerruf teilen'
                    : 'An ${recipients.length} senden',
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Du kannst die Freigabe jederzeit widerrufen. Neue Freigaben ersetzen die alte für dieselbe Person. Änderungen brauchen einen Übertragungsweg.',
            ),
          ],
        ),
      ),
    );
  }
}

class _Atlas {
  _Atlas(this.land, this.germany, this.rivers, this.lakes, this.cities);
  final Path land, germany, rivers, lakes;
  final List<(Offset, String)> cities;
  static _Atlas? cached;
  static Future<_Atlas> load() async {
    if (cached != null) return cached!;
    final raw =
        jsonDecode(
              await rootBundle.loadString('assets/maps/central-europe.json'),
            )
            as MeshMap;
    Path geometry(String name) {
      final path = Path();
      for (final line in raw[name] as List) {
        path.moveTo(line[0] / 10000, -line[1] / 10000);
        for (int i = 2; i < line.length; i += 2) {
          path.lineTo(line[i] / 10000, -line[i + 1] / 10000);
        }
        if (name != 'rivers') path.close();
      }
      return path;
    }

    return cached = _Atlas(
      geometry('land'),
      geometry('germany'),
      geometry('rivers'),
      geometry('lakes'),
      [
        for (final p in raw['cities'])
          (Offset(p[0] / 10000, p[1] / 10000), p[2] as String),
      ],
    );
  }
}

class _TownSearch extends SearchDelegate<Offset?> {
  _TownSearch(this.cities) : super(searchFieldLabel: 'Ort suchen');
  final List<(Offset, String)> cities;
  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(
      tooltip: 'Suche löschen',
      icon: const Icon(Icons.clear),
      onPressed: () => query = '',
    ),
  ];
  @override
  Widget buildLeading(BuildContext context) =>
      BackButton(onPressed: () => close(context, null));
  @override
  Widget buildSuggestions(BuildContext context) => buildResults(context);
  @override
  Widget buildResults(BuildContext context) {
    String normalize(String s) => s
        .toLowerCase()
        .replaceAll('ä', 'ae')
        .replaceAll('ö', 'oe')
        .replaceAll('ü', 'ue')
        .replaceAll('ß', 'ss');
    final q = normalize(query.trim());
    final results = cities
        .where((p) => normalize(p.$2).startsWith(q))
        .take(40)
        .toList();
    return results.isEmpty
        ? const Center(child: Text('Kein Ort im Offlineausschnitt.'))
        : ListView.builder(
            itemCount: results.length,
            itemBuilder: (context, index) {
              final (p, name) = results[index];
              return ListTile(
                leading: const Icon(Icons.place_outlined),
                title: Text(name),
                subtitle: Text(
                  '${p.dy.toStringAsFixed(3)}°, ${p.dx.toStringAsFixed(3)}°',
                ),
                onTap: () => close(context, p),
              );
            },
          );
  }
}

class _OfflineMap extends StatefulWidget {
  const _OfflineMap({
    required this.atlas,
    required this.center,
    required this.zoom,
    required this.markers,
    required this.me,
    required this.onMove,
  });
  final _Atlas atlas;
  final Offset center;
  final double zoom;
  final List<(Offset, String, bool)> markers;
  final Offset? me;
  final void Function(Offset, double) onMove;
  @override
  State<_OfflineMap> createState() => _OfflineMapState();
}

class _OfflineMapState extends State<_OfflineMap> {
  late Offset start, anchor;
  late double scale;
  @override
  Widget build(BuildContext context) {
    void zoomBy(double factor) =>
        widget.onMove(widget.center, (widget.zoom * factor).clamp(1.0, 800.0));
    return Semantics(
      label: 'Offlineübersicht. Nutze die Liste für Kontakte und Entfernungen.',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: 300,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                onScaleStart: (d) {
                  start = widget.center;
                  scale = widget.zoom;
                  anchor = d.localFocalPoint;
                },
                onScaleUpdate: (d) {
                  final delta = d.localFocalPoint - anchor;
                  final next = Offset(
                    (start.dx - delta.dx / (scale * 20)).clamp(-180.0, 180.0),
                    (start.dy + delta.dy / (scale * 32)).clamp(-89.0, 89.0),
                  );
                  widget.onMove(next, (scale * d.scale).clamp(1.0, 800.0));
                },
                child: CustomPaint(
                  painter: _MapPainter(
                    widget.atlas,
                    widget.center,
                    widget.zoom,
                    widget.markers,
                    widget.me,
                  ),
                ),
              ),
              const Center(
                child: IgnorePointer(
                  child: Icon(Icons.add, color: _ink, size: 22),
                ),
              ),
              Positioned(
                right: 8,
                top: 8,
                child: Material(
                  color: Colors.white,
                  shape: const StadiumBorder(),
                  child: Column(
                    children: [
                      IconButton(
                        tooltip: 'Vergrößern',
                        onPressed: () => zoomBy(2),
                        icon: const Icon(Icons.add),
                      ),
                      IconButton(
                        tooltip: 'Verkleinern',
                        onPressed: () => zoomBy(.5),
                        icon: const Icon(Icons.remove),
                      ),
                      IconButton(
                        tooltip: 'Zur Deutschlandkarte',
                        onPressed: () => widget.onMove(_origin, 1),
                        icon: const Icon(Icons.home_outlined),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MapPainter extends CustomPainter {
  _MapPainter(this.atlas, this.center, this.zoom, this.markers, this.me);
  final _Atlas atlas;
  final Offset center;
  final double zoom;
  final List<(Offset, String, bool)> markers;
  final Offset? me;
  @override
  bool shouldRepaint(_MapPainter old) =>
      old.atlas != atlas ||
      old.zoom != zoom ||
      old.center != center ||
      old.me != me ||
      !listEquals(old.markers, markers);
  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size, mid = area.center;
    final sx = zoom * 20, sy = zoom * 32;
    Offset project(Offset ll) => Offset(
      mid.dx + (ll.dx - center.dx) * sx,
      mid.dy - (ll.dy - center.dy) * sy,
    );
    canvas.drawRect(area, Paint()..color = const Color(0xffe6e9e7));
    canvas.save();
    canvas.translate(mid.dx - center.dx * sx, mid.dy + center.dy * sy);
    canvas.scale(sx, sy);
    const water = Color(0xffbbdce2);
    canvas.drawRect(
      const Rect.fromLTRB(2, -57, 19, -45),
      Paint()..color = water,
    );
    canvas.drawPath(atlas.land, Paint()..color = const Color(0xfff6f1df));
    canvas.drawPath(atlas.germany, Paint()..color = const Color(0xffd9e8d0));
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xff90a98a)
      ..strokeWidth = 1 / sx;
    canvas.drawPath(atlas.land, border);
    canvas.drawPath(
      atlas.germany,
      border
        ..color = const Color(0xff59886c)
        ..strokeWidth = 1.35 / sx,
    );
    canvas.drawPath(
      atlas.rivers,
      border
        ..color = const Color(0xff80b8cc)
        ..strokeWidth = .85 / sx,
    );
    canvas.drawPath(atlas.lakes, Paint()..color = water);
    canvas.restore();
    final used = <Rect>[
      const Rect.fromLTWH(0, 0, 50, 35),
      Rect.fromLTWH(size.width - 60, 0, 60, 158),
    ];
    void label(
      String text,
      Offset position,
      Color color, {
      bool force = false,
    }) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: force ? 13 : 11,
            fontWeight: force ? FontWeight.w800 : FontWeight.w600,
            color: color,
            backgroundColor: force ? Colors.white : null,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: size.width * .48);
      final pos = Offset(
        (position.dx + 5).clamp(4.0, math.max(4, size.width - tp.width - 3)),
        position.dy - tp.height / 2,
      );
      final rect = (pos & tp.size).inflate(4);
      if (force || !used.any(rect.overlaps)) {
        used.add(rect);
        tp.paint(canvas, pos);
        canvas.drawCircle(position, force ? 4 : 2, Paint()..color = color);
      }
      tp.dispose();
    }

    for (final (p, name, isMeeting) in markers) {
      final xy = project(p);
      if (area.contains(xy)) {
        label(name, xy, isMeeting ? _orange : _green, force: true);
      }
    }
    if (me != null && area.contains(project(me!))) {
      label('Du', project(me!), const Color(0xff1e5485), force: true);
    }
    for (final (point, name) in atlas.cities) {
      if ((point.dx - center.dx).abs() * sx > mid.dx ||
          (point.dy - center.dy).abs() * sy > mid.dy) {
        continue;
      }
      final xy = project(point);
      if (area.deflate(8).contains(xy)) label(name, xy, _ink);
      if (used.length > 50) break;
    }
    label('↑ N', const Offset(11, 19), _green, force: true);
    final inside =
        center.dx >= 2 && center.dx <= 19 && center.dy >= 45 && center.dy <= 57;
    final info = inside
        ? '${center.dy.toStringAsFixed(4)}° · ${center.dx.toStringAsFixed(4)}°'
        : 'Außerhalb der Übersichtskarte';
    label(info, Offset(9, size.height - 19), _green, force: true);
  }
}

/// Same licensed offline map for the role-protected situation overview.
Widget teamOfflineMap({
  required Offset center,
  required double zoom,
  required List<(Offset, String, bool)> markers,
  required void Function(Offset, double) onMove,
}) => FutureBuilder<_Atlas>(
  future: _Atlas.load(),
  initialData: _Atlas.cached,
  builder: (c, s) => s.hasData
      ? _OfflineMap(
          atlas: s.data!,
          center: center,
          zoom: zoom,
          markers: markers,
          me: null,
          onMove: onMove,
        )
      : SizedBox(
          height: 300,
          child: Center(
            child: s.hasError
                ? const Text('Karte nicht verfügbar')
                : const CircularProgressIndicator(),
          ),
        ),
);
