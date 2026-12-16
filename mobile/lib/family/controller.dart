import 'dart:async';
import 'dart:convert';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import '../cloud.dart' show Gateway, JsonMap, vault;
import '../mesh/mesh.dart';
import '../preparedness/sync.dart';
import 'catalog.dart';
import 'transfer.dart';

List<JsonMap> _rows(dynamic list) =>
    list is List ? list.whereType<JsonMap>().toList() : [];
List<String> _strings(dynamic list) =>
    list is List ? list.whereType<String>().toList() : [];
JsonMap _map(dynamic value) => value is JsonMap ? value : {};
String _key(String name, String unit) => jsonEncode([
  name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' '),
  unit.trim().toLowerCase(),
]);
bool _validText(dynamic s, int limit) =>
    s is String &&
    s.trim().isNotEmpty &&
    s.length <= limit &&
    !RegExp(r'[<>\x00-\x1f]').hasMatch(s);
bool _validAmount(dynamic n) => n is num && n.isFinite && n > 0 && n <= 1e9;
bool _validRow(JsonMap row, DateTime now) =>
    row['place'] == 'Regal' &&
    row['recipe'] == null &&
    _validAmount(row['qty']) &&
    (row['date'] == null ||
        row['date'] == '' ||
        row['date'].compareTo(now.toIso8601String().substring(0, 10)) >= 0) &&
    (row['deadline'] == null || row['deadline'] > now.millisecondsSinceEpoch);
bool _custom(JsonMap row, DateTime now) =>
    row['product'] == null &&
    shareCategories.contains(row['category']) &&
    _validText(row['name'], 240) &&
    _validText(row['unit'], 240) &&
    _validRow(row, now);
String _identity(JsonMap row) =>
    jsonEncode([row['name'], row['unit'], row['category']]);

/// Match a cached grant against the local row even between two syncs.
/// A quantity edit can travel offline. Reusing an ID for a different item
/// never inherits the earlier consent.
List<String> matchingFamilyGrants(JsonMap? state, JsonMap member) {
  final identities = {
    for (final g in _rows(member['customGrants'])) g['id']: _identity(g),
  };
  final approved = _strings(member['customIds']).toSet();
  return [
    for (final item in _rows(state?['stock']))
      if (approved.contains(item['id']) &&
          identities[item['id']] == _identity(item))
        item['id'] as String,
  ];
}

bool _allowedProduct(JsonMap row, String id, List<String> categories) {
  final category = familyCategories[id];
  return category != null &&
      categories.contains(category) &&
      row['recipe'] == null &&
      (row['category'] == null ||
          row['category'] == '' ||
          row['category'] == category);
}

/// A new allowlisted summary for each recipient. Never serialize the raw cart,
/// personal medication, prices, private names, or cooking history to a peer.
JsonMap? familySummary(
  JsonMap? state,
  List<String> categories,
  List<String> customIds,
  int stamp, {
  DateTime? at,
}) {
  if (state == null || categories.isEmpty && customIds.isEmpty) return null;
  final now = at ?? DateTime.now(),
      counts = <String, num>{},
      pending = <String, num>{},
      custom = <String, JsonMap>{};
  num? liters = categories.contains('Wasser') ? 0 : null,
      kcal = categories.contains('Essen') ? 0 : null;
  for (final row in _rows(state['stock'])) {
    if (!_validRow(row, now)) continue;
    final id = row['product'];
    final qty = row['qty'] as num;
    if (id == null) {
      if (!customIds.contains(row['id']) || !_custom(row, now)) continue;
      final k = _key(row['name'], row['unit']);
      final item = custom.putIfAbsent(
        k,
        () => {'name': row['name'], 'unit': row['unit'], 'qty': 0},
      );
      item['qty'] += qty;
      if (row['category'] == 'Wasser' &&
          liters != null &&
          _validAmount(row['liters'])) {
        liters += (row['liters'] as num) * qty;
      }
      if (row['category'] == 'Essen' &&
          kcal != null &&
          _validAmount(row['kcal'])) {
        kcal += (row['kcal'] as num) * qty;
      }
    } else if (id is String && _allowedProduct(row, id, categories)) {
      counts[id] = (counts[id] ?? 0) + qty;
      if (liters != null) liters += (familyLiters[id] ?? 0) * qty;
      if (kcal != null) kcal += (familyKcal[id] ?? 0) * qty;
    }
  }
  for (final row in _rows(state['cart'])) {
    final id = row['product'];
    if (id is String &&
        _allowedProduct(row, id, categories) &&
        _validAmount(row['qty'])) {
      pending[id] = (pending[id] ?? 0) + (row['qty'] as num);
    }
  }
  if (categories.isEmpty && custom.isEmpty) return null;
  return {
    'people': state['people'],
    'days': state['days'],
    'updatedAt': stamp,
    'liters': liters,
    'kcal': kcal,
    'counts': counts,
    'pending': pending,
    'custom': custom.values.toList(),
  };
}

class FamilyController extends ChangeNotifier {
  FamilyController(
    this.profile,
    this.mesh, {
    this.gateway,
    bool Function()? paused,
  }) {
    _link = FamilyTransfer(mesh, _receive, paused: paused);
    _changes = PantryStore.changes.where((p) => p == profile).listen((_) {
      unawaited(_local());
    });
    mesh.addListener(_contacts);
  }
  final String profile;
  final MeshService mesh;
  final Gateway? gateway;
  late final StreamSubscription<String> _changes;
  late final FamilyTransfer _link;
  bool _closed = false, _loaded = false;
  bool online = false, busy = false;
  String? error;
  String get _store => 'r27.family.1.$profile';
  bool get account => gateway != null;
  List<MeshPeer> get peers => mesh.peers;
  JsonMap _db = {}, _stock = {};
  int get pantryVersion => _stock['version'] as int? ?? 0;
  JsonMap? get _state => _stock['state'] as JsonMap?;
  int get _stamp => _stock['changed'] as int? ?? 0;
  String get selectedId => _db['selected'] ?? 'local';
  String get ownLabel => _db['label'] ?? 'Mein Haushalt';
  DateTime? get syncedAt =>
      _db['at'] is int ? DateTime.fromMillisecondsSinceEpoch(_db['at']) : null;
  List<JsonMap> get _server => _rows(_db['groups']);
  JsonMap _field(String k) => _db[k] ??= <String, dynamic>{};
  JsonMap get _prefs => _field('prefs')[selectedId] ??= <String, dynamic>{};
  JsonMap get _grants => _field('grants');
  JsonMap get _incoming => _field('incoming');
  JsonMap get _links => _field('links');
  JsonMap get _saved => _prefs['scenarios'] ??= <String, dynamic>{};
  String _target(String group, String member) => '$group/$member';
  List<JsonMap> get customItems => [
    for (final r in _rows(_state?['stock']))
      if (_custom(r, DateTime.now()))
        {
          for (final k in ['id', 'name', 'qty', 'unit']) k: r[k],
        },
  ];
  JsonMap? get _mine => familySummary(_state, shareCategories, [
    for (final r in customItems) r['id'] as String,
  ], _stamp);
  List<JsonMap> get groups {
    final result = <JsonMap>[];
    final known = peers;
    for (final g in _server) {
      final members = <JsonMap>[];
      for (final m in _rows(g['members'])) {
        final self = m['id'] == g['me'];
        final key = _target(g['id'], m['id']);
        final peer = _links[key];
        final cached = _map(_incoming[key]);
        final fresh =
            peer != null &&
            cached['peer'] == peer &&
            cached['received'] is int &&
            cached['received'] > (_db['at'] ?? 0);
        members.add({
          ...m,
          if (self) 'customIds': matchingFamilyGrants(_state, m),
          'peerId': peer,
          'source': self
              ? 'Gerät'
              : fresh
              ? 'Funk'
              : 'Server',
          if (self) 'summary': _mine,
          if (!self && fresh) ...{
            'summary': cached['summary'],
            'categories': cached['categories'],
          },
        });
      }
      result.add({...g, 'members': members});
    }
    result.add({
      'id': 'local',
      'name': 'Vor Ort',
      'me': 'me',
      'invites': [],
      'owner': true,
      'members': <JsonMap>[
        {
          'id': 'me',
          'owner': true,
          'label': ownLabel,
          'categories': <String>[],
          'summary': _mine,
          'source': 'Gerät',
        },
        for (final peer in known) _localMember(peer),
      ],
    });
    return result;
  }

  JsonMap _localMember(MeshPeer p) {
    final grant = _map(_grants[p.id]),
        other = _map(_incoming[_target('local', p.id)]);
    return {
      'id': p.id,
      'label': other['label'] ?? p.name,
      'owner': false,
      'source': 'Funk',
      'summary': other['summary'],
      'categories': other['categories'] ?? <String>[],
      'toPeer': grant['categories'] ?? <String>[],
      'toPeerCustom': _map(grant['custom']).keys.toList(),
    };
  }

  JsonMap? get selected =>
      groups.where((g) => g['id'] == selectedId).firstOrNull;
  Set<String> get _ids => {
    for (final m in _rows(selected?['members'])) m['id'] as String,
  };
  Set<String> get included => _prefs['included'] == null
      ? _ids
      : _strings(_prefs['included']).toSet().intersection(_ids);
  Set<String> get withoutStock =>
      _strings(_prefs['without']).toSet().intersection(_ids);
  int? get targetDays => _prefs['days'] as int?;
  Map<String, int> get peopleOverride =>
      _map(_prefs['people']).cast<String, int>();
  Map<String, List<String>> get scenarios => {
    for (final e in _saved.entries) e.key: _strings(e.value['included']),
  };
  List<JsonMap> get customGoals => _rows(_prefs['goals']);
  num? goalFor(String name, String unit) => customGoals
      .where((r) => _key(r['name'], r['unit']) == _key(name, unit))
      .firstOrNull?['qty'];
  Future<void> select(String id) async {
    if (!groups.any((g) => g['id'] == id)) return;
    _db['selected'] = id;
    await _save();
  }

  Future<void> include(Set<String> ids) async {
    _prefs['included'] = ids.intersection(_ids).toList();
    await _save();
  }

  Future<void> options({
    required Set<String> withoutStock,
    required Map<String, int> peopleOverride,
    required int? targetDays,
  }) async {
    if (targetDays != null && ![7, 10, 14, 30, 60, 90].contains(targetDays) ||
        peopleOverride.values.any((n) => n < 1 || n > 12)) {
      throw Exception('Bitte prüfe Personen und Tage.');
    }
    _prefs.addAll({
      'without': withoutStock.intersection(_ids).toList(),
      'people': Map.of(peopleOverride),
      'days': targetDays,
    });
    await _save();
  }

  Future<void> saveScenario(String name) async {
    if (!_validText(name, 40) ||
        _saved.length >= 32 && !_saved.containsKey(name)) {
      throw Exception('Wähle einen kurzen Namen. Maximal 32 Szenarien.');
    }
    _saved[name] = {
      'included': included.toList(),
      'without': withoutStock.toList(),
      'people': Map.of(peopleOverride),
      'days': targetDays,
    };
    await _save();
  }

  Future<void> applyScenario(String name) async {
    final data = _map(_saved[name]);
    if (data.isNotEmpty) _prefs.addAll(data);
    await _save();
  }

  Future<void> removeScenario(String name) async {
    _saved.remove(name);
    await _save();
  }

  Future<void> customGoal(String name, String unit, num? quantity) async {
    if (!_validText(name, 240) ||
        !_validText(unit, 240) ||
        quantity != null && !_validAmount(quantity)) {
      throw Exception('Name, Menge und Einheit prüfen.');
    }
    final all = customGoals
      ..removeWhere((r) => _key(r['name'], r['unit']) == _key(name, unit));
    if (quantity != null) {
      all.add({'name': name, 'unit': unit, 'qty': quantity});
    }
    _prefs['goals'] = all;
    await _save();
  }

  Future<void> buy(String productId, int quantity) async {
    if (!familyProducts.containsKey(productId) || !_validAmount(quantity)) {
      throw Exception('Menge prüfen.');
    }
    await PantryStore.addShopping(profile, {
      'product': productId,
      'name': familyProducts[productId],
      'unit': familyUnits[productId],
      'pack': familyPacks[productId],
      'qty': quantity,
    });
    await _local();
  }

  Future<void> buyCustom(String name, String unit, num quantity) async {
    if (!_validText(name, 240) ||
        !_validText(unit, 240) ||
        !_validAmount(quantity)) {
      throw Exception('Bitte überprüfe den Artikel.');
    }
    await PantryStore.addShopping(profile, {
      'name': name,
      'unit': unit,
      'qty': quantity,
    });
    await _local();
  }

  Future<void> _tail = Future.value();
  Future<void> open() async {
    final raw = await vault.read(key: _store);
    if (_closed) return;
    if (raw != null) _db = jsonDecode(raw) as JsonMap;
    _loaded = true;
    await _local();
    _contacts();
  }

  Future<void> _local() async {
    if (!_loaded || _closed) return;
    try {
      final doc = await PantryStore.snapshot(profile);
      if (_closed) return;
      _stock = doc;
      final valid = {
        for (final row in _rows(_state?['stock']))
          if (_custom(row, DateTime.now())) row['id']: _identity(row),
      };
      var modified = false;
      for (final grant in _grants.values) {
        final ids = _map(grant['custom']);
        final before = ids.length;
        ids.removeWhere((k, v) => valid[k] != v);
        modified |= before != ids.length;
      }
      if (modified) {
        await _save();
      } else {
        _notify();
      }
    } catch (_) {
      error = 'Vorrat konnte nicht gelesen werden.';
      if (!_closed) notifyListeners();
    }
  }

  Set<String> _known = {};
  void _contacts() {
    if (!_loaded || _closed) return;
    final ids = peers.map((p) => p.id).toSet();
    if (setEquals(ids, _known) && _db['contactsChecked'] == true) return;
    _known = ids;
    _db['contactsChecked'] = true;
    _incoming.removeWhere((k, v) => !ids.contains(v['peer']));
    _links.removeWhere((k, v) => !ids.contains(v));
    _grants.removeWhere((k, v) => !ids.contains(k));
    unawaited(_safeSave());
  }

  Future<void> _safeSave() async {
    try {
      await _save();
    } catch (_) {
      if (!_closed) {
        error = 'Speicherung fehlgeschlagen.';
        notifyListeners();
      }
    }
  }

  Future<void> _save() async {
    if (_closed || !_loaded) return;
    final payload = jsonEncode(_db);
    final write = _tail.then((_) => vault.write(key: _store, value: payload));
    _tail = write.catchError((_) {});
    await write;
    _notify();
  }

  void _notify() {
    if (_closed) return;
    _broadcast();
    notifyListeners();
  }

  void disconnected() {
    if (_closed) return;
    if (online) {
      online = false;
      notifyListeners();
    }
    unawaited(_local());
  }

  Future<void> refresh() async {
    await _local();
    if (!_loaded || _closed || busy || !account) return;
    try {
      await run('familyGet');
    } catch (_) {
      /* Last good copy remains available. */
    }
  }

  Future<JsonMap> run(String action, [JsonMap fields = const {}]) async {
    if (gateway == null || busy || _closed || !_loaded) {
      throw Exception('Anmeldung und Verbindung erforderlich.');
    }
    busy = true;
    notifyListeners();
    try {
      if (action == 'familyShare' && _strings(fields['customIds']).isNotEmpty) {
        final state = await PantryStore.snapshot(profile);
        if (state['op'] != null ||
            state['other'] != null ||
            fields['pantryVersion'] != null &&
                fields['pantryVersion'] != state['version']) {
          throw Exception(
            'Bitte zuerst die Vorräte abgleichen und neu öffnen.',
          );
        }
      }
      final result = await gateway!({...fields, 'action': action});
      if (_closed) return {};
      online = true;
      error = null;
      if (action == 'familyPreview') return result;
      if (result['groups'] is! List) throw const FormatException();
      _db['groups'] = result['groups'];
      _db['at'] = DateTime.now().millisecondsSinceEpoch;
      final valid = <String>{
        'local',
        for (final g in _server) g['id'] as String,
      };
      final keys = <String>{
        for (final g in _server)
          for (final m in _rows(g['members'])) _target(g['id'], m['id']),
      };
      _links.removeWhere((k, v) => !keys.contains(k));
      _incoming.removeWhere(
        (k, v) => !k.startsWith('local/') && !keys.contains(k),
      );
      _field('prefs').removeWhere((k, v) => !valid.contains(k));
      if (result['id'] is String && valid.contains(result['id'])) {
        _db['selected'] = result['id'];
      }
      if (!valid.contains(selectedId) || _db['selected'] == null) {
        _db['selected'] = _server.firstOrNull?['id'] ?? 'local';
      }
      await _save();
      return result;
    } on FirebaseFunctionsException catch (e) {
      online = !['unavailable', 'deadline-exceeded'].contains(e.code);
      error = switch (e.code) {
        'aborted' => 'Vorratsstand geändert. Bitte neu laden.',
        'permission-denied' => 'Keine Freigabe für diese Aktion.',
        'not-found' ||
        'failed-precondition' => 'Einladung oder Verbund nicht mehr verfügbar.',
        'already-exists' => 'Dieser Name wird bereits verwendet.',
        'resource-exhausted' => 'Grenze erreicht. Bitte später versuchen.',
        'invalid-argument' => 'Bitte prüfe Namen, Einladung und Auswahl.',
        _ => 'Server nicht erreichbar. Letzter gespeicherter Stand.',
      };
      throw Exception(error);
    } catch (e) {
      if (e.toString().startsWith('Exception: Bitte zuerst')) rethrow;
      online = false;
      error =
          'Verbindung oder Speicherung fehlgeschlagen. Letzter gespeicherter Stand.';
      throw Exception(error);
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> shareLocal(
    String peerId,
    List<String> categories, {
    List<String> customIds = const [],
  }) async {
    if (!peers.any((p) => p.id == peerId) ||
        !categories.every(shareCategories.contains) ||
        customIds.length > 32) {
      throw Exception(
        'Empfänger oder Auswahl prüfen. Maximal 32 eigene Artikel.',
      );
    }
    final custom = {
      for (final r in _rows(_state?['stock']))
        if (customIds.contains(r['id']) && _custom(r, DateTime.now()))
          r['id'] as String: _identity(r),
    };
    if (custom.length != customIds.length) {
      throw Exception('Bitte prüfe die eigenen Artikel erneut.');
    }
    _grants[peerId] = {'categories': List.of(categories), 'custom': custom};
    await _save();
  }

  Future<void> labelLocal(String label) async {
    if (!_validText(label, 40)) {
      throw Exception('Name mit 1 bis 40 Zeichen erforderlich.');
    }
    _db['label'] = label.trim();
    await _save();
  }

  Future<void> link(String memberId, String? peerId) async {
    final key = _target(selectedId, memberId);
    if (selectedId == 'local' ||
        memberId == selected?['me'] ||
        !_ids.contains(memberId)) {
      throw Exception('Ungültiger Haushalt.');
    }
    if (peerId != null) {
      if (!peers.any((p) => p.id == peerId) ||
          _links.entries.any(
            (e) =>
                e.key.startsWith('$selectedId/') &&
                e.key != key &&
                e.value == peerId,
          )) {
        throw Exception('Funkkontakt fehlt oder ist bereits zugeordnet.');
      }
      _links[key] = peerId;
    } else {
      _links.remove(key);
    }
    _incoming.remove(key);
    await _save();
  }

  void _broadcast() {
    final out = <String, ({String peer, JsonMap data})>{};
    void add(
      String group,
      String from,
      String to,
      String peer,
      String label,
      List<String> categories,
      List<String> custom,
    ) {
      final summary = familySummary(_state, categories, custom, _stamp);
      out[_target(group, to)] = (
        peer: peer,
        data: {
          'group': group,
          'from': from,
          'to': to,
          // Keep the label field for older receivers, but never disclose
          // changes of a private household name after local withdrawal.
          'label': group == 'local' && categories.isEmpty && summary == null
              ? 'Haushalt'
              : label,
          'categories': categories,
          'summary': summary,
        },
      );
    }

    for (final e in _grants.entries) {
      add(
        'local',
        mesh.id,
        e.key,
        e.key,
        ownLabel,
        _strings(e.value['categories']),
        _map(e.value['custom']).keys.toList(),
      );
    }
    for (final g in _server) {
      final members = _rows(g['members']);
      final me = members.where((m) => m['id'] == g['me']).firstOrNull;
      if (me == null) continue;
      for (final m in members) {
        final peer = _links[_target(g['id'], m['id'])];
        if (peer == null) continue;
        final visible = _stock['other'] == null
            ? matchingFamilyGrants(_state, me)
            : <String>[];
        add(
          g['id'],
          g['me'],
          m['id'],
          peer,
          me['label'],
          _strings(me['categories']),
          visible,
        );
      }
    }
    _link.set(out);
  }

  bool _receive(String peer, JsonMap payload) {
    if (_closed || !_loaded || !peers.any((p) => p.id == peer)) return false;
    final group = payload['group'], from = payload['from'], to = payload['to'];
    if (group is! String ||
        from is! String ||
        to is! String ||
        !_validText(payload['label'], 40)) {
      return false;
    }
    final key = _target(group, from);
    if (group == 'local') {
      if (peer != from || to != mesh.id) return false;
    } else {
      if (_links[key] != peer ||
          !_server.any((g) => g['id'] == group && g['me'] == to)) {
        return false;
      }
    }
    final cats = _strings(payload['categories']);
    if (cats.length > 4 || !cats.every(shareCategories.contains)) return false;
    final source = payload['summary'];
    final now = DateTime.now().millisecondsSinceEpoch;
    JsonMap? summary;
    if (source != null) {
      if (source is! JsonMap ||
          source['people'] is! int ||
          source['people'] < 1 ||
          source['people'] > 12 ||
          ![7, 10, 14, 30, 60, 90].contains(source['days']) ||
          source['updatedAt'] is! int ||
          source['updatedAt'] > now + 300000 ||
          source['updatedAt'] < 0) {
        return false;
      }
      summary = {
        'people': source['people'],
        'days': source['days'],
        'updatedAt': source['updatedAt'],
      };
      for (final field in ['counts', 'pending']) {
        final items = _map(source[field]);
        if (items.entries.any(
          (e) =>
              !cats.contains(familyCategories[e.key]) || !_validAmount(e.value),
        )) {
          return false;
        }
        summary[field] = items;
      }
      for (final e in {'liters': 'Wasser', 'kcal': 'Essen'}.entries) {
        final n = source[e.key];
        if (cats.contains(e.value)
            ? n is! num || !n.isFinite || n < 0 || n > 1e14
            : n != null) {
          return false;
        }
        summary[e.key] = n;
      }
      final rows = _rows(source['custom']);
      if (rows.length > 32 ||
          rows.any(
            (r) =>
                !_validText(r['name'], 240) ||
                !_validText(r['unit'], 240) ||
                !_validAmount(r['qty']),
          )) {
        return false;
      }
      summary['custom'] = [
        for (final r in rows)
          {
            for (final k in ['name', 'unit', 'qty']) k: r[k],
          },
      ];
    }
    if (group == 'local' && cats.isEmpty && summary == null) {
      // Fall back to the paired contact name. Keep the sender's empty
      // grant so a later direct connection can repeat the withdrawal.
      _incoming.remove(key);
    } else {
      _incoming[key] = {
        'peer': peer,
        'label': payload['label'],
        'received': now,
        'summary': summary,
        'categories': cats,
      };
    }
    unawaited(_safeSave());
    return true;
  }

  Future<void> erase() async {
    if (!_closed) dispose();
    await _tail;
    await vault.delete(key: _store);
  }

  @override
  void dispose() {
    if (_closed) return;
    _closed = true;
    _link.dispose();
    mesh.removeListener(_contacts);
    unawaited(_changes.cancel());
    super.dispose();
  }
}
