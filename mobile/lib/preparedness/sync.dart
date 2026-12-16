import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import '../cloud.dart' show Gateway, JsonMap, vault;

/// The stock and its optimistic revision are one encrypted write. Replaying a
/// request after a cut connection uses its original idempotency key.
class PantryStore {
  static final _changes = StreamController<String>.broadcast();
  static Stream<String> get changes => _changes.stream;
  static Future<JsonMap> snapshot(String profile) =>
      _queue(() => _load(profile));
  static Future<void> addShopping(String profile, JsonMap row) async {
    await _queue(() async {
      final doc = await _load(profile);
      final state = doc['state'] ??= {
        'people': 2,
        'days': 14,
        'start': DateTime.now().toIso8601String().substring(0, 10),
        'market': 'Netto',
        'stock': [],
        'cart': [],
        'favorites': [],
        'done': {},
        'dinners': {},
        'prices': {},
        'servings': {},
        'cook': null,
      };
      (state['cart'] as List).add({
        ...row,
        'id': _operation(),
        'market': state['market'],
        'checked': false,
      });
      doc['op'] = _operation();
      doc['changed'] = DateTime.now().millisecondsSinceEpoch;
      await _write(profile, doc);
    });
    PantrySync.forProfile(profile)?._changed();
  }

  static String _key(String profile) => 'r27.pantry.1.$profile';
  static Future<void> _tail = Future.value();
  static final _available = <String, List<dynamic>>{};
  static final _rand = Random.secure();
  static String _operation() =>
      base64Url.encode(List.generate(18, (_) => _rand.nextInt(256)));
  static Future<T> _queue<T>(Future<T> Function() task) {
    final work = _tail.then((_) => task());
    _tail = work.then<void>((_) {}, onError: (Object _) {});
    return work;
  }

  static Future<JsonMap> _load(String profile) async {
    final raw = await vault.read(key: _key(profile));
    if (raw == null) return {'version': 0};
    final doc = jsonDecode(raw) as JsonMap;
    if (doc['format'] != 2) {
      final migrated = {'state': parse(raw), 'version': 0, 'op': _operation()};
      await _write(profile, migrated);
      return migrated;
    }
    if (doc['state'] != null) {
      _available[profile] = parse(jsonEncode(doc['state']))['stock'] as List;
    }
    return doc;
  }

  static Future<void> _write(String profile, JsonMap doc) async {
    doc['format'] = 2;
    await vault.write(key: _key(profile), value: jsonEncode(doc));
    _changes.add(profile);
    if (doc['state'] != null) {
      _available[profile] = doc['state']['stock'] as List;
    }
  }

  static Future<JsonMap?> read(String profile) =>
      _queue(() async => (await _load(profile))['state'] as JsonMap?);
  static Future<void> save(String profile, String raw) async {
    final value = parse(raw);
    await _queue(() async {
      final doc = await _load(profile);
      doc['state'] = value;
      doc['changed'] = DateTime.now().millisecondsSinceEpoch;
      doc['op'] = _operation();
      await _write(profile, doc);
    });
    PantrySync.forProfile(profile)?._changed();
  }

  static Future<void> erase(String profile) => _queue(() async {
    _available.remove(profile);
    await vault.delete(key: _key(profile));
  });

  static Map<String, dynamic> parse(String raw) {
    final value = jsonDecode(raw) as Map<String, dynamic>;
    if (value['stock'] is! List ||
        value['cart'] is! List ||
        value['people'] is! int ||
        value['days'] is! int ||
        !(value['stock'] as List).every((e) => e is Map && e['qty'] is num)) {
      throw const FormatException('Vorratsdaten unvollständig');
    }
    return value;
  }

  static List<String> equipment(String profile) =>
      available(_available[profile] ?? const [], DateTime.now());

  @visibleForTesting
  static List<String> available(List<dynamic> stock, DateTime now) {
    const allowed = {
      'torch': 'Taschenlampe',
      'powerbank': 'Powerbank',
      'radio': 'Radio',
      'water': 'Trinkwasser',
    };
    final date = now.toIso8601String().substring(0, 10);
    final items = <String>{};
    for (final row in stock.whereType<Map>()) {
      final product = allowed[row['product']];
      if (product == null ||
          row['place'] != 'Regal' ||
          row['qty'] is! num ||
          (row['qty'] as num) <= 0) {
        continue;
      }
      if (row['deadline'] is num &&
          row['deadline'] <= now.millisecondsSinceEpoch) {
        continue;
      }
      final until = row['date'];
      if (until is String && until.isNotEmpty && until.compareTo(date) < 0) {
        continue;
      }
      items.add(product);
    }
    return items.toList();
  }
}

class PantrySync extends ChangeNotifier {
  PantrySync(this.profile, this.gateway) {
    _active[profile] = this;
  }
  final String profile;
  final Gateway gateway;
  static final _active = <String, PantrySync>{};
  static PantrySync? forProfile(String profile) => _active[profile];
  String message = 'Vorrat wird abgeglichen';
  JsonMap? _remote;
  bool pending = false;
  bool get choice => _remote != null;
  bool _closed = false, _again = false;
  int _readers = 0;
  Future<void>? _work;
  Timer? _timer;
  void enter() {
    _readers++;
    unawaited(sync());
  }

  void leave() {
    _readers--;
    if (!_closed) unawaited(sync());
  }

  void _changed() {
    if (_closed) return;
    pending = true;
    message = choice
        ? 'Zwei Vorratsstände vorhanden'
        : 'Lokal gespeichert · Abgleich ausstehend';
    notifyListeners();
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 450), () => unawaited(sync()));
  }

  @override
  void dispose() {
    if (_active[profile] == this) _active.remove(profile);
    _closed = true;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> sync() {
    if (_closed) return Future.value();
    if (_work != null) {
      _again = true;
      return _work!;
    }
    return _work = _drain().whenComplete(() => _work = null);
  }

  Future<void> _drain() async {
    do {
      _again = false;
      try {
        final doc = await PantryStore._queue(() => PantryStore._load(profile));
        if (_closed) return;
        pending = doc['op'] != null;
        _remote = doc['other'] as JsonMap?;
        if (!choice || !pending && _readers == 0) {
          if (choice) {
            await _apply(_remote!, null);
          } else {
            final op = doc['op'] as String?;
            try {
              final result = await gateway(
                op == null
                    ? {'action': 'pantryGet'}
                    : {
                        'action': 'pantryPut',
                        'state': doc['state'],
                        'baseVersion': doc['version'],
                        'operationId': op,
                      },
              );
              if (!_closed) await _apply(result, op);
            } on FirebaseFunctionsException catch (e) {
              if (_closed || e.code != 'aborted' || op == null) rethrow;
              final latest = await gateway({'action': 'pantryGet'});
              if (!_closed) await _apply(latest, null);
            }
          }
        }
        message = choice
            ? (pending
                  ? 'Zwei Vorratsstände vorhanden'
                  : 'Neuer Stand im Konto')
            : pending
            ? 'Lokal gespeichert · Abgleich ausstehend'
            : 'Mit deinem Konto abgeglichen';
      } catch (e) {
        message =
            e is FirebaseFunctionsException && e.code == 'invalid-argument'
            ? 'Abgleich fehlgeschlagen · Eingaben prüfen'
            : pending
            ? 'Lokal gespeichert · Abgleich ausstehend'
            : 'Abgleich derzeit nicht möglich';
      }
      if (!_closed) notifyListeners();
    } while (_again && !_closed);
  }

  Future<void> _apply(JsonMap remote, String? sent) =>
      PantryStore._queue(() async {
        final doc = await PantryStore._load(profile);
        if (_closed) return;
        final version = remote['version'] as int;
        if (version < doc['version'] || version == 0 && sent != null) {
          throw const FormatException('Vorratsversion');
        }
        if (version > doc['version']) {
          PantryStore.parse(jsonEncode(remote['state']));
          if (sent != null) {
            if (sent == doc['op']) {
              doc.remove('op');
            } else {
              _again = true;
            }
            doc['version'] = version;
          } else if (doc['op'] != null || _readers > 0) {
            doc['other'] = remote;
          } else {
            doc['state'] = remote['state'];
            doc['changed'] = remote['updatedAt'];
            doc['version'] = version;
            doc.remove('other');
          }
          await PantryStore._write(profile, doc);
        }
        pending = doc['op'] != null;
        _remote = doc['other'] as JsonMap?;
      });
  String _describe(dynamic state) {
    if (state == null) return 'noch leer';
    final rows = state['stock'] as List;
    return '${state["people"]} Pers. · ${state["days"]} Tage · ${rows.length} Einträge im Vorrat · ${(state["cart"] as List).length} im Einkauf';
  }

  Future<String> comparison() async {
    final here = await PantryStore.read(profile);
    return 'Auf diesem Handy\n${_describe(here)}\n\nIm Konto\n${_describe(_remote?["state"])}\n\nDie Auswahl ersetzt den anderen Stand einschließlich Einkauf, Plan und Rezeptfortschritt.';
  }

  Future<bool> resolve({required bool keepLocal}) async {
    final changed = await PantryStore._queue(() async {
      final doc = await PantryStore._load(profile);
      final other = doc['other'];
      if (_closed || other == null || other['version'] != _remote?['version']) {
        return false;
      }
      doc['version'] = other['version'];
      if (keepLocal) {
        if (doc['op'] == null) return false;
        doc['op'] = PantryStore._operation();
      } else {
        doc['state'] = other['state'];
        doc['changed'] = other['updatedAt'];
        doc.remove('op');
      }
      doc.remove('other');
      await PantryStore._write(profile, doc);
      _remote = null;
      pending = keepLocal;
      return true;
    });
    if (changed && !_closed) {
      message = keepLocal ? 'Abgleich ausstehend' : 'Kontostand geladen';
      notifyListeners();
      unawaited(sync());
    }
    return changed;
  }
}
