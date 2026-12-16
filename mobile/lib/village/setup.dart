part of 'village.dart';

void openSettings(BuildContext c, VillageSession s) =>
    _push(c, _Settings(session: s));

class _Settings extends StatefulWidget {
  const _Settings({required this.session, this.networkOnly = false});
  final VillageSession session;
  final bool networkOnly;
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  VillageSession get s => widget.session;
  MeshService get m => s.mesh;
  bool waiting = false;
  @override
  void initState() {
    super.initState();
    if (!widget.networkOnly) load();
  }

  Future<void> load() async {
    await s.mail?.sync();
    if (mounted) setState(() {});
  }

  Future<void> rename() async {
    String alias = s.alias;
    final value = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Dein Rufname'),
        content: TextFormField(
          initialValue: alias,
          maxLength: 40,
          onChanged: (v) => alias = v,
          decoration: const InputDecoration(
            labelText: 'Name auf neuen QR-Codes',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, alias.trim()),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    if (value == null || value.isEmpty) return;
    await m.rename(value);
    await vault.write(key: '${s.pref}alias', value: value);
    s.alias = value;
    if (mounted) setState(() {});
  }

  Future<void> select(String radio) async {
    if (waiting) return;
    setState(() => waiting = true);
    await _protect(context, () => s.radioMode(radio));
    if (mounted) setState(() => waiting = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.networkOnly ? 'RESCUE27-Netz' : 'Mein Dorf'),
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: m,
        builder: (c, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 30),
          children: [
            if (!widget.networkOnly)
              _box([
                Text(s.alias, style: Theme.of(c).textTheme.titleLarge),
                Text(
                  demo
                      ? 'Lokale Demo · Dieses Handy hat eigene Schlüssel. Rollen im Geräteverleih sind nur Beispieldaten.'
                      : 'Dein Rufname für bestätigte Funkkontakte.',
                  style: _small,
                ),
                if (demo || s.guest)
                  TextButton(
                    onPressed: rename,
                    child: const Text('Rufname ändern'),
                  ),
                _row(
                  Icons.qr_code_2,
                  'Handys verbinden',
                  'Persönliche QR-Codes vergleichen',
                  () => _pair(c, s),
                ),
                _row(
                  Icons.map_outlined,
                  'Karte und Anlaufstelle',
                  'Offline-Orte vorbereiten, Treffpunkt teilen',
                  () => s.map(c),
                ),
                _row(
                  Icons.shield_outlined,
                  'Orientierung',
                  'Hilfekarten des BBK',
                  () => openGuide(c, s.profile),
                ),
              ]),
            if (!widget.networkOnly) _title('RESCUE27-Netz'),
            const Text(
              'Nutze Bluetooth und WLAN für verschlüsselte Nachrichten. Freiwillige Zwischenhandys können sie weitertragen, ohne deine Kontakte zu sehen. Bei Internet kann eine freigegebene Brücke helfen.',
              style: _small,
            ),
            const SizedBox(height: 10),
            _box([
              Text(
                m.radioStatus,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Für zuverlässige Tests App geöffnet lassen. WLAN kann über einen gemeinsamen Router oder Hotspot auch ohne Internet funktionieren. Geräte im Gäste-WLAN sind oft voneinander getrennt.',
                style: _small,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final v in const {
                    'off': 'Aus',
                    'wifi': 'Nur WLAN',
                    'all': 'WLAN + Bluetooth',
                  }.entries)
                    ChoiceChip(
                      label: Text(v.value),
                      selected:
                          s.radio == v.key && (v.key == 'off' || m.active),
                      onSelected: waiting ? null : (_) => select(v.key),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Bei Ausfall und beim Öffnen des Dorfmodus gilt diese Auswahl automatisch. ${m.wifiAware ? 'Wi-Fi Aware wird unterstützt.' : 'Direktes WLAN ist zurzeit nicht bestätigt.'} Keine feste Reichweite.',
                style: _small,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: m.relay,
                title: const Text('Nachrichten weitertragen'),
                subtitle: const Text(
                  'Auch für unbekannte Teilnehmer. Nur verschlüsselte Umschläge, begrenzte Kopien, höchstens 24 Stunden auf diesem Handy. Der Inhalt bleibt privat.',
                ),
                onChanged: (v) =>
                    m.configure(relay: v, boost: v ? null : false),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: m.backgroundActive,
                title: const Text('Im Hintergrund verbinden'),
                subtitle: Text(
                  !m.active ? 'Aktiviere zuerst den Funk.' : m.backgroundStatus,
                ),
                onChanged: !m.active || m.atReserve
                    ? null
                    : (v) async {
                        await m.setBackground(v);
                        if (mounted) {
                          setState(() {});
                        }
                      },
              ),
              if (m.relay) ...[
                Text(
                  '${m.relayCount} fremde Sendungen im Zwischenspeicher.',
                  style: _small,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: m.boost,
                  title: const Text('Häufiger weiterleiten'),
                  subtitle: Text(
                    m.charging
                        ? 'Externe Stromversorgung erkannt.'
                        : 'Wirkt nur beim Laden.',
                  ),
                  onChanged: (v) => m.configure(boost: v),
                ),
              ],
              if (!demo && !s.guest && s.mail != null && m.relay)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: s.mail!.bridge.enabled,
                  title: const Text('Internetbrücke anbieten'),
                  subtitle: const Text(
                    'Nutzt auch WLAN über Starlink. Kann Datenvolumen verbrauchen. Keine Nachrichteninhalte im Klartext.',
                  ),
                  onChanged: (v) async {
                    await s.mail!.bridge.enable(v);
                    if (mounted) setState(() {});
                  },
                ),
              _title('Akkureserve · ${m.reserve} %'),
              Slider(
                value: m.reserve.toDouble(),
                min: 0,
                max: 95,
                divisions: 19,
                label: '${m.reserve} %',
                onChanged: (v) => m.configure(reserve: v.round()),
              ),
              Text(
                'Bei Erreichen der Reserve pausiert der Funk ohne externe Stromversorgung. ${m.battery < 0 ? 'Akkustand noch unbekannt.' : 'Aktuell ${m.battery} %.'}',
                style: _small,
              ),
            ]),
            if (!widget.networkOnly && s.mail != null) ...[
              _title('Freunde einladen'),
              const Text(
                'Erst wenn beide zustimmen, werden die Handys verbunden. Prüft den angezeigten Code auch persönlich.',
              ),
              if (s.mail!.warning != null) Text(s.mail!.warning!),
              for (final f in s.mail!.friends)
                SwitchListTile(
                  value: f['village'] == true,
                  title: Text(f['name']),
                  subtitle: Text(
                    f['mutual'] == true
                        ? 'Beide haben zugestimmt'
                        : f['invited'] == true
                        ? 'Möchte dich einladen'
                        : 'Zustimmung offen',
                  ),
                  onChanged: (v) async {
                    final ok = await s.mail!.toggle(f['uid'], v);
                    if (mounted) {
                      setState(() {});
                      if (!ok) {
                        notice(this.context, 'Verbindung zum Dienst prüfen.');
                      }
                    }
                  },
                ),
              TextButton(onPressed: load, child: const Text('Stand abrufen')),
            ],
            _title('Offline testen'),
            _box([
              _row(
                Icons.network_check,
                'Funkprobe',
                '${m.testsDelivered} von ${m.testsSent} bestätigt · Messungen ansehen',
                () => _push(c, _FieldTest(s)),
              ),
            ]),
            if (m.peers.isEmpty)
              const Text(
                'Verbinde zuerst zwei Handys per QR. Wähle auf beiden dieselbe Funkart und schalte für den Versuch mobile Daten aus.',
              ),
            for (final p in m.peers)
              _row(
                Icons.sensors,
                p.name,
                '${_seen(p)} · Testnachricht schreiben',
                () => _compose(c, s, 'test', target: p.id),
              ),
            if (!widget.networkOnly && s.mode.village) ...[
              const Divider(height: 30),
              if (!s.guest)
                OutlinedButton(
                  onPressed: s.showCatalog,
                  child: const Text('Geräte ansehen'),
                ),
              TextButton(
                onPressed: s.leave,
                child: const Text('Dorfmodus beenden'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

void _pair(BuildContext c, VillageSession s) => _push(c, _Pairing(session: s));

class _Pairing extends StatefulWidget {
  const _Pairing({required this.session});
  final VillageSession session;
  @override
  State<_Pairing> createState() => _PairingState();
}

class _PairingState extends State<_Pairing> {
  MeshService get m => widget.session.mesh;
  String? code;
  String? fingerprint;
  bool scan = false, reading = false, done = false, exercise = false;
  String next =
      'Ein Handy zeigt den QR-Code. Das andere scannt ihn und zeigt die Antwort zurück.';
  Future<void> inspect(String raw) async {
    if (reading || !mounted) return;
    setState(() {
      reading = true;
      scan = false;
    });
    try {
      final pair = m.inspect(raw);
      final allowed = await confirmAction(
        context,
        '${pair.name} verbinden?',
        pair.stage == 'invite'
            ? 'Zeige deine Antwort nur dieser Person. Sobald sie deine Antwort gescannt hat, vergleicht ihr auf beiden Handys den Prüfcode.'
            : 'Vergleicht diesen Prüfcode persönlich auf beiden Handys. Bestätige nur eine bekannte Person.\n\n${pair.fingerprint}\n\n${pair.stage == 'exercise' ? 'Übungsgerät · Beide müssen einander scannen.' : 'Es wird kein Gerätebestand freigegeben.'}',
        pair.stage == 'invite' ? 'Antwort zeigen' : 'Bestätigen',
      );
      if (!allowed || !mounted) return;
      final response = await m.confirm(pair);
      if (!mounted) return;
      setState(() {
        fingerprint = pair.fingerprint;
        if (pair.stage == 'exercise') {
          done = true;
          next =
              '${pair.name} lokal aufgenommen. Scannt auch in der anderen Richtung und vergleicht den Prüfcode.';
          return;
        }
        code = response;
        exercise = false;
        done = response == null;
        next = switch (pair.stage) {
          'invite' =>
            'Zeige die Antwort. Scanne danach den Abschlusscode des anderen Handys.',
          'reply' =>
            '${pair.name} aufgenommen. Lass das andere Handy diesen Abschlusscode scannen.',
          _ => 'Verbindung mit ${pair.name} bestätigt.',
        };
      });
    } catch (_) {
      if (mounted) {
        notice(
          context,
          'Kein gültiger persönlicher Dorfcode. Bitte prüfe Reihenfolge und Gültigkeit.',
        );
      }
    } finally {
      if (mounted) setState(() => reading = false);
    }
  }

  Future<void> input() async {
    var raw = '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Dorfcode eingeben'),
        content: TextField(maxLines: 3, onChanged: (v) => raw = v),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, raw.trim()),
            child: const Text('Prüfen'),
          ),
        ],
      ),
    );
    if (result != null) await inspect(result);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Handys verbinden')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
        children: [
          _title(widget.session.alias),
          Text(next),
          const SizedBox(height: 12),
          if (fingerprint != null)
            _box([
              const Text('Gemeinsamer Prüfcode'),
              Text(
                fingerprint!,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 23,
                  letterSpacing: 1.6,
                ),
              ),
            ], color: _mint),
          if (scan) ...[
            AspectRatio(
              aspectRatio: 1,
              child: MobileScanner(
                onDetect: (capture) {
                  final raw = capture.barcodes.firstOrNull?.rawValue;
                  if (raw != null && scan) inspect(raw);
                },
                errorBuilder: (_, _) => const Center(
                  child: Text(
                    'Kamera nicht verfügbar. Verwende die Codeeingabe.',
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => scan = false),
              child: const Text('Kamera schließen'),
            ),
          ] else if (code != null) ...[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: QrImageView(
                    data: code!,
                    backgroundColor: Colors.white,
                    padding: const EdgeInsets.all(18),
                    semanticsLabel: 'Persönlicher Dorfcode',
                  ),
                ),
              ),
            ),
            Text(
              exercise
                  ? 'Übungsgruppe · 10 Minuten zum gegenseitigen Scannen'
                  : 'Einmaliger Dorfcode · 10 Minuten gültig',
              style: _small,
              textAlign: TextAlign.center,
            ),
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code!));
                if (context.mounted) {
                  notice(
                    context,
                    'Dorfcode kopiert. Nur persönlich austauschen.',
                  );
                }
              },
              child: const Text('Code kopieren'),
            ),
          ] else if (!done) ...[
            FilledButton.icon(
              onPressed: () => setState(() => code = m.invitation()),
              icon: const Icon(Icons.qr_code),
              label: const Text('Persönlichen QR zeigen'),
            ),
            if (demo)
              TextButton(
                onPressed: () => setState(() {
                  exercise = true;
                  code = m.exerciseCode();
                  next =
                      'Jedes Übungshandy zeigt seinen eigenen QR. Scannt euch gegenseitig und vergleicht die Prüfcodes.';
                }),
                child: const Text('Übungsgruppe mit mehreren Handys'),
              ),
          ],
          if (!scan) ...[
            OutlinedButton.icon(
              onPressed: reading ? null : () => setState(() => scan = true),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Dorfcode scannen'),
            ),
            TextButton(onPressed: input, child: const Text('Code eingeben')),
          ],
          if (done || fingerprint != null)
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fertig'),
            ),
          if (widget.session.radio == 'off')
            TextButton(
              onPressed: () => openSettings(context, widget.session),
              child: const Text('Lokalen Funk einrichten'),
            ),
        ],
      ),
    ),
  );
}
