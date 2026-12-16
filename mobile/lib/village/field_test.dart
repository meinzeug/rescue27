part of 'village.dart';

/// Uses only local timestamps of the sender. Clocks on two different phones
/// can differ, so a one-way delay or a distance cannot be derived from this.
String receiptDelay(MeshEvent event) {
  final at = event.acknowledgedAt;
  if (at == null || at.isBefore(event.created)) return 'Zeit unbekannt';
  final delta = at.difference(event.created);
  if (delta.inMinutes >= 1) {
    return '${delta.inMinutes} min ${delta.inSeconds % 60} s';
  }
  return '${(delta.inMilliseconds / 1000).toStringAsFixed(1).replaceFirst('.', ',')} s';
}

class _FieldTest extends StatelessWidget {
  const _FieldTest(this.s);
  final VillageSession s;
  @override
  Widget build(BuildContext context) {
    final mesh = s.mesh;
    return Scaffold(
      appBar: AppBar(title: const Text('Funkprobe')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: mesh,
          builder: (c, _) {
            final tests =
                mesh.events
                    .where(
                      (e) =>
                          e.author == mesh.id && e.kind == 'test' && !e.revoked,
                    )
                    .toList()
                  ..sort((a, b) => b.created.compareTo(a.created));
            final delivered = tests
                .where((e) => e.status == 'Zugestellt')
                .length;
            final percent = tests.isEmpty ? 0.0 : delivered / tests.length;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 30),
              children: [
                _box([
                  const Text(
                    'LOKALE TESTSENDUNGEN',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.6,
                      color: _muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '$delivered von ${tests.length} bestätigt',
                    style: Theme.of(c).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: percent,
                    minHeight: 9,
                    borderRadius: BorderRadius.circular(9),
                    backgroundColor: Colors.white,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    mesh.radioStatus,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    mesh.active
                        ? '${mesh.atReserve
                              ? 'Reserve erreicht'
                              : mesh.boosted
                              ? 'Verstärkte Suche'
                              : mesh.savingPower
                              ? 'Sparbetrieb'
                              : 'Normalbetrieb'} · Suchintervall ${mesh.searchIntervalSeconds} s'
                        : 'Wähle unter „Mein Dorf“ einen Funkweg.',
                    style: _small,
                  ),
                  Text(
                    '${mesh.relayCount} fremde Sendungen zwischengespeichert',
                    style: _small,
                  ),
                ], color: _mint),
                _box([
                  _title('Zwischen zwei Häusern'),
                  const Text(
                    '1. Verbindet eure Handys vorab per QR. Schaltet mobile Daten aus und lasst die App geöffnet.\n\n2. Testet zuerst am selben Ort. Probiert danach die Fensterplätze aus. Stellt die Handys sicher im Innenraum auf.\n\n3. Schickt je einen Test in beide Richtungen. Nur die Bestätigung des Zielhandys zählt.',
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Kein Versand über den Onlinedienst. Für einen reinen Direktversuch müssen andere Handys ihre Weiterleitung ausschalten. Funkreichweite hängt von den Geräten und der Umgebung ab.',
                    style: _small,
                  ),
                ]),
                _title('Test an ein Handy senden'),
                if (mesh.peers.isEmpty)
                  _row(
                    Icons.qr_code_2,
                    'Zuerst verbinden',
                    'Persönliche QR-Codes',
                    () => _pair(c, s),
                  ),
                for (final peer in mesh.peers)
                  _row(
                    Icons.sensors,
                    peer.name,
                    _seen(peer),
                    () => _compose(c, s, 'test', target: peer.id),
                  ),
                if (tests.isNotEmpty) ...[
                  _title('Zeit bis zur Bestätigung'),
                  const Text(
                    'Gemessen ab dem Speichern auf deinem Handy, einschließlich Wartezeit und Rückweg. Der aktuell angezeigte Funkweg kann sich inzwischen geändert haben.',
                    style: _small,
                  ),
                  const SizedBox(height: 10),
                  for (final e in tests.take(30))
                    _box([
                      Text(
                        nameFor(mesh, e.recipient),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text('${_time(e.created)} · ${e.status}'),
                      if (e.status == 'Zugestellt')
                        Text(
                          receiptDelay(e),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: _forest,
                            fontSize: 20,
                          ),
                        ),
                    ]),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
