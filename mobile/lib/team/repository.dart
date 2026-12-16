import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_functions/cloud_functions.dart';
import '../cloud.dart';
import 'access.dart';

List<JsonMap> entries(Object? items) =>
    items == null ? [] : (items as List).cast<JsonMap>().toList();
bool _network(Object e) =>
    e is TimeoutException ||
    e is SocketException ||
    e is FirebaseFunctionsException &&
        const {'unavailable', 'deadline-exceeded'}.contains(e.code);
bool _denied(Object e) =>
    e is FirebaseFunctionsException &&
    const {'unauthenticated', 'permission-denied'}.contains(e.code);

const _demoFriends = [
  {'uid': 'peer4', 'name': 'Mara'},
  {'uid': 'peer5', 'name': 'Emil'},
  {'uid': 'peer6', 'name': 'Sina'},
];

/// The live gateway is the only authority for team and role. A confirmed
/// snapshot can be read on a network failure but can never queue a mutation.
class DeskRepository {
  DeskRepository(this.profile, this.name, this.gateway, {DeskAccess? storage})
    : access = storage ?? DeskAccess(profile);

  final String profile, name;
  final Gateway? gateway;
  final DeskAccess access;
  bool get exercise => gateway == null;
  bool offline = false;
  int confirmedAt = 0;
  JsonMap? team;
  List<JsonMap> invites = [], friends = [];
  String seat = 'Leitung';
  String get codeSeat => exercise ? seat : 'live';
  String get uid => exercise ? 'seat-$seat' : profile;
  String get role => exercise ? seat : team?['role'] ?? '';
  String get subject => '${team?['id']}|$uid|$role';
  bool get canRead => team != null && (exercise || access.current(confirmedAt));
  bool get canWrite => canRead && !offline;
  bool get manages => canWrite && role == 'Leitung';
  bool get coordinates => canWrite && role != 'Lage';
  List<JsonMap> get members => entries(team?['members']);
  List<JsonMap> get tasks => entries(team?['tasks']);
  List<JsonMap> get notes => entries(team?['notes']);
  List<JsonMap> get pending => entries(team?['pending']);
  List<JsonMap> get candidates => friends
      .where((f) => ![...members, ...pending].any((m) => m['uid'] == f['uid']))
      .toList();
  bool canEdit(JsonMap task) => canWrite && (coordinates || task['uid'] == uid);
  String person(String id) => id.isEmpty
      ? 'Noch offen'
      : members.where((m) => m['uid'] == id).firstOrNull?['name'] ??
            'Ehemaliges Mitglied';

  JsonMap _initial() => {
    'id': 'exercise',
    'name': 'Übung Nachbarschaft',
    'members': [
      for (final (i, role) in teamRoles.indexed)
        {
          'uid': 'seat-$role',
          'role': role,
          'name': [name, 'Carla', 'Ben'][i],
        },
      {'uid': 'peer4', 'role': 'Lage', 'name': 'Mara'},
    ],
    'pending': <JsonMap>[],
    'tasks': [
      {
        'id': 'first',
        'title': 'Rückmeldungen der Nachbarn bündeln',
        'uid': 'seat-Lage',
        'note': 'Nur bestätigte Rückmeldungen zusammenfassen.',
        'due': 0,
        'status': 'Offen',
        'version': 1,
      },
      {
        'id': 'second',
        'title': 'Akkus der Funkgeräte prüfen',
        'uid': 'seat-Koordination',
        'note': '',
        'due': 0,
        'status': 'In Arbeit',
        'version': 1,
      },
    ],
    'notes': <JsonMap>[],
  };

  JsonMap _verified(JsonMap value) {
    final t = value['team'] as JsonMap;
    final self = entries(t['members']).where((m) => m['uid'] == profile);
    if (t['id'] is! String ||
        (t['id'] as String).isEmpty ||
        t['name'] is! String ||
        !teamRoles.contains(t['role']) ||
        self.length != 1 ||
        self.single['role'] != t['role'] ||
        t['tasks'] is! List ||
        t['notes'] is! List) {
      throw const DeskException(
        'Die Mitgliedschaft konnte nicht bestätigt werden.',
      );
    }
    return t;
  }

  void _clear() {
    team = null;
    offline = false;
    confirmedAt = 0;
    friends = [];
    invites = [];
  }

  Future<void> refresh() async {
    if (exercise) {
      if (!teamRoles.contains(seat)) throw const FormatException();
      team = await access.readExercise() ?? _initial();
      friends = [..._demoFriends];
      return;
    }
    JsonMap answer;
    try {
      answer = await gateway!({
        'action': 'teamGet',
      }).timeout(const Duration(seconds: 9));
    } catch (e) {
      _clear();
      if (!_network(e)) {
        await access.forgetConfirmation();
        rethrow;
      }
      final cache = await access.confirmed();
      if (cache == null || !await access.hasCode(codeSeat)) {
        throw const DeskException(
          'Keine gültige Offline-Freigabe. Verbinde dich zur Rollenprüfung mit dem Internet.',
        );
      }
      team = _verified(cache);
      confirmedAt = cache['at'];
      offline = true;
      return;
    }
    // Never recover stale rights from an explicit rejection or invalid answer.
    _clear();
    try {
      if (answer['uid'] != profile || !answer.containsKey('team')) {
        throw const DeskException('Die Kontoprüfung ist fehlgeschlagen.');
      }
      if (answer['team'] == null) {
        await access.forgetConfirmation();
      } else {
        final next = _verified(answer);
        final stamp = access.now;
        await access.confirm(next, stamp);
        confirmedAt = stamp;
        team = next;
      }
      invites = entries(answer['invites']);
      friends = [
        for (final f in entries(answer['friends']))
          {'uid': f['uid'] ?? f['id'], 'name': f['name']},
      ];
    } catch (_) {
      _clear();
      await access.forgetConfirmation();
      rethrow;
    }
  }

  Future<void> change(String action, JsonMap input) async {
    if (offline || (team != null && !canRead)) {
      throw const DeskException(
        'Teamänderungen benötigen eine aktuelle Online-Prüfung.',
      );
    }
    if (exercise) {
      await _simulate(action, input);
      return;
    }
    try {
      final result = await gateway!({
        ...input,
        'action': action,
        if (team != null && action != 'teamJoin' && action != 'teamCreate')
          'expectedTeam': team!['id'],
        'opId': randomToken(),
      });
      if (result['ok'] != true) {
        throw const DeskException('Keine Bestätigung erhalten.');
      }
      if (action == 'teamLeave') {
        _clear();
        await access.forgetConfirmation();
      }
    } catch (e) {
      if (_denied(e)) {
        _clear();
        await access.forgetConfirmation();
      } else if (_network(e)) {
        offline = true;
        throw const DeskException(
          'Verbindung unterbrochen. Prüfe den Stand vor einem erneuten Versuch.',
        );
      }
      rethrow;
    }
    await refresh();
  }

  Future<void> _simulate(String action, JsonMap input) async {
    const no = DeskException(
      'Diese Aktion ist für deine Übungsrolle gesperrt.',
    );
    if (!canWrite) throw no;
    final next = jsonDecode(jsonEncode(team)) as JsonMap;
    final people = next['members'] as List,
        board = next['tasks'] as List,
        waiting = next['pending'] as List,
        journal = next['notes'] as List;
    final who = input['uid'];
    switch (action) {
      case 'teamInvite':
        if (!manages || !teamRoles.skip(1).contains(input['role'])) throw no;
        final friend = candidates.singleWhere((f) => f['uid'] == who);
        waiting.add({...friend, 'role': input['role']});
      case 'simulateJoin':
        if (!manages) throw no;
        final join = waiting.singleWhere((m) => m['uid'] == who);
        waiting.remove(join);
        people.add(join);
      case 'teamMember':
        if (!manages || who is! String || who.startsWith('seat-')) throw no;
        if (input['role'] == 'remove') {
          people.removeWhere((m) => m['uid'] == who);
          waiting.removeWhere((m) => m['uid'] == who);
          for (final t in board.where((t) => t['uid'] == who)) {
            t['uid'] = '';
            t['version']++;
          }
        } else {
          if (!teamRoles.skip(1).contains(input['role'])) throw no;
          people.singleWhere((m) => m['uid'] == who)['role'] = input['role'];
        }
      case 'teamTask':
        final old =
            board.where((t) => t['id'] == input['id']).firstOrNull as JsonMap?;
        if (old == null && (input['id'] != null || !coordinates)) throw no;
        if (old != null &&
            (!canEdit(old) || old['version'] != input['version'])) {
          throw no;
        }
        if (input['status'] == 'Entfernt' && coordinates && old != null) {
          board.remove(old);
        } else {
          if (!teamStates.contains(input['status'])) throw no;
          if (!coordinates &&
              input.keys.any((k) => !{'id', 'version', 'status'}.contains(k))) {
            throw no;
          }
          if (old == null && board.length >= 100) {
            throw const DeskException('Das Aufgabenboard ist voll.');
          }
          final row = <String, dynamic>{
            ...?old,
            ...input,
            'id': old?['id'] ?? randomToken(),
            'version': (old?['version'] ?? 0) + 1,
          };
          if (!people.any((m) => m['uid'] == row['uid']) && row['uid'] != '') {
            throw no;
          }
          if (old != null) board.remove(old);
          board.insert(0, row);
        }
      case 'teamNote':
        journal.insert(0, {
          'id': randomToken(),
          'at': access.now,
          'name': person(uid),
          'text': input['text'],
        });
        if (journal.length > 100) journal.removeLast();
      default:
        throw no;
    }
    await access.saveExercise(next);
    team = next;
  }
}
