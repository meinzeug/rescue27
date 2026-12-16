import 'package:flutter/material.dart';
import 'preparedness/knowledge.dart' show normalize;

/// Fixed, local destinations. A match never invokes a mutation, a call or a share.
enum QuickGroup {
  core('Start', Icons.home_outlined),
  pantry('Vorräte', Icons.inventory_2_outlined),
  basket('Einkauf', Icons.shopping_basket_outlined),
  kitchen('Küche', Icons.soup_kitchen_outlined),
  book('Wissen', Icons.menu_book_outlined),
  family('Familie', Icons.groups_outlined),
  village('Dorf', Icons.hub_outlined),
  lending('Geräte', Icons.handyman_outlined),
  team('Krisenstab', Icons.assignment_outlined),
  energy('Energie', Icons.bolt_outlined);

  const QuickGroup(this.label, this.icon);
  final String label;
  final IconData icon;
}

class QuickTarget {
  const QuickTarget(
    this.group,
    this.id,
    this.label, [
    this.keywords = '',
    this.symbol,
  ]);
  final QuickGroup group;
  final String id, label, keywords;
  final IconData? symbol;
  IconData get icon => symbol ?? group.icon;
  String get key => '${group.name}.$id';
  bool get requiresAccount =>
      group == QuickGroup.lending || group == QuickGroup.team;
  String get hint => switch (group) {
    QuickGroup.energy => 'Letzter Stand offline',
    QuickGroup.lending => 'Konto · Abgleich online',
    QuickGroup.team => 'Konto · Rollenzugang',
    QuickGroup.family => 'Lokal und im Verbund',
    QuickGroup.village => 'Dorfmodus',
    QuickGroup.core =>
      id == 'calls' ? 'WLAN, Funk oder Internet' : 'Auf diesem Gerät',
    _ => 'Offline verfügbar',
  };
}

const _core = QuickGroup.core,
    _p = QuickGroup.pantry,
    _b = QuickGroup.basket,
    _k = QuickGroup.kitchen,
    _w = QuickGroup.book,
    _f = QuickGroup.family,
    _v = QuickGroup.village,
    _l = QuickGroup.lending,
    _t = QuickGroup.team,
    _e = QuickGroup.energy;

const quickFunctions = [
  QuickTarget(
    _core,
    'normal',
    'Normalbetrieb',
    'Startseite Alltag zurück Übersicht',
  ),
  QuickTarget(
    _v,
    'home',
    'Krisenmodus',
    'Dorfmodus Krise lokal wechseln Notfall',
    Icons.shield_outlined,
  ),
  QuickTarget(
    _p,
    'home',
    'Vorräte & Küche',
    'Lebensmittel Essen Lager Portionen',
  ),
  QuickTarget(
    _w,
    'home',
    'Offline-Handbuch',
    'Wissensdatenbank Wissen Anleitungen Überleben Tipps Tricks Ratgeber',
  ),
  QuickTarget(_b, 'shop', 'Einkaufsliste', 'kaufen Preise Laden Markt'),
  QuickTarget(
    _f,
    'plan',
    'Familienverbund',
    'Familienplan gemeinsam Haushalte',
  ),
  QuickTarget(_v, 'messages', 'Nachrichten', 'Chat Postfach lesen schreiben'),
  QuickTarget(
    _core,
    'calls',
    'Sprach- und Videoanrufe',
    'Telefon Telefonie anrufen Videoanruf',
    Icons.call_outlined,
  ),
  QuickTarget(
    _l,
    'search',
    'Geräte suchen',
    'Geräte finden Verleih leihen Ausrüstung Katalog',
    Icons.search,
  ),
  QuickTarget(_e, 'overview', 'Energielage', 'Überblick Strom Gas Meldungen'),
  QuickTarget(_t, 'overview', 'Lagezentrum', 'Team Anmeldung Code Krisenstab'),
  QuickTarget(
    _v,
    'map',
    'Offlinekarte',
    'Standorte Orientierung Karte Treffpunkt',
    Icons.map_outlined,
  ),
  QuickTarget(
    _core,
    'settings',
    'Mein Dorf',
    'Einstellungen Funk Alias Kontakte Netz',
    Icons.tune,
  ),
  QuickTarget(
    _core,
    'account',
    'Mein Konto',
    'Profil Name anmelden abmelden löschen',
    Icons.person_outline,
  ),
  QuickTarget(_p, 'stock', 'Mein Vorrat', 'Regal Lager Bestand'),
  QuickTarget(
    _p,
    'water',
    'Trinkwasser',
    'Getränke Wasser Liter Flaschen',
    Icons.water_drop_outlined,
  ),
  QuickTarget(_p, 'food', 'Lebensmittel', 'Essen Nahrung Kalorien'),
  QuickTarget(
    _p,
    'due',
    'Prüftermine',
    'Bald fällig Fristen Haltbarkeit MHD Ablaufdatum',
    Icons.event_outlined,
  ),
  QuickTarget(
    _p,
    'cooked',
    'Vorgekochte Portionen',
    'Gekochte Portionen Reste Tiefkühlfach',
  ),
  QuickTarget(
    _p,
    'equipment',
    'Ausstattung im Vorrat',
    'Ausrüstung Batterien Licht Kurbelradio',
  ),
  QuickTarget(_p, 'hygiene', 'Hygieneartikel', 'Seife Toilettenpapier'),
  QuickTarget(
    _p,
    'health',
    'Gesundheit',
    'Medikamente Hausapotheke Erste Hilfe',
  ),
  QuickTarget(_p, 'gear', 'Ausrüstungs-Check', 'Ausstattung Lücken prüfen'),
  QuickTarget(
    _p,
    'addStock',
    'Vorrat hinzufügen',
    'Artikel erfassen einlagern Barcode scannen EAN',
    Icons.add_box_outlined,
  ),
  QuickTarget(_p, 'own', 'Eigene Artikel', 'Individuelle Produkte'),
  QuickTarget(
    _p,
    'custom',
    'Eigenen Artikel einlagern',
    'Individuelle Produkte anlegen hinzufügen',
  ),
  QuickTarget(
    _p,
    'bbk',
    'BBK-Checkliste',
    'Bundesamt Empfehlungen Bevölkerungsschutz',
    Icons.fact_check_outlined,
  ),
  QuickTarget(_p, 'bbkOpen', 'BBK · noch offen', 'Empfehlungen fehlend'),
  QuickTarget(_p, 'bbkPlanned', 'BBK · geplant', 'Einkauf'),
  QuickTarget(_p, 'bbkStock', 'BBK · vorhanden', 'Regal Bestand'),
  QuickTarget(
    _p,
    'settings',
    'Haushalt und Vorratsziel',
    'Ziel Personen Tage Markt Start',
    Icons.tune,
  ),
  QuickTarget(
    _p,
    'calcs',
    'Reichweite berechnen',
    'Vorrat Tage Kalorien Liter',
  ),
  QuickTarget(_b, 'plan', 'Vier-Wochen-Plan', '4 Wochen Plan Bedarf Vorsorge'),
  QuickTarget(_b, 'newCart', 'Einkaufsartikel hinzufügen', 'Artikel einplanen'),
  QuickTarget(_b, 'shopOpen', 'Offene Einkäufe', 'fehlt noch'),
  QuickTarget(_b, 'shopChecked', 'Abgehakte Einkäufe', 'gekauft übernehmen'),
  QuickTarget(_b, 'shopMissing', 'Artikel ohne Preis', 'Preise fehlen'),
  QuickTarget(_b, 'shopPriced', 'Artikel mit Preis', 'Preise Einkaufskosten'),
  QuickTarget(_b, 'shopNetto', 'Einkauf bei Netto'),
  QuickTarget(_b, 'shopNP', 'Einkauf bei NP'),
  QuickTarget(_b, 'shopKaufland', 'Einkauf bei Kaufland'),
  QuickTarget(_k, 'recipes', 'Rezepte', 'Kochbuch Kochen Gerichte'),
  QuickTarget(_k, 'favorites', 'Lieblingsrezepte', 'Favoriten vorgemerkt'),
  QuickTarget(_k, 'noCook', 'Ohne Kochen', 'Stromausfall kalt'),
  QuickTarget(_k, 'stews', 'Eintöpfe', 'Suppen Gulasch'),
  QuickTarget(_k, 'oven', 'Ofengerichte', 'Backen'),
  QuickTarget(_k, 'pan', 'Pfannengerichte', 'Braten'),
  QuickTarget(
    _k,
    'calendar',
    'Kochkalender',
    'Woche Abendessen planen',
    Icons.calendar_month_outlined,
  ),
  QuickTarget(
    _k,
    'cook',
    'Weiterkochen',
    'Timer aktives Rezept Kochmodus Anleitung',
  ),
  QuickTarget(
    _k,
    'guide',
    'Sicher aufbewahren',
    'Haltbarkeit Einfrieren Einkochen',
  ),
  QuickTarget(
    _k,
    'botulism',
    'Botulismus erkennen',
    'Warnzeichen Lebensmittel',
  ),
  QuickTarget(_k, 'jars', 'Unsichere Gläser', 'Eingemachtes entsorgen'),
  QuickTarget(_k, 'canning', 'Einkochautomat', 'Einkochen Konserven'),
  QuickTarget(
    _w,
    'urgent',
    'Akute Situationen',
    'Notruf Notfall 112 Soforthilfe',
    Icons.health_and_safety_outlined,
  ),
  QuickTarget(
    _w,
    'saved',
    'Merkliste im Handbuch',
    'Lesezeichen Favoriten gespeichert',
  ),
  QuickTarget(
    _w,
    'wohnung',
    'Wissen für die Wohnung',
    'Mietshaus Haushalt Vorsorge',
  ),
  QuickTarget(
    _w,
    'haus',
    'Wissen rund ums Haus',
    'Nachbarschaft Garten Vorsorge',
  ),
  QuickTarget(
    _w,
    'wildnis',
    'Wissen für die Wildnis',
    'Überleben Tour Wandern Outdoor',
  ),
  QuickTarget(_w, 'basics', 'Grundwissen', 'Anleitungen Grundlagen'),
  QuickTarget(_w, 'practice', 'Praxis und Übungen', 'Touren Vorsorge'),
  QuickTarget(_w, 'meals', 'Mahlzeiten aus dem Vorrat', 'Rezeptideen Küche'),
  QuickTarget(
    _f,
    'households',
    'Haushalte',
    'Mitglieder Beiträge Mengen Einladung Familie',
  ),
  QuickTarget(
    _f,
    'cart',
    'Gemeinsame Einkäufe',
    'Einkauf abstimmen Bedarf Zusagen',
  ),
  QuickTarget(_f, 'kit', 'Gemeinsame Ausstattung', 'Ausrüstung der Haushalte'),
  QuickTarget(
    _f,
    'custom',
    'Eigene Artikel der Familie',
    'Individuelle Produkte im Verbund',
  ),
  QuickTarget(
    _f,
    'share',
    'Freigaben der Familie',
    'Teilen Privatsphäre Verbund',
  ),
  QuickTarget(_v, 'friends', 'Freunde im Dorf', 'Kontakte lokal'),
  QuickTarget(_v, 'reachable', 'Erreichbare Kontakte', 'Nachbarn Funk'),
  QuickTarget(_v, 'write', 'Nachricht schreiben', 'Chat Entwurf'),
  QuickTarget(_v, 'tasks', 'Dorfaufgaben', 'Übersicht Aufträge Gesuche'),
  QuickTarget(_v, 'openTasks', 'Offene Dorfaufgaben'),
  QuickTarget(_v, 'urgentTasks', 'Dringende Dorfaufgaben'),
  QuickTarget(_v, 'ownTasks', 'Eigene Dorfaufgaben'),
  QuickTarget(_v, 'doneTasks', 'Erledigte Dorfaufgaben'),
  QuickTarget(
    _v,
    'network',
    'RESCUE27-Netz',
    'Netzwerk Funk Mesh Bluetooth WLAN Status',
  ),
  QuickTarget(
    _v,
    'pairing',
    'Handys verbinden',
    'QR Code scannen koppeln Freunde vor Ort',
  ),
  QuickTarget(
    _v,
    'locations',
    'Standortfreigaben',
    'Position GPS Karte Ort teilen',
  ),
  QuickTarget(_v, 'meeting', 'Treffpunkt', 'Karte Ort'),
  QuickTarget(_v, 'helpPoint', 'Hilfepunkt', 'Karte Anlaufstelle'),
  QuickTarget(_v, 'guide', 'Offline-Hilfekarten', 'Orientierung Notlage'),
  QuickTarget(
    _v,
    'help',
    'Brauche Hilfe',
    'An Freunde kein Notruf Hilfegesuch',
  ),
  QuickTarget(_v, 'urgent', 'Dringende Bitte', 'An Freunde kein Notruf'),
  QuickTarget(_v, 'offer', 'Kann helfen', 'Hilfe anbieten'),
  QuickTarget(_v, 'safe', 'Mir geht’s gut', 'In Sicherheit Rückmeldung'),
  QuickTarget(_v, 'role', 'Aufgabe im Dorf', 'Rolle Unterstützung'),
  QuickTarget(_v, 'radio', 'Radiodurchsage', 'Information Meldung weitergeben'),
  QuickTarget(_v, 'fieldTest', 'Funkprobe', 'Verbindung prüfen Test'),
  QuickTarget(_v, 'testMessage', 'Testnachricht', 'Funkprobe'),
  QuickTarget(_l, 'home', 'Geräteübersicht', 'Verleih Start'),
  QuickTarget(_l, 'mine', 'Meine Geräte', 'Inventar eigener Bestand'),
  QuickTarget(
    _l,
    'addDevice',
    'Gerät anlegen',
    'Hinzufügen Einstellungen Freigabe',
  ),
  QuickTarget(
    _l,
    'labels',
    'Etiketten drucken',
    'Geräte QR Aufkleber Beschriftung',
  ),
  QuickTarget(_l, 'loans', 'Ausleihen und Anfragen', 'Rückgabe Verleih'),
  QuickTarget(_l, 'requests', 'Leihanfragen', 'offene Anfragen'),
  QuickTarget(_l, 'borrowed', 'Von mir ausgeliehen', 'geliehen zurückgeben'),
  QuickTarget(_l, 'lent', 'Von mir verliehen', 'Rückgabe'),
  QuickTarget(_l, 'friends', 'Freundeskreis', 'Freunde Kontakte online'),
  QuickTarget(_l, 'invite', 'Freunde einladen', 'Einladungscode'),
  QuickTarget(_l, 'enterCode', 'Einladung annehmen', 'Code eingeben'),
  QuickTarget(_l, 'scan', 'Gerätecode scannen', 'QR Etikett Kamera'),
  QuickTarget(_t, 'tasks', 'Teamaufgaben', 'Aufgaben Fristen Lagezentrum'),
  QuickTarget(_t, 'mine', 'Meine Aufgaben', 'Team Zugewiesen'),
  QuickTarget(_t, 'late', 'Überfällige Aufgaben', 'Team Fristen Termine'),
  QuickTarget(
    _t,
    'journal',
    'Schichtjournal',
    'Aufgaben und Teamjournal Übergabe Notizen Berichte',
  ),
  QuickTarget(
    _t,
    'members',
    'Teammitglieder',
    'Rollen Leitung Koordination Personen',
  ),
  QuickTarget(_t, 'map', 'Lagekarte', 'Krisenstab Karte freigegebene Orte'),
  QuickTarget(_e, 'power', 'Stromausfälle', 'Stromausfall Blackout Stromnetz'),
  QuickTarget(_e, 'storage', 'Gasspeicher', 'Speicherstand Füllstand'),
  QuickTarget(_e, 'gas', 'Gasversorgung', 'Gasmangel Gaslage'),
  QuickTarget(
    _e,
    'news',
    'Behördenmeldungen',
    'Bundesnetzagentur Warnungen Nachrichten',
  ),
];
final quickTargets = <QuickTarget>[
  ...quickFunctions,
  for (final g in const {
    'getraenke': 'Trinkwasser und Getränke',
    'fruehstueck': 'Frühstück und Zwischenmahlzeiten',
    'kalte_kueche': 'Mahlzeiten ohne Strom',
    'stromausfall': 'Licht und Stromreserve',
    'nachrichten': 'Warnungen und Kontakte',
    'waerme': 'Wenn die Heizung ausfällt',
    'koerperpflege': 'Körperpflege bei Wasserknappheit',
    'sanitaer': 'Toilette, Wäsche und Reinigung',
    'hausapotheke': 'Hausapotheke und Erste Hilfe',
    'hilfsmittel': 'Persönliche Hilfsmittel und Pflege',
    'kinder': 'Babys und kleine Kinder',
    'haustiere': 'Haus- und Assistenztiere',
    'notgepaeck': 'Notgepäck zum Mitnehmen',
    'unterlagen': 'Unterlagen und Bargeld',
    'brandschutz': 'Brandschutz zu Hause',
  }.entries)
    QuickTarget(
      _p,
      'bbk:${g.key}',
      'BBK · ${g.value}',
      'Checkliste Empfehlungen',
    ),
  for (final recipe in const {
    'paprika': 'Gefüllte Paprika',
    'gulasch': 'Bauerngulasch',
    'linsen': 'Linseneintopf',
    'chili': 'Chili sin Carne',
    'curry': 'Kichererbsen-Curry',
    'kartoffeln': 'Kartoffelsuppe mit Lauch',
    'nudeln': 'Tomaten-Nudel-Pfanne',
    'bohnen': 'Weiße Bohnen mit Thunfisch',
    'graupen': 'Graupentopf mit Pilzen',
    'hafer': 'Apfel-Hafer-Müsli',
    'blech': 'Ofengemüse mit Feta',
    'erbsen': 'Erbsensuppe mit Würstchen',
  }.entries)
    QuickTarget(
      _k,
      'recipe:${recipe.key}',
      recipe.value,
      'Rezept Zutaten kochen',
    ),
  for (var i = 1; i <= 4; i++) ...[
    QuickTarget(_b, 'week$i', 'Vorratsplan · Woche $i', 'Vier Wochen Plan'),
    QuickTarget(_k, 'calendar$i', 'Kochkalender · Woche $i', 'Kochplan'),
  ],
];

String _plain(String s) => normalize(
  s,
).replaceAll('ae', 'a').replaceAll('oe', 'o').replaceAll('ue', 'u');
final _index = [
  for (final t in quickTargets)
    (t, _plain(t.label), _plain('${t.label} ${t.group.label} ${t.keywords}')),
];
List<QuickTarget> searchFunctions(String text, {QuickGroup? group}) {
  final q = _plain(text);
  final words = q.split(' ');
  final matches = <(QuickTarget, int)>[];
  for (final (target, title, terms) in _index) {
    if (group != null && target.group != group) continue;
    if (q.isEmpty || words.every(terms.contains)) {
      matches.add((
        target,
        q.isEmpty
            ? 0
            : title == q
            ? 0
            : title.startsWith(q)
            ? 1
            : title.contains(q)
            ? 2
            : 3,
      ));
    }
  }
  if (q.isNotEmpty) {
    matches.sort((a, b) {
      final score = a.$2.compareTo(b.$2);
      if (score != 0) return score;
      // Put short, direct matches ahead of longer checklists and examples.
      final length = a.$1.label.length.compareTo(b.$1.label.length);
      return length != 0 ? length : a.$1.label.compareTo(b.$1.label);
    });
  }
  return matches.map((m) => m.$1).toList(growable: false);
}
