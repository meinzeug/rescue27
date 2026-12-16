import 'dart:convert';
import 'package:flutter/services.dart';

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
  'hochwasser': ['hochwasser', 'uberflutung', 'ueberflutung', 'flut', 'uberschwemm', 'starkregen'],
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

class GuideCard {
  GuideCard.fromJson(
    this.area,
    Map<String, dynamic> item,
    Map<String, dynamic> sources,
  ) : id = item['id'] as String,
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
  final String id, area, topic, title, tip, warn, source, url;
  final List<String> steps, art;
  final bool urgent, police;
  late final _name = normalize(title);
  late final _group = normalize(topic);
  late final _terms = normalize(
    [title, topic, ...steps, tip, warn, areaLabels[area]].join(' '),
  );
  int _weight(String q) => _name.contains(q)
      ? 20
      : _group.contains(q)
      ? 10
      : _terms.contains(q)
      ? 3
      : 0;

  int score(String q) {
    if (q.isEmpty) return 1;
    final direct = _weight(q);
    if (direct > 0) return 50 + direct;
    for (final synonyms in _equivalents.values) {
      if (synonyms.contains(q)) {
        final match = synonyms.map(_weight).reduce((a, b) => a > b ? a : b);
        if (match > 0) return match;
      }
    }
    final terms = q.split(' ');
    if (terms.length > 1 && terms.every(_terms.contains)) return 25;
    return 0;
  }
}

class GuideLibrary {
  GuideLibrary(this.cards);
  final List<GuideCard> cards;
  static GuideLibrary? _cached;
  static Future<GuideLibrary> load() async {
    return _cached ??= await _read();
  }

  static Future<GuideLibrary> _read() async {
    final parts = await Future.wait(
      areaLabels.keys.map(
        (a) => rootBundle.loadString('assets/handbook/$a.json'),
      ),
    );
    return GuideLibrary([for (final part in parts) ...decode(part)]);
  }

  static Iterable<GuideCard> decode(String data) sync* {
    final obj = jsonDecode(data) as Map<String, dynamic>;
    final sources = obj['sources'] as Map<String, dynamic>;
    for (final row in obj['cards'] as List) {
      yield GuideCard.fromJson(
        obj['area'] as String,
        row as Map<String, dynamic>,
        sources,
      );
    }
  }

  List<GuideCard> find({
    String query = '',
    String? area,
    String? topic,
    Set<String>? marked,
    bool urgentOnly = false,
  }) {
    final q = normalize(query);
    final matches = <(GuideCard, int)>[];
    for (final c in cards) {
      if (area != null && area != c.area ||
          topic != null && c.topic != topic ||
          marked != null && !marked.contains(c.id) ||
          urgentOnly && !c.urgent) {
        continue;
      }
      final score = c.score(q);
      if (score > 0) matches.add((c, score + (c.urgent ? 4 : 0)));
    }
    matches.sort((a, b) {
      final d = b.$2.compareTo(a.$2);
      if (d != 0) return d;
      return a.$1.title.compareTo(b.$1.title);
    });
    return [for (final match in matches) match.$1];
  }
}
