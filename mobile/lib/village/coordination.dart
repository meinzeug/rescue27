import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../mesh/mesh.dart';
import 'places.dart' show PlaceFix;

const kinds = {
  'message': 'Nachricht',
  'test': 'OFFLINE-TEST',
  'safe': 'Mir geht’s gut',
  'offer': 'Kann helfen',
  'help': 'Brauche Hilfe',
  'urgent': 'Dringende Bitte',
  'radio': 'Weitergesagte Durchsage',
  'role': 'Rolle anbieten',
  'location': 'Ort geteilt',
  'reply': 'Antwort',
  'decision': 'Aufgabenstand',
};
const answers = {
  'yes': 'Übernehme ich',
  'no': 'Geht gerade nicht',
  'done': 'Erledigt',
  'release': 'Wieder offen',
};
const tasks = {'help', 'urgent', 'role'};
String field(MeshEvent e, String key) =>
    e.data[key] is String ? e.data[key] as String : '';
String content(MeshEvent e) => e.revoked ? 'Zurückgenommen' : field(e, 'text');
String nameFor(MeshService service, String id) => id == service.id
    ? 'Du'
    : service.peers.where((p) => p.id == id).firstOrNull?.name ?? 'Kontakt';
bool current(MeshEvent e, DateTime now) =>
    !e.revoked && now.isBefore(e.expires);

/// The signing key of the requester and the original recipient are both
/// required for a response. An unrelated contact cannot claim another job.
/// Every requester selects the exact people who see the decision.
class Job {
  Job(this.root, this.copies, this.mine);
  final MeshEvent root;
  final List<MeshEvent> copies;
  final bool mine;
  final Map<String, MeshEvent> replies = {};
  MeshEvent? decision;
  List<String> get yes => replies.entries
      .where((r) => {'yes', 'done'}.contains(field(r.value, 'answer')))
      .map((r) => r.key)
      .toList();
  String choice(String id) =>
      sha256.convert(utf8.encode('$key/$id')).toString();
  bool selected(String id) =>
      decision != null && field(decision!, 'choice') == choice(id);
  bool get released =>
      !done &&
      assigned.isNotEmpty &&
      replies.entries.any(
        (e) =>
            selected(e.key) &&
            {'release', 'no'}.contains(field(e.value, 'answer')),
      );
  bool get conflict => yes.length > 1 && assigned.isEmpty;
  String get assigned => decision == null ? '' : field(decision!, 'helper');
  bool get done => decision != null && field(decision!, 'state') == 'done';
  bool get busy => assigned.isNotEmpty || yes.isNotEmpty;
  String answer(String id) =>
      replies[id] == null ? '' : field(replies[id]!, 'answer');
  bool stale(DateTime now) =>
      now.difference((decision ?? root).created) > const Duration(hours: 2);
  String get key => '${root.author}:${root.id}:${root.version}';
  Map<String, dynamic> get reference => {
    'task': root.id,
    'owner': root.author,
    'revision': root.version,
  };
}

class Coordination {
  Coordination(this.mesh, {DateTime? time}) : now = time ?? DateTime.now() {
    final events = mesh.events.where((e) => current(e, now)).toList();
    final index = <String, Job>{};
    for (final e in events.where((e) => tasks.contains(e.kind))) {
      final slot = '${e.author}:${e.id}:${e.version}';
      (index[slot] ??= Job(e, [], e.author == mesh.id)).copies.add(e);
    }
    for (final e in events.where(
      (e) => e.kind == 'reply' || e.kind == 'decision',
    )) {
      final job =
          index['${field(e, 'owner')}:${field(e, 'task')}:${e.data['revision']}'];
      if (job == null) continue;
      if (e.kind == 'reply' &&
          e.recipient == job.root.author &&
          job.copies.any((c) => c.recipient == e.author) &&
          answers.containsKey(field(e, 'answer')) &&
          e.id == replyId(job)) {
        if ((job.replies[e.author]?.version ?? 0) < e.version) {
          job.replies[e.author] = e;
        }
      } else if (e.kind == 'decision' &&
          e.author == job.root.author &&
          job.copies.any((c) => c.recipient == e.recipient) &&
          e.id == decisionId(job) &&
          (job.decision?.version ?? 0) < e.version) {
        job.decision = e;
      }
    }
    jobs = index.values.toList()
      ..sort((a, b) => priority(a).compareTo(priority(b)));
    status =
        events
            .where((e) => {'safe', 'offer', 'radio'}.contains(e.kind))
            .toList()
          ..sort((a, b) => b.created.compareTo(a.created));
  }
  final MeshService mesh;
  final DateTime now;
  late final List<Job> jobs;
  late final List<MeshEvent> status;
  int priority(Job j) =>
      (j.done ? 20 : 0) +
      (j.root.kind == 'urgent' ? 0 : 4) +
      (j.busy && !j.conflict ? 2 : 0) +
      (j.root.kind == 'role' ? 1 : 0);
  bool get needsHelp =>
      jobs.any((j) => j.mine && !j.done && j.root.kind != 'role');
  bool get active =>
      jobs.any((j) => !j.done) ||
      status.any((e) => e.kind == 'offer' && e.author == mesh.id);
  String replyId(Job j) => 'r-${j.root.author}-${j.root.id}-${j.root.version}';
  String decisionId(Job j) => 'd-${j.root.id}-${j.root.version}';

  Future<void> respond(Job j, String answer) async {
    if (j.mine ||
        !answers.containsKey(answer) ||
        !current(j.root, DateTime.now())) {
      return;
    }
    if (answer == 'yes' && (needsHelp || j.done || j.assigned.isNotEmpty)) {
      return;
    }
    if (answer == 'done' && j.answer(mesh.id) != 'yes') return;
    await mesh.send(
      recipients: [j.root.author],
      kind: 'reply',
      id: replyId(j),
      version: (j.replies[mesh.id]?.version ?? 0) + 1,
      data: {...j.reference, 'answer': answer, 'text': answers[answer]},
      ttl: j.root.expires.difference(DateTime.now()),
    );
  }

  /// Announcing the choice is a deliberate action by the original requester.
  /// Only the alias is sent, never the helper's address or inventory.
  Future<void> decide(Job j, String? helper, {bool done = false}) async {
    if (!j.mine || helper != null && !j.yes.contains(helper)) return;
    final label = helper == null ? '' : nameFor(mesh, helper);
    await mesh.send(
      recipients: j.copies.map((e) => e.recipient),
      kind: 'decision',
      id: decisionId(j),
      version: (j.decision?.version ?? 0) + 1,
      data: {
        ...j.reference,
        'helper': label,
        if (helper != null) 'choice': j.choice(helper),
        'state': done
            ? 'done'
            : helper == null
            ? 'open'
            : 'taken',
        'text': done
            ? 'Erledigt'
            : helper == null
            ? 'Wieder offen'
            : '$label kümmert sich',
      },
      ttl: j.root.expires.difference(DateTime.now()),
    );
  }

  /// Never infer willingness from a person's inventory. Only consider
  /// voluntary offers addressed to this device. A near match requires recent,
  /// reciprocal fixes whose uncertainty still fits the neighbourhood radius.
  ({MeshPeer peer, String why, int score})? volunteer(String need) {
    final active = mesh.events.where(
      (e) => current(e, now) && e.kind == 'location',
    );
    PlaceFix? fix(String author, String target) {
      final e = active
          .where((e) => e.author == author && e.recipient == target)
          .lastOrNull;
      return e == null ? null : PlaceFix.parse(e.data);
    }

    final candidates = <({MeshPeer peer, String why, int score})>[];
    for (final peer in mesh.peers) {
      final offer = status
          .where((e) => e.author == peer.id && e.kind == 'offer')
          .firstOrNull;
      if (offer == null ||
          jobs.any(
            (j) =>
                !j.done &&
                ((j.root.author == peer.id && j.root.kind != 'role') ||
                    j.answer(peer.id) == 'yes' ||
                    j.selected(peer.id)),
          )) {
        continue;
      }
      final skills = content(offer).toLowerCase();
      final match =
          [
                'strom|akku|laden|powerbank|kabel',
                'radio|information|nachricht',
                'trinkwasser|wasser',
                'versorgung|einkauf',
                'lampe|licht',
                'decke|warm',
                'übersicht|überblick|koordination',
              ]
              .map(RegExp.new)
              .any(
                (pattern) =>
                    pattern.hasMatch(need.toLowerCase()) &&
                    pattern.hasMatch(skills),
              );
      final a = fix(mesh.id, peer.id), b = fix(peer.id, mesh.id);
      final distance = a?.metersFrom(b, now);
      final near =
          distance != null && distance + a!.accuracy + b!.accuracy < 2500;
      final reasons = [
        if (match) 'passendes Angebot' else 'Hilfe angeboten',
        if (peer.direct)
          'direkt erreichbar'
        else if (peer.viaRelay)
          'über andere erreichbar',
        if (near) 'in der Nähe',
      ];
      candidates.add((
        peer: peer,
        why: reasons.join(' · '),
        score:
            (match ? 8 : 0) +
            (peer.direct
                ? 4
                : peer.viaRelay
                ? 2
                : 0) +
            (near ? 1 : 0),
      ));
    }
    candidates.sort((a, b) => b.score.compareTo(a.score));
    return candidates.firstOrNull;
  }

  Job? get suggested {
    if (needsHelp ||
        jobs.any((j) => !j.done && !j.mine && j.answer(mesh.id) == 'yes')) {
      return null;
    }
    final candidates = jobs.where(
      (j) =>
          !j.mine &&
          !j.busy &&
          !j.done &&
          j.answer(mesh.id).isEmpty &&
          !j.stale(now),
    );
    return candidates.where((j) => j.root.kind == 'urgent').firstOrNull ??
        candidates
            .where(
              (j) => mesh.peers.any(
                (p) => p.id == j.root.author && (p.direct || p.viaRelay),
              ),
            )
            .firstOrNull ??
        candidates.firstOrNull;
  }

  String suggestion(Job j, List<String> inventory) {
    final need = content(j.root).toLowerCase();
    final have = inventory.join(' ').toLowerCase();
    for (final rule in const [
      (
        'strom|ladestrom|akku|laden|powerbank',
        'powerbank|solar',
        'Ist deine Powerbank geladen und kannst du Strom anbieten?',
      ),
      (
        'kabel|laden|akku',
        'ladekabel|usb',
        'Passt dein Ladekabel? Frag kurz nach dem Anschluss.',
      ),
      (
        'radio|information|durchsage',
        'radio',
        'Kannst du die Durchsage mit Sender und Uhrzeit weitergeben?',
      ),
      (
        'licht|dunkel|lampe',
        'lampe|laterne',
        'Funktioniert deine Lampe und kannst du sie anbieten?',
      ),
      (
        'wasser|trinken',
        'wasser',
        'Kannst du abgepacktes Trinkwasser anbieten?',
      ),
      ('decke|kalt|wärme', 'decke', 'Hast du eine freie Decke?'),
    ]) {
      if (RegExp(rule.$1).hasMatch(need) && RegExp(rule.$2).hasMatch(have)) {
        return rule.$3;
      }
    }
    return 'Frag kurz nach, was noch gebraucht wird.';
  }
}
