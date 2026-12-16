import 'core.dart';

/// Isolated, single-device practice space. Never called by the cloud build.
class PracticeNetwork {
  PracticeNetwork({Json? saved, this.now = _clock}) : data = saved ?? _seed();
  final Json data;
  final int Function() now;
  static int _clock() => DateTime.now().millisecondsSinceEpoch;
  static const names = ['Alex', 'Ben', 'Carla', 'David', 'Elli', 'Finn'];

  static Json _seed() {
    if (const bool.fromEnvironment('dart.vm.product') &&
        !const bool.fromEnvironment('DEMO')) {
      throw UnsupportedError('Keine Testdaten im Online-Build.');
    }
    final data = <String, dynamic>{
      'as': 'A',
      'people': <String, dynamic>{},
      'items': <String, dynamic>{},
      'invites': <String, dynamic>{},
      'operations': <String, dynamic>{},
    };
    final network = PracticeNetwork(saved: data);
    for (int i = 0; i < names.length; i++) {
      final uid = String.fromCharCode(65 + i);
      network.people[uid] = <String, dynamic>{
        'id': uid,
        'name': names[i],
        'depth': 1,
        'share': 1,
        'relay': true,
        'friends': <String>[],
        'blocked': <String>[],
      };
      if (i > 0) network.connect(String.fromCharCode(64 + i), uid);
    }
    const items = [
      [
        'B',
        'Winkelschleifer',
        'Werkstatt',
        'Für 125-mm-Scheiben. Mit Koffer.',
        'Garage',
      ],
      ['B', 'Akkuschrauber', 'Werkstatt', 'Zwei Akkus und Bits.', 'Werkstatt'],
      ['B', 'Trittleiter', 'Haushalt', 'Vier Stufen.', 'Keller'],
      ['A', 'Solar-Powerbank', 'Strom', 'Mit USB-C-Kabel.', ''],
      ['A', 'Campinglaterne', 'Freizeit', '', ''],
      ['C', 'Gartenschere', 'Garten', '', ''],
      ['D', 'Hochdruckreiniger', 'Garten', '', ''],
      ['E', 'Reisetasche', 'Freizeit', '', ''],
      ['F', 'Fahrradpumpe', 'Freizeit', '', ''],
    ];
    for (final [uid, name, category, note, place] in items) {
      network._new(uid, {
        'name': name,
        'category': category,
        'note': note,
        'place': place,
        'share': 4,
      });
    }
    return data;
  }

  Json get people => data['people'] as Json;
  Json get items => data['items'] as Json;
  Json get _invites => data['invites'] as Json;
  String get current => data['as'] as String;
  void switchTo(String id) {
    if (people.containsKey(id)) data['as'] = id;
  }

  Json contact(String id) => {'id': id, 'name': people[id]['name']};
  bool _blocked(String a, String b) =>
      people[a]['blocked'].contains(b) || people[b]['blocked'].contains(a);
  void connect(String a, String b) {
    if (a == b || _blocked(a, b) || people[a]['friends'].contains(b)) {
      fail('Diese Verbindung ist nicht möglich.');
    }
    people[a]['friends'].add(b);
    people[b]['friends'].add(a);
  }

  Map<String, int> degrees(String uid) {
    final result = {uid: 0};
    final todo = [uid];
    for (var i = 0; i < todo.length; i++) {
      final via = todo[i];
      final degree = result[via]!;
      if (degree >= people[uid]['depth'] ||
          (via != uid && people[via]['relay'] != true)) {
        continue;
      }
      for (final String next in people[via]['friends']) {
        if (result.containsKey(next) ||
            _blocked(uid, next) ||
            _blocked(via, next)) {
          continue;
        }
        result[next] = degree + 1;
        todo.add(next);
      }
    }
    return result;
  }

  bool _visible(String uid, Json item) =>
      item['removed'] != true &&
      (degrees(uid)[item['ownerId']] ?? 100) <= item['share'];
  bool _party(String uid, Json item) =>
      uid == item['ownerId'] || uid == item['borrowerId'];

  Json _new(String uid, Json payload) {
    final id = randomRef();
    final device = <String, dynamic>{
      'id': id,
      'ownerId': uid,
      'name': payload['name'],
      'note': payload['note'] ?? '',
      'category': payload['category'] ?? '',
      'place': payload['place'] ?? '',
      'photo': payload['photo'] ?? '',
      'code': randomRef(),
      'number': randomInvite().substring(0, 8),
      'version': 1,
      'share': payload['share'] ?? people[uid]['share'],
      'requests': <String, dynamic>{},
      'borrowerId': null,
      'manual': false,
      'reported': false,
      'conflict': <String>[],
    };
    items[id] = device;
    return device;
  }

  Json _view(
    String uid,
    Json item, {
    bool scan = false,
    bool restricted = false,
  }) {
    final owner = uid == item['ownerId'];
    final borrower = item['borrowerId'];
    final visible = _visible(uid, item);
    if (!visible && !(restricted && _party(uid, item))) fail();
    return {
      for (final key in ['id', 'name', 'number', 'ownerId', 'version'])
        key: item[key],
      'ownerName': people[item['ownerId']]['name'],
      'degree': degrees(uid)[item['ownerId']],
      if (visible)
        for (final key in ['note', 'category', 'place']) key: item[key],
      'loaned': borrower != null,
      'requested': item['requests'].containsKey(uid),
      'hasPhoto': visible && item['photo'] != '',
      'restricted': !visible,
      if (visible && (owner || scan)) 'code': item['code'],
      if (owner) ...{
        'share': item['share'],
        'conflict': [for (final id in item['conflict']) contact(id)],
      },
      if (_party(uid, item) && borrower != null) ...{
        'borrowerId': borrower,
        'borrowerName': people[borrower]['name'],
        'manual': item['manual'],
        'reported': item['reported'],
      },
    };
  }

  Future<Json> callAs(String uid, Json payload) async {
    final op = payload['opId'];
    final ledger = data['operations'] as Json;
    final key = '$uid/$op';
    if (op != null && ledger.containsKey(key)) return copyMap(ledger[key]);
    final result = _handle(uid, payload);
    if (op != null) {
      ledger[key] = copyMap(result);
      if (ledger.length > 200) ledger.remove(ledger.keys.first);
    }
    return copyMap(result);
  }

  Json _handle(String uid, Json p) {
    final person = people[uid] as Json;
    final peer = p['uid'] as String?;
    final action = p['action'];
    final code = p['code'];
    const ok = <String, dynamic>{'ok': true};
    switch (action) {
      case 'profile':
        for (final key in ['depth', 'share', 'relay', 'name']) {
          if (p.containsKey(key)) person[key] = p[key];
        }
        return {
          ...person,
          for (final key in ['friends', 'blocked'])
            key: [for (final id in person[key]) contact(id)],
        };
      case 'invite':
        final code = randomInvite();
        final result = <String, dynamic>{
          'id': uid,
          'code': code,
          'name': person['name'],
          'expires': now() + 24 * 3600000,
        };
        _invites[code] = result;
        return result;
      case 'preview':
      case 'accept':
        final invitation = _invites[code];
        if (invitation == null || invitation['expires'] <= now()) {
          fail('Dieser Code ist ungültig oder abgelaufen.');
        }
        final target = invitation['id'];
        if (uid == target) fail('Das ist deine eigene Einladung.');
        if (_blocked(uid, target)) fail('Dieser Code ist nicht verfügbar.');
        if (person['friends'].contains(target)) {
          fail('Ihr seid bereits befreundet.');
        }
        if (action == 'accept') {
          connect(uid, target);
          _invites.remove(code);
        }
        return contact(target);
      case 'removeFriend':
      case 'block':
      case 'unblock':
        if (!people.containsKey(peer) || uid == peer) {
          fail('Ungültiger Kontakt.');
        }
        if (action == 'unblock') {
          person['blocked'].remove(peer);
          return ok;
        }
        person['friends'].remove(peer);
        people[peer]['friends'].remove(uid);
        if (action == 'block' && !person['blocked'].contains(peer)) {
          person['blocked'].add(peer);
        }
        return ok;
      case 'search':
        final found = <Json>[
          for (final Json item in items.values)
            if ((p['mine'] != true || item['ownerId'] == uid) &&
                _visible(uid, item) &&
                matches(item, p['query'] ?? ''))
              _view(uid, item),
        ];
        final page = int.tryParse(p['cursor'] ?? '') ?? 0;
        return {
          'items': found.skip(page).take(16).toList(),
          'cursor': page + 16 < found.length ? '${page + 16}' : null,
          'incomplete': false,
        };
      case 'loans':
        final active = <Json>[], requests = <Json>[];
        for (final Json item in items.values) {
          if (item['borrowerId'] != null && _party(uid, item)) {
            active.add(_view(uid, item, restricted: true));
          }
          for (final String applicant in item['requests'].keys) {
            if ((item['ownerId'] == uid || applicant == uid) &&
                _visible(applicant, item)) {
              requests.add({
                'id': item['id'],
                'deviceId': item['id'],
                'deviceName': item['name'],
                'ownerId': item['ownerId'],
                'ownerName': people[item['ownerId']]['name'],
                'uid': applicant,
                'name': people[applicant]['name'],
                'message': item['requests'][applicant],
                'version': item['version'],
              });
            }
          }
        }
        return {'items': active, 'requests': requests};
      case 'save':
        if ((p['name'] ?? '').toString().trim().isEmpty) {
          fail('Gib deinem Gerät einen Namen.');
        }
        if (p['id'] == null) return _view(uid, _new(uid, p));
      case 'scan':
        final found = items.values.where((v) => v['code'] == code).firstOrNull;
        if (found == null) fail();
        return _view(uid, found, scan: true);
    }

    final item = items[p['id']] as Json?;
    if (item == null) fail();
    if (action == 'detail') return _view(uid, item);
    if (action == 'photo') {
      if (!_visible(uid, item)) fail();
      return {'photo': item['photo']};
    }
    final owner = item['ownerId'];
    final borrower = item['borrowerId'];
    final requests = item['requests'] as Json;
    final stale = p['version'] != null && p['version'] != item['version'];
    if (action == 'report' &&
        borrower == uid &&
        item['manual'] == true &&
        !stale) {
      item['reported'] = true;
      return ok;
    }
    if (action == 'withdraw') {
      requests.remove(uid);
      return ok;
    }
    if (action == 'request') {
      if (owner == uid || !_visible(uid, item)) fail();
      if (borrower != null) fail('Schon vergeben');
      if (stale) fail('Bitte aktualisiere das Gerät.');
      requests.putIfAbsent(uid, () => p['message'] ?? '');
      return ok;
    }
    if (owner != uid) fail();
    if (action == 'assign' || action == 'approve') {
      if (peer == null ||
          !people.containsKey(peer) ||
          _blocked(uid, peer) ||
          peer == uid) {
        fail('Kein gültiger Kontakt.');
      }
      if (action == 'assign' && !person['friends'].contains(peer)) {
        fail('Wähle einen direkten Freund.');
      }
      if (action == 'approve' && !_visible(peer, item)) fail();
      if (borrower != null) {
        if (borrower == peer) return ok;
        if (p['offline'] != true || !stale) fail('Schon vergeben');
        item['conflict'] = <String>{
          borrower,
          ...List<String>.from(item['conflict']),
          peer,
        }.toList();
        item['version']++;
        return {'ok': true, 'conflict': true};
      }
      if (stale) fail('Der Stand hat sich geändert. Prüfe bitte die Übergabe.');
      if (action == 'approve' && !requests.containsKey(peer)) {
        fail('Die Anfrage ist nicht mehr offen.');
      }
      item['borrowerId'] = peer;
      item['manual'] = action == 'assign';
      item['reported'] = false;
      requests.clear();
      item['version']++;
      return ok;
    }
    if (stale) fail('Der Stand hat sich geändert. Bitte noch einmal prüfen.');
    switch (action) {
      case 'save':
        for (final field in [
          'name',
          'note',
          'category',
          'place',
          'share',
          'photo',
        ]) {
          if (p.containsKey(field)) item[field] = p[field];
        }
        item['version']++;
        return _view(uid, item);
      case 'decline':
        requests.remove(peer);
        return ok;
      case 'remove':
        if (borrower != null) {
          item.addAll({
            'removed': true,
            'share': 0,
            'photo': '',
            'note': '',
            'category': '',
            'place': '',
          });
          requests.clear();
          item['version']++;
        } else {
          items.remove(item['id']);
        }
        return ok;
      case 'replaceCode':
        item['code'] = randomRef();
        item['version']++;
        return _view(uid, item);
      case 'return':
        if ((item['conflict'] as List).isNotEmpty) {
          fail('Bitte erst die Übergabe klären.');
        }
        if (item['removed'] == true) items.remove(item['id']);
        item['borrowerId'] = null;
        item['manual'] = false;
        item['reported'] = false;
        item['version']++;
        return ok;
      case 'resolve':
        if (peer == null || !item['conflict'].contains(peer)) {
          fail('Bitte eine Person auswählen.');
        }
        item['borrowerId'] = peer;
        item['manual'] = true;
        item['reported'] = false;
        item['conflict'] = <String>[];
        item['version']++;
        return ok;
      default:
        fail('Unbekannte Aktion.');
    }
  }
}
