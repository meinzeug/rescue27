import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';
import '../cloud.dart';
import '../quick_access.dart' show quickExitChecks;
import '../preparedness/handbook.dart';
import '../calls/view.dart';
import '../lending/contact.dart';
import '../family/access.dart';
import '../preparedness/pantry.dart';
import '../auth.dart';
import '../team/desk.dart';
import '../mesh/mesh.dart';
import 'coordination.dart';
import 'places.dart';
import 'mode.dart';
part 'compose.dart';
part 'setup.dart';
part 'guides.dart';
part 'field_test.dart';

const _forest = Color(0xff143d31),
    _gold = Color(0xffffc27a),
    _muted = Color(0xff52675e),
    _line = Color(0xffdce5df),
    _mint = Color(0xffe6f3eb),
    _rust = Color(0xff983d17);
const _small = TextStyle(fontSize: 13, color: _muted, height: 1.45);
String _time(DateTime date) {
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${pad(date.day)}.${pad(date.month)}. · ${pad(date.hour)}:${pad(date.minute)}';
}

String _seen(MeshPeer p) {
  if (p.direct) return 'Direkt erreichbar';
  if (p.viaRelay) return 'Über andere erreichbar';
  if (p.lastSeen == null) return 'Noch kein Funkkontakt';
  final delta = DateTime.now().difference(p.lastSeen!);
  return 'Zuletzt gesehen ${delta.inMinutes < 1
      ? 'gerade eben'
      : delta.inMinutes < 60
      ? 'vor ${delta.inMinutes} Min.'
      : _time(p.lastSeen!)}';
}

void notice(BuildContext c, String text) {
  if (c.mounted) {
    ScaffoldMessenger.of(c)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}

Future<void> _protect(BuildContext c, Future<void> Function() work) async {
  try {
    await work();
  } catch (_) {
    if (c.mounted) {
      notice(
        c,
        'Nicht gespeichert. Prüfe Kontakte, Ablaufzeit und Gerätespeicher.',
      );
    }
  }
}

Widget _box(List<Widget> children, {Color color = Colors.white}) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: _line),
  ),
  child: Material(
    type: MaterialType.transparency,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);
Widget _title(String text) => Padding(
  padding: const EdgeInsets.only(top: 10, bottom: 12),
  child: Text(
    text,
    style: const TextStyle(
      fontWeight: FontWeight.w800,
      fontSize: 19,
      letterSpacing: -.35,
    ),
  ),
);
Widget _row(
  IconData icon,
  String title,
  String subtitle,
  VoidCallback action,
) => ListTile(
  contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
  leading: Icon(icon),
  title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
  subtitle: Text(subtitle, style: _small),
  trailing: const Icon(Icons.chevron_right),
  onTap: action,
);
void _push(BuildContext c, Widget page) =>
    Navigator.push(c, MaterialPageRoute<void>(builder: (_) => page));

class VillageSession {
  VillageSession({
    required this.profile,
    required this.mesh,
    required this.alias,
    required this.mail,
    required this.mode,
    required this.inventory,
    required this.showCatalog,
    required this.leave,
    required this.guest,
    this.inviteFriend,
  });
  final String profile;
  String alias;
  final MeshService mesh;
  final Mailbox? mail;
  final Mode mode;
  final List<String> Function() inventory;
  final VoidCallback showCatalog;
  final Future<void> Function() leave;
  final bool guest;
  final Future<void> Function(BuildContext)? inviteFriend;
  String radio = 'off';
  bool? safe;
  String get pref => 'r27.pref.$profile.';
  Future<void> restore() async {
    LocationSharing.bind(mesh, allowed: () => mode.village && !mode.paused);
    radio = await vault.read(key: '${pref}radio') ?? 'off';
  }

  Future<void> radioMode(String value) async {
    radio = value;
    await mesh.setNetwork(value != 'off');
    await vault.write(key: '${pref}radio', value: radio);
    if (value == 'off') {
      await mesh.stop();
    } else {
      await mesh.start(bluetooth: value == 'all');
    }
  }

  Future<void> resumeRadio() async {
    if (radio == 'off' || mesh.active) return;
    if ((mode.needsRadio && !mode.paused) || mesh.pendingPackets.isNotEmpty) {
      await mesh.start(bluetooth: radio == 'all');
    }
  }

  Future<void> end() async {
    await LocationSharing.stop(mesh);
    for (final e in mesh.events.where(
      (e) => e.author == mesh.id && e.kind == 'location' && !e.revoked,
    )) {
      await mesh.send(
        recipients: [e.recipient],
        kind: e.kind,
        data: {},
        id: e.id,
        version: e.version + 1,
        revoked: true,
      );
    }
    await mesh.purgeLocations();
    if (mail?.bridge.enabled == true) await mail!.bridge.enable(false);
    await mesh.configure(relay: false, boost: false);
    await mesh.stop();
    safe = null;
  }

  void desk(BuildContext c, VoidCallback tasks, {String tab = 'overview'}) {
    if (guest) return;
    showTeamDesk(
      c,
      TeamDesk(
        initialTab: tab,
        mesh: mesh,
        profile: profile,
        name: alias,
        gateway: mail?.gateway,
        openPlaces: () => map(c),
        openTasks: () {
          Navigator.of(c).popUntil((r) => r.isFirst);
          tasks();
        },
      ),
    );
  }

  void map(BuildContext c) =>
      _push(c, PlacesPage(mesh: mesh, profile: profile));
}

enum VillageShortcut {
  home,
  friends,
  reachable,
  messages,
  write,
  tasks,
  openTasks,
  urgentTasks,
  ownTasks,
  doneTasks,
  network,
  pairing,
  map,
  locations,
  meeting,
  helpPoint,
  guide,
  help,
  urgent,
  offer,
  safe,
  role,
  radio,
  fieldTest,
  testMessage,
  desk,
}

class Village extends StatefulWidget {
  const Village({super.key, required this.session});
  final VillageSession session;
  @override
  VillageState createState() => VillageState();
}

class VillageState extends State<Village> {
  final _scroll = ScrollController();
  int tab = 0;
  VillageSession get s => widget.session;
  MeshService get m => s.mesh;
  String jobFilter = 'Alle';
  String? conversation, focusedJob;
  bool reachableOnly = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Always opens a view or a draft. No recipient is selected, and opening
  /// a shortcut cannot start the radio, disclose a location or send anything.
  void openShortcut(VillageShortcut target) {
    if (!mounted || !s.mode.village) return;
    switch (target) {
      case VillageShortcut.home:
        jump(0);
      case VillageShortcut.friends || VillageShortcut.reachable:
        jump(1, reachable: target == VillageShortcut.reachable);
      case VillageShortcut.messages:
        jump(3);
      case VillageShortcut.tasks:
        jump(2);
      case VillageShortcut.openTasks:
        jump(2, status: 'Offen');
      case VillageShortcut.urgentTasks:
        jump(2, status: 'Dringend');
      case VillageShortcut.ownTasks:
        jump(2, status: 'Eigene');
      case VillageShortcut.doneTasks:
        jump(2, status: 'Erledigt');
      case VillageShortcut.network:
        return _push(context, _Settings(session: s, networkOnly: true));
      case VillageShortcut.pairing:
        return _pair(context, s);
      case VillageShortcut.map:
        return s.map(context);
      case VillageShortcut.locations ||
          VillageShortcut.meeting ||
          VillageShortcut.helpPoint:
        return _push(
          context,
          PlacesPage(
            mesh: m,
            profile: s.profile,
            initialView: switch (target) {
              VillageShortcut.locations => PlaceView.location,
              VillageShortcut.meeting => PlaceView.meeting,
              _ => PlaceView.helpPoint,
            },
          ),
        );
      case VillageShortcut.guide:
        return openGuide(context, s.profile);
      case VillageShortcut.fieldTest:
        return _push(context, _FieldTest(s));
      case VillageShortcut.desk:
        return s.desk(context, () => jump(2));
      case VillageShortcut.write:
        return _compose(context, s, 'message');
      case VillageShortcut.testMessage:
        return _compose(context, s, 'test');
      case VillageShortcut.help ||
          VillageShortcut.urgent ||
          VillageShortcut.offer ||
          VillageShortcut.safe ||
          VillageShortcut.role ||
          VillageShortcut.radio:
        return _compose(context, s, target.name);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void jump(
    int n, {
    String status = 'Alle',
    String? job,
    String? peer,
    bool reachable = false,
  }) {
    FocusScope.of(context).unfocus();
    setState(() {
      tab = n;
      jobFilter = status;
      focusedJob = job;
      conversation = peer;
      reachableOnly = reachable;
    });
  }

  void _back() {
    if (conversation != null) {
      jump(1);
    } else if (focusedJob != null) {
      jump(2, status: 'Offen');
    } else {
      jump(0);
    }
  }

  bool _match(Job job, String label) => switch (label) {
    'Offen' => !job.done,
    'Eigene' => job.mine && !job.done,
    'Dringend' => job.root.kind == 'urgent' && !job.done,
    'Erledigt' => job.done,
    _ => true,
  };

  void _friend(MeshPeer p) => contactActions(
    context,
    id: p.id,
    name: p.name,
    local: true,
    details: (sheet) => ListenableBuilder(
      listenable: m,
      builder: (_, _) {
        if (!m.peers.any((peer) => peer.id == p.id)) {
          return const Text('Der Kontakt ist nicht mehr bestätigt.');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(
              Icons.chat_bubble_outline,
              'Nachricht schreiben',
              'Empfänger vor dem Senden prüfen',
              () {
                Navigator.pop(sheet);
                _compose(context, s, 'message', target: p.id);
              },
            ),
            _row(
              Icons.forum_outlined,
              'Verlauf öffnen',
              'Private Nachrichten und Funkproben',
              () {
                Navigator.pop(sheet);
                jump(3, peer: p.id);
              },
            ),
            _row(
              Icons.volunteer_activism_outlined,
              'Um Hilfe bitten',
              'Bitte an diesen Kontakt vorbereiten',
              () {
                Navigator.pop(sheet);
                _compose(context, s, 'help', target: p.id);
              },
            ),
          ],
        );
      },
    ),
  );
  Future<void> startNetwork() async {
    bool carry = m.relay;
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, change) => AlertDialog(
          title: const Text('RESCUE27-Netz starten?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Erreichbare Handys können deine verschlüsselten Nachrichten weitertragen. Nur ausgewählte Empfänger können sie lesen. Die Funkwahl gilt auch beim nächsten Dorfstart.',
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: carry,
                  title: const Text('Auch anderen helfen'),
                  subtitle: const Text(
                    'Fremde, verschlossene Nachrichten bis zu 24 Stunden weitertragen.',
                  ),
                  onChanged: (v) => change(() => carry = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Abbrechen'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, 'wifi'),
              child: const Text('Nur WLAN'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, 'all'),
              child: const Text('WLAN + Bluetooth'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    await _protect(context, () async {
      await m.configure(relay: carry, boost: carry && m.boost);
      await s.radioMode(choice);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: m,
    builder: (c, _) {
      final board = Coordination(m);
      final reached = m.networkLinked ? 1 : 0;
      final short = m.networkLinked
          ? 'Netz verbunden'
          : m.atReserve
          ? 'Netz pausiert'
          : !m.active
          ? 'Netz ausgeschaltet'
          : s.mode.reachable == false
          ? 'Offline – suche Verbindung'
          : 'Netz wird gesucht';
      final caption = '${demo ? 'Demo · ' : ''}Stand ${_time(DateTime.now())}';
      final count = board.jobs.where((j) => !j.done).length;
      final header = ['Dorfmodus', 'Freunde', 'Aufgaben', 'Nachrichten'][tab];
      return PopScope(
        canPop: tab == 0,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && tab != 0) _back();
        },
        child: Scaffold(
          appBar: AppBar(
            leading: tab == 0 ? null : BackButton(onPressed: _back),
            backgroundColor: _forest,
            foregroundColor: Colors.white,
            systemOverlayStyle: SystemUiOverlayStyle.light,
            titleSpacing: tab == 0 ? 14 : 0,
            title: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                header,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  letterSpacing: -.5,
                ),
              ),
            ),
            actions: [
              const PhoneButton(),
              if (tab == 0)
                IconButton(
                  tooltip: 'Orientierung',
                  onPressed: () => openGuide(context, s.profile),
                  icon: const Icon(Icons.health_and_safety_outlined),
                ),
              IconButton(
                tooltip: 'Mein Dorf',
                onPressed: () => openSettings(context, s),
                icon: const Icon(Icons.tune_rounded),
              ),
              PopupMenuButton<String>(
                tooltip: 'Modus und Geräte',
                onSelected: (v) {
                  if (v == 'book') {
                    showHandbook(context, s.profile);
                  } else if (v == 'pantry') {
                    showPantry(context, s.profile);
                  } else if (v == 'desk') {
                    s.desk(context, () => jump(2));
                  } else if (v == 'catalog') {
                    s.showCatalog();
                  } else {
                    s.leave();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'book',
                    child: Text('Offline-Handbuch'),
                  ),
                  const PopupMenuItem(
                    value: 'pantry',
                    child: Text('Vorräte & Küche'),
                  ),
                  if (!s.guest)
                    const PopupMenuItem(
                      value: 'desk',
                      child: Text('Krisenstab · Anmeldung'),
                    ),
                  if (!s.guest)
                    const PopupMenuItem(
                      value: 'catalog',
                      child: Text('Geräte ansehen'),
                    ),
                  const PopupMenuItem(
                    value: 'exit',
                    child: Text('Dorfmodus beenden'),
                  ),
                ],
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                Material(
                  color: _forest,
                  child: InkWell(
                    onTap: () => openSettings(context, s),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(20, 1, 16, 16),
                      child: Row(
                        children: [
                          Icon(
                            reached > 0
                                ? Icons.hub_outlined
                                : Icons.sensors_off_rounded,
                            color: reached > 0
                                ? const Color(0xff92ebba)
                                : _gold,
                            size: 21,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  short,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  caption,
                                  style: const TextStyle(
                                    color: Color(0xffc0d8cc),
                                    fontSize: 12,
                                  ),
                                ),
                                if (s.mail?.warning != null)
                                  Text(
                                    s.mail!.warning!,
                                    style: const TextStyle(
                                      color: _gold,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (!m.active)
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: _gold,
                              ),
                              onPressed: startNetwork,
                              child: const Text('Starten'),
                            )
                          else if (m.battery >= 0)
                            Text(
                              '${m.battery} %',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          const Icon(
                            Icons.chevron_right,
                            color: Colors.white,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: ListView(
                        controller: _scroll,
                        key: PageStorageKey(
                          'village/$tab/$reachableOnly/$jobFilter/$focusedJob/$conversation',
                        ),
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
                        children: switch (tab) {
                          0 => overview(board),
                          1 => friends(),
                          2 => jobs(board),
                          _ => messages(),
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: NavigationBar(
            labelBehavior: MediaQuery.textScalerOf(context).scale(14) > 17
                ? NavigationDestinationLabelBehavior.onlyShowSelected
                : null,
            selectedIndex: tab,
            onDestinationSelected: jump,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.dashboard_outlined),
                selectedIcon: Icon(Icons.dashboard),
                label: 'Übersicht',
              ),
              const NavigationDestination(
                icon: Icon(Icons.people_outline),
                selectedIcon: Icon(Icons.people),
                label: 'Freunde',
              ),
              NavigationDestination(
                icon: Badge.count(
                  count: count,
                  isLabelVisible: count > 0,
                  child: const Icon(Icons.checklist_rounded),
                ),
                label: 'Aufgaben',
              ),
              const NavigationDestination(
                icon: Icon(Icons.forum_outlined),
                selectedIcon: Icon(Icons.forum),
                label: 'Nachrichten',
              ),
            ],
          ),
        ),
      );
    },
  );

  List<Widget> overview(Coordination board) {
    final next = board.suggested;
    final check = s.safe;
    return [
      if (check == null)
        _box([
          const Text(
            'ZUERST',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: _muted,
              fontSize: 11,
              letterSpacing: 1.8,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Bist du gerade in Sicherheit?',
            style: TextStyle(
              fontSize: 24,
              height: 1.18,
              fontWeight: FontWeight.w800,
              letterSpacing: -.5,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: () => setState(() => s.safe = true),
                  child: const Text('Ja'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() => s.safe = false),
                  child: const Text(
                    'Nein / unsicher',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ], color: _mint)
      else if (!check)
        _box([
          const Text(
            'Schütze dich zuerst.',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const Text(
            'Bei Brand oder medizinischem Notfall in Deutschland sofort 112 versuchen. Warte nicht auf eine Antwort im Dorf.',
          ),
          const SizedBox(height: 10),
          _emergency(context),
          TextButton(
            onPressed: () => setState(() => s.safe = null),
            child: const Text('Lage neu prüfen'),
          ),
        ], color: const Color(0xffffefdf))
      else if (board.needsHelp)
        _box([
          _title('Deine Bitte bleibt sichtbar.'),
          const Text('Prüfe, ob jemand ausdrücklich zugesagt hat.'),
          TextButton(
            onPressed: () => jump(2, status: 'Eigene'),
            child: const Text('Antworten prüfen'),
          ),
        ], color: _mint)
      else if (next != null)
        _box([
          _title('${nameFor(m, next.root.author)} bittet um Hilfe'),
          Text(content(next.root)),
          Text(board.suggestion(next, s.inventory())),
          TextButton(
            onPressed: () => jump(2, job: next.key),
            child: const Text('Aufgabe ansehen'),
          ),
        ], color: _mint)
      else if (m.peers.isEmpty)
        _box([
          _title('Verbinde einen Freund vor Ort'),
          const Text('Vergleicht eure Codes direkt auf beiden Handys.'),
          TextButton(
            onPressed: () => _pair(context, s),
            child: const Text('Handys verbinden'),
          ),
        ], color: _mint)
      else if (!m.active)
        _box([
          _title('Lokalen Funk vorbereiten'),
          const Text('Damit können sich bestätigte Handys direkt finden.'),
          TextButton(
            onPressed: () => openSettings(context, s),
            child: const Text('Funk auswählen'),
          ),
        ], color: _mint)
      else
        _box([
          _title('Informationen prüfen'),
          const Text(
            'Höre auf amtliche Durchsagen. Notiere Sender und Uhrzeit.',
          ),
          TextButton(
            onPressed: () => _compose(context, s, 'radio'),
            child: const Text('Durchsage weitergeben'),
          ),
        ], color: _mint),
      for (final entry in [
        ('help', Icons.front_hand_outlined),
        ('safe', Icons.check_circle_outline_rounded),
        ('offer', Icons.volunteer_activism_outlined),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: Material(
            color: entry.$1 == 'help' ? const Color(0xffffdfbc) : Colors.white,
            shape: RoundedRectangleBorder(
              side: BorderSide(
                color: entry.$1 == 'help' ? const Color(0xffedb27f) : _line,
              ),
              borderRadius: BorderRadius.circular(17),
            ),
            child: ListTile(
              minTileHeight: 62,
              leading: Icon(
                entry.$2,
                color: entry.$1 == 'help' ? _rust : _forest,
                size: 26,
              ),
              title: Text(
                kinds[entry.$1]!,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              subtitle: entry.$1 == 'help'
                  ? const Text('An Freunde · kein Notruf', style: _small)
                  : null,
              trailing: const Icon(Icons.arrow_forward_rounded, size: 20),
              onTap: () => _compose(context, s, entry.$1),
            ),
          ),
        ),
      const Text(
        'Nur an selbst gewählte Freunde. Kein Notruf. Eine Zustellung ist nicht garantiert.',
        style: _small,
      ),
      if (check != false)
        TextButton.icon(
          onPressed: () => setState(() => s.safe = false),
          icon: const Icon(Icons.phone_outlined),
          label: const Text('Akute Gefahr · Notruf 112'),
        ),
      const SizedBox(height: 4),
      PreparednessLinks(s.profile),
      const FamilyLink(),
      const SizedBox(height: 10),
      LocationSharingBanner(mesh: m),
      _title('Dorfkoordination'),
      _box([
        _row(
          Icons.people_alt_outlined,
          '${m.peers.where((p) => p.direct || p.viaRelay).length} von ${m.peers.length} lokal erreichbar',
          m.peers.isEmpty
              ? 'Kontakte vor Ort verbinden'
              : 'Erreichbare Kontakte öffnen',
          () => jump(1, reachable: m.peers.isNotEmpty),
        ),
        const Text(
          'Privater, möglicherweise unvollständiger Stand. Eine fehlende Antwort sagt nichts über die Sicherheit einer Person aus.',
          style: _small,
        ),
        _row(
          Icons.checklist,
          '${board.jobs.where((j) => !j.done).length} offene Aufgaben',
          'Hilfegesuche und Zusagen',
          () => jump(2, status: 'Offen'),
        ),
        _row(
          Icons.map_outlined,
          'Karte und Liste',
          'Geteilte Orte und Anlaufstellen',
          () => s.map(context),
        ),
        _row(
          Icons.forum_outlined,
          'Private Nachrichten',
          'Verlauf und Zustellstatus',
          () => jump(3),
        ),
        _row(
          Icons.sensors,
          m.active ? 'RESCUE27-Netz' : 'Netz aktivieren',
          'Verbindung und Akkureserve',
          () => openSettings(context, s),
        ),
      ]),
      if (!s.guest)
        _box([
          _row(
            Icons.admin_panel_settings_outlined,
            'Krisenstab',
            'Persönlicher Zugang zum Lagezentrum',
            () => s.desk(context, () => jump(2)),
          ),
        ]),
      if (board.status.isNotEmpty) _title('Geteilte Meldungen'),
      for (final e in board.status) _eventTile(context, s, e),
    ];
  }

  List<Widget> friends() => [
    if (m.peers.isNotEmpty || reachableOnly)
      Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: Text('Alle · ${m.peers.length}'),
            selected: !reachableOnly,
            onSelected: (_) => jump(1),
          ),
          ChoiceChip(
            label: Text(
              'Erreichbar · ${m.peers.where((p) => p.direct || p.viaRelay).length}',
            ),
            selected: reachableOnly,
            onSelected: (_) => jump(1, reachable: true),
          ),
        ],
      ),
    if (!reachableOnly) ...[
      _box([
        if (s.inviteFriend != null)
          _row(
            Icons.share_outlined,
            'Freund einladen',
            'E-Mail, WhatsApp oder Telegram · Internet erforderlich',
            () => s.inviteFriend!(context),
          ),
        _row(
          Icons.person_add_alt_1,
          'Vor Ort verbinden',
          'Persönlichen QR-Code abgleichen',
          () => _pair(context, s),
        ),
        _row(
          Icons.map_outlined,
          'Karte und Liste',
          'Entfernungen, Anlaufstelle und Ort teilen',
          () => s.map(context),
        ),
        _row(
          Icons.hub_outlined,
          'Mein Dorf',
          'Funk, Weiterleitung und Offline-Test',
          () => openSettings(context, s),
        ),
      ]),
      _box([
        _row(
          Icons.network_check,
          'Funkprobe',
          'Zustellquote und Zeit bis zur Bestätigung',
          () => _push(context, _FieldTest(s)),
        ),
      ]),
    ],
    _title(
      reachableOnly
          ? 'Erreichbare Kontakte'
          : 'Bestätigte Handys · ${m.peers.length}',
    ),
    if (reachableOnly && !m.peers.any((p) => p.direct || p.viaRelay))
      _box([
        const Text('Gerade ist kein Kontakt per Funk erreichbar.'),
        _row(
          Icons.hub_outlined,
          'Netz prüfen',
          'Funk und Akkureserve',
          () => openSettings(context, s),
        ),
        TextButton(
          onPressed: () => jump(1),
          child: const Text('Alle Kontakte zeigen'),
        ),
      ]),
    if (m.peers.isEmpty)
      const Text(
        'Noch keine Kontakte. Ein Geräteaufkleber gibt keinen Zugriff auf dein Dorf.',
        style: _small,
      ),
    for (final p in m.peers.where(
      (p) => !reachableOnly || p.direct || p.viaRelay,
    ))
      _box([
        _row(
          p.direct ? Icons.wifi_tethering : Icons.person_outline,
          p.name,
          '${_seen(p)} · Kontakt öffnen',
          () => _friend(p),
        ),
        Text('Prüfcode  ${p.fingerprint}', style: _small),
        Wrap(
          children: [
            TextButton.icon(
              onPressed: () => _compose(context, s, 'message', target: p.id),
              icon: const Icon(Icons.chat_bubble_outline, size: 18),
              label: const Text('Nachricht'),
            ),
            TextButton(
              onPressed: () => _compose(context, s, 'test', target: p.id),
              child: const Text('Offline testen'),
            ),
            TextButton(
              onPressed: () async {
                if (!await confirmAction(
                  context,
                  '${p.name} entfernen?',
                  'Lokale Nachrichten und wartende Sendungen für diesen Kontakt werden entfernt.',
                  'Entfernen',
                )) {
                  return;
                }
                final uid = s.mail?.owners[p.id];
                if (uid != null && !(await s.mail!.toggle(uid, false))) {
                  if (mounted) notice(context, 'Online-Abgleich erforderlich.');
                  return;
                }
                await m.forget(p.id);
              },
              child: const Text('Entfernen'),
            ),
          ],
        ),
      ]),
  ];
  List<Widget> jobs(Coordination board) => [
    const Text(
      'Dorfkoordination',
      style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
    ),
    const Text(
      'Nur freigegebene Aufgaben. Der Stand kann unvollständig sein. Prüfe ältere Zusagen vor Ort.',
      style: _small,
    ),
    const SizedBox(height: 12),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: () => _compose(context, s, 'help'),
          icon: const Icon(Icons.add),
          label: const Text('Bitte senden'),
        ),
        OutlinedButton(
          onPressed: () => _compose(context, s, 'role'),
          child: const Text('Rolle anbieten'),
        ),
      ],
    ),
    const SizedBox(height: 14),
    if (focusedJob != null)
      OutlinedButton.icon(
        onPressed: () => jump(2),
        icon: const Icon(Icons.list),
        label: const Text('Alle Aufgaben zeigen'),
      )
    else
      Wrap(
        spacing: 7,
        children: [
          for (final label in [
            'Alle',
            'Offen',
            'Dringend',
            'Eigene',
            'Erledigt',
          ])
            ChoiceChip(
              label: Text(
                '$label · ${board.jobs.where((j) => _match(j, label)).length}',
              ),
              selected: jobFilter == label,
              showCheckmark: false,
              onSelected: (_) => jump(2, status: label),
            ),
        ],
      ),
    const SizedBox(height: 10),
    if (board.jobs.isEmpty && focusedJob == null)
      _box([
        _title('Keine offenen Aufgaben'),
        const Text(
          'Eine Zusage ist freiwillig. Auch ohne verteilte Rollen können alle direkt helfen.',
        ),
      ])
    else if (!board.jobs.any(_jobVisible))
      _box([
        const Text('Keine aktuellen Aufgaben in dieser Auswahl.'),
        TextButton(
          onPressed: () => jump(2),
          child: const Text('Auswahl aufheben'),
        ),
      ]),
    for (final j in board.jobs.where(_jobVisible))
      _jobTile(context, s, board, j),
    if (focusedJob == null && jobFilter == 'Alle') ...[
      _title('Meldungen und Verlauf'),
      for (final e in m.events.reversed.where(
        (e) =>
            e.kind != 'message' &&
            e.kind != 'test' &&
            e.kind != 'location' &&
            (!tasks.contains(e.kind) || !current(e, board.now)),
      ))
        _eventTile(context, s, e),
    ],
  ];
  bool _jobVisible(Job j) =>
      focusedJob != null ? j.key == focusedJob : _match(j, jobFilter);
  List<Widget> messages() {
    final all =
        m.events
            .where(
              (e) =>
                  {'message', 'test', 'location'}.contains(e.kind) &&
                  (conversation == null ||
                      (e.author == m.id ? e.recipient : e.author) ==
                          conversation),
            )
            .toList()
          ..sort((a, b) => b.created.compareTo(a.created));
    return [
      if (conversation != null)
        InputChip(
          label: Text('Mit ${nameFor(m, conversation!)}'),
          deleteButtonTooltipMessage: 'Alle Nachrichten',
          onDeleted: () => jump(3),
        ),
      FilledButton.icon(
        onPressed:
            conversation != null && !m.peers.any((p) => p.id == conversation)
            ? null
            : () => _compose(context, s, 'message', target: conversation),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Nachricht schreiben'),
      ),
      const SizedBox(height: 14),
      if (all.isEmpty)
        _box([
          _title('Private Nachrichten'),
          const Text(
            'Wähle zuerst den Empfänger. Eine wartende Nachricht bleibt verschlüsselt auf dem Handy, auch nach einem Neustart.',
          ),
        ]),
      for (final e in all) _eventTile(context, s, e),
    ];
  }
}
