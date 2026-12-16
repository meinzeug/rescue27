part of 'village.dart';

Widget _emergency(BuildContext c) => FilledButton.icon(
  style: FilledButton.styleFrom(backgroundColor: const Color(0xff963b1d)),
  onPressed: () async {
    try {
      if (await launchUrl(
        Uri.parse('tel:112'),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (c.mounted) notice(c, 'Öffne die Telefon-App und wähle 112.');
  },
  icon: const Icon(Icons.phone_outlined),
  label: const Text('112 im Telefon öffnen'),
);

void openGuide(BuildContext c, String profile) {
  const base = 'https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/';
  Widget source(String title, String link) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(),
      const Text(
        'Deutschland · BBK · geprüft am 15.12.2026\nAllgemeine Vorsorge. Beachte aktuelle Anweisungen der örtlichen Einsatzkräfte.',
        style: _small,
      ),
      TextButton(
        onPressed: () async {
          try {
            if (await launchUrl(
              Uri.parse(base + link),
              mode: LaunchMode.externalApplication,
            )) {
              return;
            }
          } catch (_) {}
          if (c.mounted) notice(c, 'Quelle online nicht erreichbar.');
        },
        child: Text('BBK · $title ↗'),
      ),
    ],
  );
  _push(
    c,
    Scaffold(
      appBar: AppBar(title: const Text('Orientierung')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 30),
          children: [
            PreparednessLinks(profile),
            const SizedBox(height: 12),
            _box([
              _title('Bist du gerade in Sicherheit?'),
              const Text(
                'Achte auf deine eigene Sicherheit. Bei Brand oder medizinischem Notfall in Deutschland sofort 112 versuchen. Warte nicht auf das Funknetz der Gruppe.',
              ),
              const SizedBox(height: 12),
              _emergency(c),
              _title('Wenn der Notruf ausfällt'),
              const Text(
                'Nur wenn der Weg sicher ist, direkt Hilfe bei einer Polizeidienststelle oder einem Krankenhaus suchen. Achte auf örtliche Bekanntgaben.',
              ),
              HelpPoint(profile: profile),
              source(
                'In der Krise informiert sein',
                'In-der-Krise-informiert-sein/in-der-krise-informiert-sein_node.html',
              ),
            ], color: const Color(0xffffefdf)),
            _box([
              _title('Stromausfall'),
              const Text(
                'Halte Taschenlampe und Ersatzbatterien bereit. Nutze das Handy sparsam und lade es bei Bedarf mit einer Powerbank.\n\nHalte dich mit Kleidung und Decken warm. Schließe Türen und lüfte regelmäßig. Grills und Stromerzeuger niemals in Innenräumen nutzen. Es droht eine Kohlenmonoxidvergiftung.',
              ),
              source('Stromausfall', 'Stromausfall/stromausfall_node.html'),
            ]),
            _box([
              _title('Informationen prüfen'),
              const Text(
                'Höre Radio, etwa mit Batterie oder Kurbel. Achte auf Durchsagen von Einsatzkräften. Prüfe Quelle, Ort und Uhrzeit. Gib Informationen mit Sender und Zeitpunkt weiter und kennzeichne sie als weitergesagt.\n\nEine fehlende Verbindung ist keine amtliche Warnung. Auch die Rückkehr des Internets ist keine Entwarnung.',
              ),
              source(
                'In der Krise informiert sein',
                'In-der-Krise-informiert-sein/in-der-krise-informiert-sein_node.html',
              ),
            ]),
          ],
        ),
      ),
    ),
  );
}
