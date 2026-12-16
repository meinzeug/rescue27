part of 'desk.dart';

class DeskPlace {
  const DeskPlace(
    this.event,
    this.mine,
    this.name,
    this.fix,
    this.point,
    this.meeting,
  );
  final MeshEvent event;
  final bool mine, meeting;
  final String name;
  final PlaceFix? fix;
  final Offset? point;
}

/// Derive a transient view from the signed local recipient copies. Never
/// persist a separate track, an atlas viewport or any location in team data.
List<DeskPlace> currentDeskPlaces(MeshService mesh, DateTime now) {
  final latest = <(String, String), MeshEvent>{};
  final contacts = mesh.peers.map((p) => p.id).toSet();
  for (final e in mesh.events) {
    if (e.kind != 'location' ||
        !e.expires.isAfter(now) ||
        e.created.isAfter(now.add(const Duration(minutes: 5)))) {
      continue;
    }
    final mine = e.author == mesh.id;
    if (mine
        ? !contacts.contains(e.recipient)
        : e.recipient != mesh.id || !contacts.contains(e.author)) {
      continue;
    }
    final key = (e.author, e.recipient);
    if (latest[key]?.created.isAfter(e.created) != true) latest[key] = e;
  }
  final rows = <DeskPlace>[];
  for (final e in latest.values) {
    if (e.revoked || e.data['desk'] != true) continue;
    final mine = e.author == mesh.id;
    final meeting = e.data['mode'] == 'meeting';
    final fix = PlaceFix.parse(e.data);
    final point = meeting
        ? meetingPoint(e.data)
        : fix?.validAt(now) == true
        ? fix!.point
        : null;
    // Keep outgoing grants revocable even when their measurement is stale.
    if (!mine && !meeting && point == null) continue;
    if (meeting && e.data['text'] is! String) continue;
    rows.add(
      DeskPlace(
        e,
        mine,
        nameFor(mesh, mine ? e.recipient : e.author),
        fix,
        point,
        meeting,
      ),
    );
  }
  rows.sort((a, b) => a.name.compareTo(b.name));
  return rows;
}

extension _DeskPlaces on _TeamDeskState {
  Future<void> revoke(DeskPlace p) async {
    if (!p.mine || !allowed) return;
    final e = p.event;
    try {
      final sharing = LocationSharing.of(mesh);
      if (sharing != null) {
        // A withdrawal must also stop the next scheduled measurement.
        await sharing.revoke(e.recipient);
      } else {
        await mesh.send(
          recipients: [e.recipient],
          kind: 'location',
          id: e.id,
          version: e.version + 1,
          revoked: true,
          data: {},
          ttl: const Duration(hours: 2),
        );
      }
      toast(
        'Widerruf vorgemerkt. Er wirkt nach Zustellung, spätestens beim Ablauf der Freigabe.',
      );
    } catch (_) {
      toast(
        'Widerruf fehlgeschlagen. Prüfe deine Freigaben unter „Karte und Orte“.',
      );
    }
  }

  List<Widget> _locations() {
    final rows = currentDeskPlaces(mesh, DateTime.now());
    final incoming = rows.where((p) => !p.mine).toList();
    final own = rows.where((p) => p.mine);
    final pins = [
      for (final p in incoming)
        if (p.point != null) (p.point!, p.name, p.meeting),
    ];
    Widget card(DeskPlace p) {
      final e = p.event, fix = p.fix;
      final precise = e.data['mode'] == 'exact';
      return _panel([
        Text(p.mine ? 'An ${p.name}' : p.name, style: _strong),
        const SizedBox(height: 8),
        if (p.meeting) ...[
          Text(e.data['text']),
          Text(
            'Treffpunkt · Angegeben am ${_time(e.created.millisecondsSinceEpoch)}',
            style: _small,
          ),
        ] else if (fix != null) ...[
          Text(
            '${precise ? 'Position' : 'Grober Bereich'} · ±${fix.accuracy.ceil()} m',
          ),
          Text(
            'Messung · ${_time(fix.measured.millisecondsSinceEpoch)}',
            style: _small,
          ),
          if (p.point == null)
            const Text('Messung nicht mehr aktuell.', style: _small),
        ],
        if (p.point != null && (precise || p.meeting))
          Text(
            '${p.point!.dy.toStringAsFixed(5)}°, ${p.point!.dx.toStringAsFixed(5)}°',
            style: _small,
          ),
        if (p.mine && LocationSharing.of(mesh)?.ongoing(e.recipient) == true)
          _badge('Laufende Freigabe · bis zum Widerruf', attention: true),
        Text(
          'Diese Meldung verfällt am ${_time(e.expires.millisecondsSinceEpoch)}',
          style: _small,
        ),
        if (p.mine)
          TextButton.icon(
            onPressed: () => revoke(p),
            icon: const Icon(Icons.location_off_outlined),
            label: const Text('Freigabe widerrufen'),
          )
        else if (p.point != null)
          TextButton.icon(
            onPressed: () {
              _move(
                p.point!,
                precise
                    ? 800.0
                    : p.meeting
                    ? 150.0
                    : 25.0,
              );
              final c = mapKey.currentContext;
              if (c != null) {
                Scrollable.ensureVisible(
                  c,
                  duration: const Duration(milliseconds: 200),
                );
              }
            },
            icon: const Icon(Icons.zoom_in),
            label: Text(precise ? 'Genau heranzoomen' : 'Auf Karte zeigen'),
          ),
      ]);
    }

    return [
      _heading('Freigegebene Orte'),
      const Text(
        'Nur für dich und ausdrücklich fürs Lagezentrum freigegeben. Keine Weitergabe an das Team. Messungen verschwinden nach zehn Minuten oder früher bei Ablauf.',
        style: _small,
      ),
      const SizedBox(height: 14),
      if (pins.isNotEmpty) ...[
        KeyedSubtree(
          key: mapKey,
          child: teamOfflineMap(
            center: center,
            zoom: zoom,
            markers: pins,
            onMove: _move,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Offlinekarte · Natural Earth und GeoNames, CC BY. Nur zur Übersicht, ohne Straßen oder Routen.',
          style: _small,
        ),
      ] else
        _hint(
          Icons.location_off_outlined,
          incoming.isEmpty
              ? 'Noch keine aktuellen Freigaben für dieses Gerät.'
              : 'Die Treffpunkte wurden ohne Kartenmarkierung geteilt.',
        ),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: widget.openPlaces,
        icon: const Icon(Icons.share_location),
        label: const Text('Karte und Orte öffnen'),
      ),
      if (own.isNotEmpty) ...[
        _heading('Deine Freigaben'),
        for (final p in own) card(p),
      ],
      if (incoming.isNotEmpty) ...[
        _heading('Für dich freigegeben'),
        for (final p in incoming) card(p),
      ],
    ];
  }
}
