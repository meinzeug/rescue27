import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show compute;

const areaLabels = {'wohnung': 'Wohnung', 'haus': 'Haus', 'wildnis': 'Wildnis'};
const illustrations = [
  'water',
  'bottle',
  'food',
  'can',
  'bowl',
  'bag',
  'medicine',
  'firstaid',
  'hygiene',
  'hands',
  'toilet',
  'baby',
  'pet',
  'people',
  'neighbor',
  'phone',
  'radio',
  'battery',
  'solar',
  'light',
  'plug',
  'fire',
  'smoke',
  'gas',
  'leave',
  'home',
  'door',
  'window',
  'stairs',
  'tools',
  'car',
  'book',
  'document',
  'calendar',
  'clock',
  'check',
  'map',
  'compass',
  'whistle',
  'tent',
  'tree',
  'mountain',
  'rain',
  'flood',
  'wind',
  'snow',
  'sun',
  'heat',
  'coat',
  'shoe',
  'bed',
  'stop',
  'help',
  'eye',
];

String normalize(String text) => text
    .toLowerCase()
    .replaceAll('ä', 'a')
    .replaceAll('ö', 'o')
    .replaceAll('ü', 'u')
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp('[^a-z0-9]+'), ' ')
    .trim();
const _equivalents = <String, List<String>>{
  'stromausfall': [
    'blackout',
    'stromausfall',
    'ohne strom',
    'strom weg',
    'kein strom',
    'netzausfall',
  ],
  'wasser': ['trinkwasser', 'wasservorrat', 'wasser', 'durst'],
  'brand': ['feuer', 'brand', 'rauch', 'brennt'],
  'orientierung': [
    'verlaufen',
    'verirrt',
    'orientierung',
    'verirren',
    'verloren',
    'ruckweg',
    'standort',
  ],
  'hochwasser': [
    'hochwasser',
    'uberflutung',
    'ueberflutung',
    'flut',
    'uberschwemm',
    'starkregen',
  ],
  'kalte': ['kalte', 'kaelte', 'frost', 'frieren', 'kalt', 'warme', 'auskuhl'],
  'hitze': ['hitze', 'sonne', 'heiss', 'hitz'],
  'telefon': ['handy', 'mobiltelefon', 'smartphone', 'telefon'],
  'gepack': ['rucksack', 'gepack', 'packliste', 'notgepaeck', 'notgepack'],
  'haustier': ['haustier', 'katze', 'hund', 'tier'],
  'essen': ['lebensmittel', 'vorrat', 'nahrung', 'essen', 'hunger'],
  'kind': ['kind', 'baby', 'saugling'],
  'gewitter': ['gewitter', 'blitz', 'donner'],
  'notruf': ['112', 'notruf', 'rettungsdienst'],
};

const collectionLabels = {
  'basics': 'Grundwissen',
  'practice': 'Praxis und Übungen',
  'meals': 'Mahlzeiten aus dem Vorrat',
};
const _editions = {
  'wohnung': 'basics',
  'haus': 'basics',
  'wildnis': 'basics',
  'vorsorge': 'practice',
  'touren': 'practice',
  'kueche': 'meals',
};

class GuideCard {
  GuideCard.fromJson(
    this.area,
    Map<String, dynamic> item,
    Map<String, dynamic> sources, {
    this.collection = 'basics',
  }) : id = item['id'] as String,
       topic = item['topic'] as String,
       title = item['title'] as String,
       tip = item['tip'] as String,
       steps = List<String>.from(item['steps'] as List),
       art = List<String>.from(item['art'] as List),
       urgent = item['urgent'] == true,
       police = item['police'] == true,
       warn = item['warn'] as String? ?? '',
       source = sources[item['source']]['name'] as String,
       url = sources[item['source']]['url'] as String;
  final String collection, id, area, topic, title, tip, warn, source, url;
  final List<String> steps, art;
  final bool urgent, police;
  late final _name = normalize(title);
  late final _group = normalize(topic);
  late final _terms = normalize(
    [title, topic, ...steps, tip, warn, areaLabels[area]].join(' '),
  );
  void _prepare() {
    // Build the strings on the loader isolate, before the first keystroke.
    _name;
    _group;
    _terms;
  }

  int _weight(String q) => _name.contains(q)
      ? 20
      : _group.contains(q)
      ? 10
      : _terms.contains(q)
      ? 3
      : 0;

  int _score(String q, List<String> words, List<String> equivalents) {
    if (q.isEmpty) return 1;
    if (_name == q) return 100;
    final direct = _weight(q);
    if (direct > 0) return 50 + direct;
    if (words.length > 1 && words.every(_terms.contains)) return 25;
    int best = 0;
    for (final synonym in equivalents) {
      final score = _weight(synonym);
      if (score > best) best = score;
    }
    return best;
  }
}

class GuideLibrary {
  GuideLibrary(this.cards);
  final List<GuideCard> cards;
  static GuideLibrary? _cached;
  static Future<GuideLibrary>? _pending;
  static Future<GuideLibrary> load() async {
    if (_cached != null) return _cached!;
    try {
      return _cached ??= await (_pending ??= _read());
    } finally {
      _pending = null;
    }
  }

  static Future<GuideLibrary> _read() async {
    final parts = await Future.wait(
      _editions.keys.map(
        (a) => rootBundle.loadString('assets/handbook/$a.json'),
      ),
    );
    return compute(_parse, parts, debugLabel: 'Offline-Handbuch');
  }

  static GuideLibrary _parse(List<String> parts) {
    final collections = _editions.values.toList();
    final list = <GuideCard>[];
    for (var i = 0; i < parts.length; i++) {
      list.addAll(decode(parts[i], collection: collections[i]));
    }
    for (final card in list) {
      card._prepare();
    }
    return GuideLibrary(list);
  }

  static Iterable<GuideCard> decode(
    String data, {
    String collection = 'basics',
  }) sync* {
    final obj = jsonDecode(data) as Map<String, dynamic>;
    final sources = obj['sources'] as Map<String, dynamic>;
    for (final row in obj['cards'] as List) {
      yield GuideCard.fromJson(
        obj['area'] as String,
        row as Map<String, dynamic>,
        sources,
        collection: collection,
      );
    }
  }

  List<GuideCard> find({
    String query = '',
    String? area,
    String? topic,
    String? collection,
    int? limit,
    Set<String>? marked,
    bool urgentOnly = false,
  }) {
    final q = normalize(query);
    final words = q.split(' ');
    final equivalents = _equivalents.values
        .where((terms) => terms.contains(q))
        .expand((terms) => terms)
        .where((term) => term != q)
        .toList();
    final matches = <(GuideCard, int)>[];
    for (final c in cards) {
      if (area != null && area != c.area ||
          topic != null && c.topic != topic ||
          collection != null && c.collection != collection ||
          marked != null && !marked.contains(c.id) ||
          urgentOnly && !c.urgent) {
        continue;
      }
      final score = c._score(q, words, equivalents);
      if (score > 0) {
        matches.add((
          c,
          score + (c.urgent ? 22 : 0) + (c.collection == 'basics' ? 4 : 0),
        ));
      }
    }
    matches.sort((a, b) {
      final d = b.$2.compareTo(a.$2);
      if (d != 0) return d;
      return a.$1.title.compareTo(b.$1.title);
    });
    return [
      for (final match in matches.take(limit ?? matches.length)) match.$1,
    ];
  }
}
