// Freie Auswahl für rescue27. Die Quellen belegen die Vorsorgethemen.
// Produktbeispiele und Gruppierung stammen aus der App. Keine Sollmengen.
(function (root) {
  'use strict';

  const vorsorge = 'https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/';
  const vorbereiten = vorsorge + 'So-koennen-Sie-sich-vorbereiten/';
  const mediathek = 'https://www.bbk.bund.de/SharedDocs/Downloads/DE/Mediathek/Publikationen/Buergerinformationen/';
  const sources = [
    {
      id: 'bbk_kompakt',
      title: 'BBK · Kompakt-Checklisten zur Vorsorge (2026)',
      url: vorsorge + 'Ratgeber-Checkliste/Kompakt-Checklisten/kompakt-checklisten.html',
    },
    {
      id: 'bbk_vorrat',
      title: 'BBK · Essen und Trinken bevorraten',
      url: vorbereiten + 'Bevorraten/bevorraten.html',
    },
    {
      id: 'bbk_strom',
      title: 'BBK · Stromausfall – Vorsorge und Selbsthilfe (PDF)',
      url: mediathek + 'stromausfall-vorsorge-selbsthilfe.pdf?__blob=publicationFile&v=12#page=8',
    },
    {
      id: 'bbk_hygiene',
      title: 'BBK · Hygiene in Notsituationen',
      url: vorsorge + 'Gesundheit-und-Hygiene/Hygiene-in-Notsituationen/hygiene-in-notsituationen.html',
    },
    {
      id: 'bbk_apotheke',
      title: 'BBK · Die Hausapotheke',
      url: vorbereiten + 'Hausapotheke/hausapotheke_node.html',
    },
    {
      id: 'bbk_hilfen',
      title: 'BBK · Vorsorgen für Krisen und Katastrophen, S. 8–9 (PDF)',
      url: mediathek + 'Ratgeber/BBK-Vorsorgen-fuer-Krisen-und-Katastrophen.pdf?__blob=publicationFile&v=44#page=10',
    },
    {
      id: 'bbk_gepaeck',
      title: 'BBK · Notgepäck',
      url: vorbereiten + 'Notgepaeck/notgepaeck_node.html',
    },
    {
      id: 'bbk_ratgeber',
      title: 'BBK · Ratgeber und Checklisten für Krisen und Katastrophen',
      url: vorsorge + 'Ratgeber-Checkliste/ratgeber-checkliste_node.html',
    },
  ];

  function item(id, name, unit, category, product) {
    const entry = { id, name, unit, category };
    if (product) entry.product = product;
    return entry;
  }

  const groups = [
    {
      id: 'getraenke',
      title: 'Trinkwasser und Getränke',
      source: 'bbk_vorrat',
      tips: [
        'Plane zuerst für drei Tage. Wenn es für euch passt, erweitere den Vorrat nach und nach auf zehn Tage. Nimm beim normalen Einkauf etwas zusätzlich mit.',
        'Berücksichtige neben dem Trinken auch das Wasser, das du für eure Mahlzeiten brauchst.',
        'Wähle Gebinde, die ihr gut tragen und öffnen könnt. Lagere sie kühl und vor Sonne geschützt.',
        'Saft ist ein optionales Beispiel für Abwechslung. In der App zählt nur Trinkwasser zur Wasserreserve.',
      ],
      items: [
        item('water', 'Trinkwasser', 'Flaschen', 'Wasser', 'water'),
        item('saft', 'Haltbarer Fruchtsaft', 'Packungen', 'Essen'),
        item('trinkkanister', 'Lebensmittelechter Trinkwasserkanister', 'Stück', 'Ausrüstung'),
      ],
    },
    {
      id: 'fruehstueck',
      title: 'Frühstück und Zwischenmahlzeiten',
      source: 'bbk_vorrat',
      tips: [
        'Diese Beispiele aus dem App-Katalog setzen die BBK-Empfehlung für haltbare, vertraute Lebensmittel um.',
        'Stell ein Frühstück zusammen, das ohne Herd funktioniert. Prüfe dabei Allergien und Unverträglichkeiten.',
        'Wähle bei Milch und Obst kleine Packungen, die ihr nach dem Öffnen direkt aufbrauchen könnt.',
      ],
      items: [
        item('oats', 'Zarte Haferflocken', 'Packungen', 'Essen', 'oats'),
        item('milk', 'H-Vollmilch', 'Päckchen', 'Essen', 'milk'),
        item('fruit', 'Apfelmark', 'Packungen', 'Essen', 'fruit'),
        item('crisp', 'Knäckebrot', 'Packungen', 'Essen', 'crisp'),
        item('driedfruit', 'Trockenfrüchte', 'Packungen', 'Essen', 'driedfruit'),
        item('nuts', 'Nussmischung', 'Packungen', 'Essen', 'nuts'),
      ],
    },
    {
      id: 'kalte_kueche',
      title: 'Mahlzeiten ohne Strom',
      source: 'bbk_vorrat',
      tips: [
        'Teste einen Tag lang, ob alle im Haushalt mit dem geplanten Essen zurechtkommen. Ergänze, was euch fehlt, und ersetze, was ihr nicht mögt.',
        'Die Auswahl zeigt, wie du die BBK-Empfehlung mit konkreten Lebensmitteln umsetzen kannst. Kombiniere etwa Brot, Hülsenfrüchte und Gemüse.',
        'Prüfe auf dem Etikett, ob du den Inhalt kalt essen kannst. Teste den Handöffner an euren Dosen.',
        'Stelle neue Vorräte nach hinten und verbrauche die älteren beim nächsten passenden Essen.',
      ],
      items: [
        item('bread', 'Haltbares Vollkornbrot', 'Packungen', 'Essen', 'bread'),
        item('chickpeas', 'Kichererbsen', 'Dosen', 'Essen', 'chickpeas'),
        item('vegetables', 'Erbsen und Möhren', 'Dosen', 'Essen', 'vegetables'),
        item('linsen', 'Verzehrfertige Linsen', 'Dosen', 'Essen'),
        item('aufstrich', 'Haltbarer Gemüseaufstrich', 'Gläser', 'Essen'),
        item('opener', 'Dosenöffner', 'Stück', 'Ausrüstung', 'opener'),
      ],
    },
    {
      id: 'stromausfall',
      title: 'Licht und Stromreserve',
      source: 'bbk_strom',
      tips: [
        'Lege die Taschenlampe so ab, dass alle sie auch im Dunkeln finden. Eine Stirnlampe hält die Hände frei.',
        'Vergleiche die Batteriegrößen mit Lampe und Radio. Teste die Powerbank mit eurem Ladekabel und lade sie regelmäßig nach.',
      ],
      items: [
        item('torch', 'Taschenlampe', 'Stück', 'Ausrüstung', 'torch'),
        item('stirnlampe', 'Stirnlampe', 'Stück', 'Ausrüstung'),
        item('batteries', 'Ersatzbatterien', 'Sets', 'Ausrüstung', 'batteries'),
        item('powerbank', 'Powerbank', 'Stück', 'Ausrüstung', 'powerbank'),
        item('ladekabel', 'Passendes Ladekabel fürs Handy', 'Stück', 'Ausrüstung'),
      ],
    },
    {
      id: 'nachrichten',
      title: 'Warnungen und Kontakte',
      source: 'bbk_kompakt',
      tips: [
        'Teste ein Radio, das auch ohne Steckdose und Internet läuft. Notiere die Frequenz eines regionalen Senders.',
        'Schreibe wichtige Rufnummern und euren Treffpunkt auf Papier. Bewahre die Liste geschützt beim Radio auf.',
        'Richte zusätzlich die Warn-App NINA für eure Orte ein, solange das Netz verfügbar ist.',
      ],
      items: [
        item('radio', 'Notfallradio', 'Stück', 'Ausrüstung', 'radio'),
        item('kontaktliste', 'Kontaktliste auf Papier', 'Exemplare', 'Ausrüstung'),
        item('notizblock', 'Notizblock', 'Stück', 'Ausrüstung'),
        item('bleistift', 'Bleistift', 'Stück', 'Ausrüstung'),
      ],
    },
    {
      id: 'waerme',
      title: 'Wenn die Heizung ausfällt',
      source: 'bbk_strom',
      tips: [
        'Prüfe zuerst, welche warmen Sachen ihr schon habt. Pullover und dicke Socken sind Beispiele für zusätzliche Schichten.',
        'Halte Decken für alle griffbereit. Benutze niemals einen Grill oder einen Außenkocher zum Heizen in der Wohnung.',
      ],
      items: [
        item('decke', 'Warme Decke', 'Stück', 'Ausrüstung'),
        item('schlafsack', 'Schlafsack', 'Stück', 'Ausrüstung'),
        item('pullover', 'Warmer Pullover', 'Stück', 'Ausrüstung'),
        item('socken', 'Dicke Socken', 'Paare', 'Ausrüstung'),
      ],
    },
    {
      id: 'koerperpflege',
      title: 'Körperpflege bei Wasserknappheit',
      source: 'bbk_hygiene',
      tips: [
        'Prüfe im Bad, was jede Person täglich braucht. Ergänze bei Bedarf eure gewohnten Pflegeprodukte.',
        'Halte für Zeiten mit wenig Wasser auch Produkte bereit, die ohne Ausspülen auskommen.',
      ],
      items: [
        item('soap', 'Handseife', 'Stück', 'Hygiene', 'soap'),
        item('zahnbuerste', 'Zahnbürste', 'Stück', 'Hygiene'),
        item('zahnpasta', 'Zahnpasta', 'Tuben', 'Hygiene'),
        item('feuchttuecher', 'Feuchttücher', 'Packungen', 'Hygiene'),
        item('trockenshampoo', 'Trockenshampoo', 'Packungen', 'Hygiene'),
        item('binden', 'Menstruationsbinden', 'Packungen', 'Hygiene'),
        item('tampons', 'Tampons', 'Packungen', 'Hygiene'),
      ],
    },
    {
      id: 'sanitaer',
      title: 'Toilette, Wäsche und Reinigung',
      source: 'bbk_kompakt',
      tips: [
        'Kennzeichne Behälter für Brauchwasser deutlich und stelle sie getrennt vom Trinkwasser ab.',
        'Überlege vorab, welche Toilettenlösung bei ausgefallener Spülung vor Ort praktikabel ist. Beachte örtliche Hinweise zur Entsorgung.',
      ],
      items: [
        item('paper', 'Toilettenpapier', 'Packungen', 'Hygiene', 'paper'),
        item('bags', 'Müllbeutel', 'Rollen', 'Hygiene', 'bags'),
        item('campingtoilette', 'Campingtoilette', 'Stück', 'Hygiene'),
        item('haushaltspapier', 'Küchenpapier', 'Rollen', 'Hygiene'),
        item('haushaltshandschuhe', 'Haushaltshandschuhe', 'Paare', 'Hygiene'),
        item('waschmittel', 'Waschmittel', 'Packungen', 'Hygiene'),
        item('brauchwasser', 'Brauchwasser zum Waschen und Putzen', 'Liter', 'Hygiene'),
        item('brauchwasserbehaelter', 'Behälter für Brauchwasser', 'Stück', 'Ausrüstung'),
      ],
    },
    {
      id: 'hausapotheke',
      title: 'Hausapotheke und Erste Hilfe',
      source: 'bbk_apotheke',
      tips: [
        'Sieh zuerst im Verbandkasten nach. Ergänze die Einzelartikel nur dort, wo etwas fehlt oder abgelaufen ist.',
        'Besprich deinen persönlichen Arzneimittelbedarf mit Praxis oder Apotheke. Beachte die Lagerhinweise und sichere Medikamente vor Kindern.',
        'Bewahre die Packungsbeilagen auf und prüfe regelmäßig die Verfallsdaten.',
      ],
      items: [
        item('firstaid', 'Verbandkasten', 'Sets', 'Gesundheit', 'firstaid'),
        item('pflaster', 'Wundpflaster', 'Packungen', 'Gesundheit'),
        item('kompressen', 'Sterile Wundkompressen', 'Packungen', 'Gesundheit'),
        item('mullbinden', 'Mullbinden', 'Rollen', 'Gesundheit'),
        item('verbandtuch', 'Verbandtuch für Brandwunden', 'Stück', 'Gesundheit'),
        item('handschuhe', 'Medizinische Einmalhandschuhe', 'Paare', 'Gesundheit'),
        item('wunddesinfektion', 'Wunddesinfektionsmittel', 'Flaschen', 'Gesundheit'),
        item('thermometer', 'Fieberthermometer', 'Stück', 'Gesundheit'),
        item('kuehlkompresse', 'Kühlkompresse', 'Stück', 'Gesundheit'),
        item('pinzette', 'Pinzette', 'Stück', 'Gesundheit'),
        item('verbandsschere', 'Verbandsschere', 'Stück', 'Gesundheit'),
        item('arzneimittel', 'Persönlich benötigte Medikamente', 'Packungen', 'Gesundheit'),
      ],
    },
    {
      id: 'hilfsmittel',
      title: 'Persönliche Hilfsmittel und Pflege',
      source: 'bbk_hilfen',
      tips: [
        'Geht gemeinsam einen Alltag ohne Netzstrom durch. Klärt bei lebenswichtigen Geräten vorab mit dem Versorgungsteam, welche Ersatzversorgung nötig ist.',
        'Prüfe die Anschlüsse und Batterietypen der Hilfsmittel. Halte den aktuellen Medikationsplan auch auf Papier bereit.',
      ],
      items: [
        item('ersatzbrille', 'Ersatzbrille', 'Stück', 'Gesundheit'),
        item('hoerbatterien', 'Hörgerätebatterien', 'Packungen', 'Gesundheit'),
        item('hilfsakku', 'Passender Ersatzakku für ein Hilfsmittel', 'Stück', 'Gesundheit'),
        item('hilfslader', 'Ersatzladegerät für ein Hilfsmittel', 'Stück', 'Gesundheit'),
        item('medikationsplan', 'Aktueller Medikationsplan', 'Exemplare', 'Gesundheit'),
        item('notfallausweis', 'Persönlicher Notfallausweis', 'Stück', 'Gesundheit'),
      ],
    },
    {
      id: 'kinder',
      title: 'Babys und kleine Kinder',
      source: 'bbk_ratgeber',
      tips: [
        'Passe diese Beispiele an Alter und Alltag eures Kindes an. Prüfe bei Babynahrung, was ihr zur sicheren Zubereitung laut Packung braucht.',
        'Kontrolliere beim nächsten Größenwechsel auch Windeln und Wechselwäsche im Notgepäck.',
        'Eine geschützte Kontaktkarte kann Helfenden die Suche nach Bezugspersonen erleichtern. Lege sie dem Kind ins Gepäck.',
      ],
      items: [
        item('babynahrung', 'Gewohnte, altersgerechte Babynahrung', 'Packungen', 'Essen'),
        item('windeln', 'Windeln in passender Größe', 'Packungen', 'Hygiene'),
        item('wechselwaesche_kind', 'Wechselwäsche fürs Kind', 'Sets', 'Ausrüstung'),
        item('brustbeutel', 'Brustbeutel für die Kontaktkarte', 'Stück', 'Ausrüstung'),
      ],
    },
    {
      id: 'haustiere',
      title: 'Haus- und Assistenztiere',
      source: 'bbk_vorrat',
      tips: [
        'Plane das gewohnte Futter und zusätzliches Trinkwasser für jedes Tier ein. Futter zählt hier zum Tierbedarf und bleibt aus der Kalorienbilanz für Menschen heraus.',
        'Napf, Leine, Box und Streu sind praktische Ergänzungen der App. Wähle passend zur Tierart aus, was ihr auch unterwegs braucht.',
      ],
      items: [
        item('tierfutter', 'Gewohntes Tierfutter', 'Packungen', 'Ausrüstung'),
        item('tiernapf', 'Trinknapf für Tiere', 'Stück', 'Ausrüstung'),
        item('tierleine', 'Leine', 'Stück', 'Ausrüstung'),
        item('tierbox', 'Transportbox für Tiere', 'Stück', 'Ausrüstung'),
        item('katzenstreu', 'Katzenstreu', 'Säcke', 'Hygiene'),
      ],
    },
    {
      id: 'notgepaeck',
      title: 'Notgepäck zum Mitnehmen',
      source: 'bbk_gepaeck',
      tips: [
        'Packe zur Probe und gehe mit dem Rucksack ein Stück zu Fuß. Lass Platz für persönlich benötigte Medikamente und wichtige Unterlagen.',
        'Ergänze Verpflegung, Wasser, Licht und Radio aus den anderen Gruppen. So erkennst du, was du bereits hast.',
        'Prüfe bei jedem Jahreszeitenwechsel, ob Schuhe und Kleidung noch passen.',
      ],
      items: [
        item('rucksack', 'Tragbarer Rucksack', 'Stück', 'Ausrüstung'),
        item('regenjacke', 'Regenjacke', 'Stück', 'Ausrüstung'),
        item('schuhe', 'Feste Schuhe', 'Paare', 'Ausrüstung'),
        item('wechselkleidung', 'Wechselkleidung', 'Sets', 'Ausrüstung'),
        item('arbeitshandschuhe', 'Arbeitshandschuhe', 'Paare', 'Ausrüstung'),
        item('trinkflasche', 'Wiederbefüllbare Trinkflasche', 'Stück', 'Ausrüstung'),
        item('geschirr', 'Leichtes Essgeschirr', 'Sets', 'Ausrüstung'),
        item('besteck', 'Besteck für unterwegs', 'Sets', 'Ausrüstung'),
        item('sonnenhut', 'Sonnenhut', 'Stück', 'Ausrüstung'),
        item('sonnencreme', 'Sonnencreme', 'Tuben', 'Gesundheit'),
      ],
    },
    {
      id: 'unterlagen',
      title: 'Unterlagen und Bargeld',
      source: 'bbk_ratgeber',
      tips: [
        'Bündle schwer ersetzbare Unterlagen in einer geschützten Mappe. Vereinbare im Haushalt, wer sie im Notfall mitnimmt.',
        'Bewahre Kopien sicher und räumlich getrennt auf. Eine geschützte digitale Kopie ist eine weitere Möglichkeit.',
        'Halte Bargeld in kleinen Scheinen und Münzen bereit, falls Kartenzahlungen ausfallen. Trage hier keine Beträge oder Aufbewahrungsorte ein.',
      ],
      items: [
        item('dokumentenmappe', 'Wasserdichte Dokumentenmappe', 'Stück', 'Ausrüstung'),
        item('kopien', 'Sicherungskopien wichtiger Unterlagen', 'Sets', 'Ausrüstung'),
        item('usb_stick', 'USB-Stick für gesicherte Dokumentenkopien', 'Stück', 'Ausrüstung'),
        item('barreserve', 'Bargeldreserve', 'Umschläge', 'Ausrüstung'),
      ],
    },
    {
      id: 'brandschutz',
      title: 'Brandschutz zu Hause',
      source: 'bbk_kompakt',
      tips: [
        'Prüfe nach Herstellerangaben, ob eure Melder funktionieren. Rauchwarnmelder und Kohlenmonoxidmelder erfüllen unterschiedliche Aufgaben.',
        'Lass dich bei der Auswahl eines geeigneten Feuerlöschers beraten. Besprich mit allen den Fluchtweg und den Treffpunkt draußen.',
      ],
      items: [
        item('rauchwarnmelder', 'Rauchwarnmelder', 'Stück', 'Ausrüstung'),
        item('co_melder', 'Kohlenmonoxidmelder', 'Stück', 'Ausrüstung'),
        item('feuerloescher', 'Feuerlöscher', 'Stück', 'Ausrüstung'),
      ],
    },
  ];

  const data = { sources, groups };
  root.BBK_DATA = data;
  if (typeof module !== 'undefined' && module.exports) module.exports = data;
})(globalThis);
