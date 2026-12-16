// BBK: https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/So-koennen-Sie-sich-vorbereiten/Bevorraten/bevorraten_node.html
// BLE: https://www.ernaehrungsvorsorge.de/private-vorsorge/notvorrat/vorratstabelle/
// The basket, pack sizes and four stages are app examples, not official allocations.
(function (root) {
  'use strict';

  const water = {
    id: 'water',
    name: 'Trinkwasser',
    category: 'Wasser',
    unit: 'Flaschen',
    pack: '1,5 l',
    liters: 1.5,
    kcal: 0,
    hint: 'Sechs Flaschen ergeben 9 l. Fürs Trinken und Kochen sind zusammen 2 l pro Person und Tag eingeplant. Brauchwasser separat vorsehen.',
  };

  // Energy per retail unit (estimated), then the fraction of a pack per person-day.
  // For tinned vegetables and pulses, use the edible weight after draining.
  const basket = [
    [
      'oats',
      'Zarte Haferflocken',
      'Packungen',
      '500 g',
      1850,
      100 / 500,
      'Für kaltes Müsli geeignete Flocken wählen. Mit Milch oder Trinkwasser anrühren und frisch essen.',
    ],
    [
      'milk',
      'H-Vollmilch',
      'Päckchen',
      '200 ml',
      128,
      1,
      'Kleine, ungekühlt haltbare Trinkpäckchen wählen. Ohne Kühlung sofort ganz verbrauchen.',
    ],
    [
      'fruit',
      'Apfelmark',
      'Packungen',
      '4 × 100 g',
      200,
      1 / 4,
      'Ungekühlt haltbare Portionsbecher eignen sich gut für Müsli. Birnenmark bringt Abwechslung.',
    ],
    [
      'bread',
      'Haltbares Vollkornbrot',
      'Packungen',
      '250 g',
      510,
      150 / 250,
      'Brot in Dose oder Folie wählen. Auf lange Resthaltbarkeit und kleine Einzelpackungen achten.',
    ],
    [
      'crisp',
      'Knäckebrot',
      'Packungen',
      '250 g',
      865,
      100 / 250,
      'Trocken und gut verschlossen aufbewahren. Passt zu Fisch, Hülsenfrüchten oder Nussmus.',
    ],
    [
      'chickpeas',
      'Kichererbsen',
      'Dosen',
      '240 g abgetropft',
      250,
      1 / 2,
      'Verzehrfertig gegart kaufen. Für einen Brotaufstrich mit der Gabel zerdrücken. Auch Bohnen oder Linsen passen.',
    ],
    [
      'vegetables',
      'Erbsen und Möhren',
      'Dosen',
      '265 g abgetropft',
      140,
      1,
      'Verzehrfertige Konserven wählen. Mit Mais, Roter Bete und anderen Gemüsearten abwechseln.',
    ],
    [
      'fish',
      'Hering in Tomatensoße',
      'Dosen',
      '200 g',
      350,
      1 / 4,
      'Nur ungekühlt haltbare Fischkonserven nehmen. Nach dem Öffnen ohne Kühlung direkt aufessen.',
    ],
    [
      'driedfruit',
      'Trockenfrüchte',
      'Packungen',
      '200 g',
      560,
      40 / 200,
      'Zum Beispiel Rosinen oder getrocknete Aprikosen. Trocken, kühl und vor Licht geschützt aufbewahren.',
    ],
    [
      'nuts',
      'Nussmischung',
      'Packungen',
      '200 g',
      1200,
      50 / 200,
      'Ungesalzene Mischung wählen. Allergien beachten. Ganze Nüsse sind für kleine Kinder ungeeignet.',
    ],
    [
      'spread',
      'Erdnussmus',
      'Gläser',
      '250 g',
      1500,
      40 / 250,
      'Auf Allergien und Lagerhinweise achten. Eine Sorte wählen, die nach dem Öffnen ohne Kühlung auskommt.',
    ],
  ].map(([id, name, unit, pack, kcal, rate, hint]) => ({
    product: { id, name, category: 'Essen', unit, pack, kcal, liters: 0, hint },
    rate,
  }));

  // First week of use, then cumulative pack count. Long plans replenish consumables,
  // while reusable equipment scales with household size, not calories or duration.
  const extras = [
    [
      'opener',
      'Dosenöffner',
      'Ausrüstung',
      'Stück',
      'manuell',
      1,
      () => 1,
      'Vorhandenen Öffner an einer Dose ausprobieren. Auch bei Aufreißlaschen als Reserve nützlich.',
    ],
    [
      'torch',
      'Taschenlampe',
      'Ausrüstung',
      'Stück',
      'mit Batterien',
      2,
      (n) => Math.ceil(n / 2),
      'Lampen griffbereit lagern. Eine Stirnlampe lässt beide Hände frei.',
    ],
    [
      'radio',
      'Notfallradio',
      'Ausrüstung',
      'Stück',
      'Batterie oder Kurbel',
      2,
      () => 1,
      'Regionalsender suchen und Empfang ohne Netzstrom testen. Die Frequenz auf Papier notieren.',
    ],
    [
      'batteries',
      'Ersatzbatterien',
      'Ausrüstung',
      'Sets',
      'je Gerät',
      2,
      (n) => Math.ceil(n / 2) + 1,
      'Einen passenden Ersatzsatz je Lampe und Radio einplanen. Anzahl, Typ und Laufzeit am Gerät prüfen.',
    ],
    [
      'soap',
      'Handseife',
      'Hygiene',
      'Stück',
      '100 g',
      3,
      (_, pd) => Math.ceil(pd / 45),
      'Auch Wasser zum Händewaschen vorsehen. Persönliche Pflegeartikel ergänzen.',
    ],
    [
      'paper',
      'Toilettenpapier',
      'Hygiene',
      'Packungen',
      '8 Rollen',
      3,
      (_, pd) => Math.ceil(pd / 32),
      'Am tatsächlichen Verbrauch im Haushalt orientieren. Trocken lagern.',
    ],
    [
      'bags',
      'Müllbeutel',
      'Hygiene',
      'Rollen',
      '20 Beutel',
      3,
      (_, pd) => Math.ceil(pd / 40),
      'Stabile Beutel wählen. Bei Ausfall der Toilettenspülung auch eine passende Notlösung einplanen.',
    ],
    [
      'firstaid',
      'Verbandkasten',
      'Gesundheit',
      'Sets',
      'für zu Hause',
      3,
      () => 1,
      'Pflaster, sterile Kompressen, Verbände und Handschuhe auf Vollständigkeit und Verfallsdaten prüfen.',
    ],
    [
      'powerbank',
      'Powerbank',
      'Ausrüstung',
      'Stück',
      'mit Ladekabel',
      4,
      (n) => Math.ceil(n / 3),
      'Aufladen, mit dem eigenen Telefon testen und regelmäßig den Ladestand prüfen.',
    ],
  ].map(([id, name, category, unit, pack, start, quantity, hint]) => ({
    product: { id, name, category, unit, pack, kcal: 0, liters: 0, hint },
    start,
    quantity,
  }));

  const products = [water, ...basket.map((item) => item.product), ...extras.map((item) => item.product)];

  const weeks = [
    {
      title: 'Wasser und Grundvorrat',
      description: 'Zähle zuerst, was da ist. Ergänze dann das erste Viertel deines Vorrats.',
      tasks: [
        {
          id: 'space',
          title: 'Platz im Regal schaffen',
          detail:
            'Wähle einen trockenen, kühlen Platz. Stelle schwere Flaschen unten ab. Teile Großeinkäufe auf mehrere Wege auf.',
        },
        {
          id: 'needs',
          title: 'Bedarf im Haushalt prüfen',
          detail:
            'Passe die Beispielmengen an Alter, Ernährung und Allergien an. Plane für Babys und Haustiere eigenes Essen und Wasser ein.',
        },
        {
          id: 'medication',
          title: 'Persönliche Medikamente prüfen',
          detail:
            'Prüfe für jede Person Vorrat, Verfallsdaten und Lagerung. Kläre Nachschub und nötige Kühlung frühzeitig mit Arztpraxis oder Apotheke.',
        },
      ],
    },
    {
      title: 'Licht und Information',
      description: 'Fülle den Vorrat zur Hälfte auf und teste, was bei Stromausfall funktioniert.',
      tasks: [
        {
          id: 'test',
          title: 'Licht und Radio testen',
          detail:
            'Schalte Lampen und Radio ohne Netzstrom ein. Schreibe auf, welche Batterien du brauchst und wo sie liegen.',
        },
        {
          id: 'contacts',
          title: 'Kontakte auf Papier festhalten',
          detail:
            'Notiere wichtige Telefonnummern, lokale Anlaufstellen und einen Treffpunkt. Besprich den Plan mit deinem Haushalt.',
        },
      ],
    },
    {
      title: 'Hygiene und Gesundheit',
      description: 'Erreiche drei Viertel deines Ziels und bereite dich auf fehlendes Leitungswasser vor.',
      tasks: [
        {
          id: 'wash',
          title: 'Waschen ohne Leitungswasser planen',
          detail:
            'Stelle saubere Behälter für Brauchwasser bereit. Ergänze Zahnpflege, Feuchttücher und bei Bedarf Windeln oder Periodenprodukte.',
        },
        {
          id: 'medicine',
          title: 'Hausapotheke durchsehen',
          detail:
            'Prüfe Verbandmaterial, Thermometer und persönliche Hilfsmittel. Bewahre Medikamente nach Packungsangabe und kindersicher auf.',
        },
        {
          id: 'meal',
          title: 'Eine kalte Mahlzeit ausprobieren',
          detail:
            'Teste ein Essen aus deinen Vorräten ohne Herd. Nutze nur direkt verzehrfertige Produkte und verbrauche geöffnete Kühlware sofort. Kaufe Verbrauchtes nach.',
        },
      ],
    },
    {
      title: 'Vorrat im Alltag nutzen',
      description: 'Schließe die letzten Lücken. Halte den Vorrat durch regelmäßigen Verbrauch frisch.',
      tasks: [
        {
          id: 'rotate',
          title: 'Älteres nach vorne stellen',
          detail:
            'Sortiere Packungen nach Datum. Nutze zuerst, was bald fällig ist. Notiere gleich, was beim nächsten Einkauf fehlt.',
        },
        {
          id: 'offline',
          title: 'Plan auf Papier sichern',
          detail:
            'Schreibe Lagerorte, wichtige Termine und fehlende Artikel auf. So findest du alles auch bei leerem Handy-Akku.',
        },
        {
          id: 'routine',
          title: 'Monatlichen Check einplanen',
          detail:
            'Lege einen festen Termin für Bestände, Daten und Akkus fest. Prüfe bei langen Vorratszielen besonders Platz und Haltbarkeit.',
        },
      ],
    },
  ];

  function targets(people, days, week) {
    if (
      !Number.isInteger(people) ||
      people < 1 ||
      people > 12 ||
      !Number.isInteger(days) ||
      days < 1 ||
      days > 90 ||
      !Number.isInteger(week) ||
      week < 1 ||
      week > weeks.length
    ) {
      throw new RangeError('Ungültige Haushaltsgröße, Vorratsdauer oder Woche.');
    }
    const personDays = (people * days * week) / weeks.length;
    const counts = Object.fromEntries(products.map((p) => [p.id, 0]));
    counts.water = Math.ceil((2 * personDays) / water.liters);

    // Merge the rounding thresholds of every product into a single purchase order.
    // Each stage takes a longer prefix, so no previously needed pack drops out.
    // Stop at the energy target to avoid rounding *every* category up for singles.
    let kcal = 0;
    const nextPack = ({ product, rate }) => (counts[product.id] + 0.5) / rate;
    while (kcal < 2200 * personDays) {
      const { product } = basket.reduce((first, p) => (nextPack(p) < nextPack(first) ? p : first));
      counts[product.id]++;
      kcal += product.kcal;
    }
    for (const { product, start, quantity } of extras) {
      if (week >= start) counts[product.id] = quantity(people, personDays);
    }
    return counts;
  }

  const api = { products, weeks, targets };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.SUPPLIES = api;
})(typeof window !== 'undefined' ? window : globalThis);
