import 'dart:async';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../cloud.dart';
import '../mesh/mesh.dart';
import '../village/coordination.dart' show Coordination, nameFor;
import '../village/places.dart'
    show LocationSharing, PlaceFix, meetingPoint, teamOfflineMap;
import 'access.dart';
import 'repository.dart';

part 'sections.dart';
part 'places.dart';

const _forest = Color(0xff173f32),
    _mint = Color(0xffe6f3eb),
    _muted = Color(0xff536960),
    _line = Color(0xffdce6df),
    _rust = Color(0xff933d14),
    _apricot = Color(0xffffeadb);
const _small = TextStyle(color: _muted, fontSize: 13, height: 1.45);
const _strong = TextStyle(
  fontSize: 17,
  fontWeight: FontWeight.w700,
  color: _forest,
  height: 1.3,
  letterSpacing: -.3,
);
String _time(int stamp) {
  final t = DateTime.fromMillisecondsSinceEpoch(stamp);
  String p(int x) => x.toString().padLeft(2, '0');
  return '${p(t.day)}.${p(t.month)}.${t.year} · ${p(t.hour)}:${p(t.minute)}';
}

String _error(Object e) {
  if (e is DeskException) return e.message;
  if (e is FirebaseFunctionsException) {
    if (e.code == 'permission-denied' || e.code == 'unauthenticated') {
      return 'Zugang gesperrt. Bitte prüfe Anmeldung und Mitgliedschaft.';
    }
    if (e.message != null && e.message!.length < 200) return e.message!;
  }
  return 'Der Teamstand ist nicht verfügbar. Bitte prüfe Verbindung und Gerätespeicher.';
}

Widget _panel(List<Widget> children, {Color color = Colors.white}) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: color == Colors.white ? _line : color),
  ),
  child: Material(
    type: MaterialType.transparency,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);
Widget _heading(String label) => Padding(
  padding: const EdgeInsets.only(top: 10, bottom: 12),
  child: Text(label, style: _strong.copyWith(fontSize: 20)),
);
Widget _badge(String text, {bool attention = false}) => Align(
  alignment: Alignment.centerLeft,
  child: Container(
    decoration: BoxDecoration(
      color: attention ? _apricot : _mint,
      borderRadius: BorderRadius.circular(12),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    child: Text(
      text,
      style: TextStyle(
        color: attention ? _rust : _forest,
        fontWeight: FontWeight.bold,
        fontSize: 13,
      ),
    ),
  ),
);
Widget _hint(IconData icon, String message, {bool warn = false}) => _panel([
  Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 22, color: warn ? _rust : _forest),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          message,
          style: _small.copyWith(color: warn ? _rust : _forest),
        ),
      ),
    ],
  ),
], color: warn ? _apricot : _mint);

int _deskIndex(String tab) => switch (tab) {
  'tasks' || 'mine' || 'late' => 1,
  'map' => 2,
  'journal' => 3,
  'members' => 4,
  _ => 0,
};

String? _deskFilter(String tab) => switch (tab) {
  'mine' => 'Meine',
  'late' => 'Überfällig',
  _ => null,
};

// Keep the route, not a second repository or an independent unlock flag.
// Register synchronously so even a second tap before the first frame reuses it.
final _desks = Expando<_DeskRoute>();

class _DeskRoute extends MaterialPageRoute<void> {
  _DeskRoute(this.desk) : target = desk.initialTab, super(builder: (_) => desk);

  final TeamDesk desk;
  String target;
  _TeamDeskState? page;
}

Future<void> showTeamDesk(BuildContext context, TeamDesk desk) async {
  if (!context.mounted) return;
  final navigator = Navigator.of(context);
  final current = _desks[navigator];
  if (current != null && current.isActive) {
    // Never switch an existing route between accounts or exercise/live modes.
    if (current.desk.profile != desk.profile ||
        !identical(current.desk.mesh, desk.mesh) ||
        current.desk.gateway != desk.gateway) {
      return;
    }
    if (!current.isCurrent) {
      navigator.popUntil((r) => identical(r, current) || r.isFirst);
    }
    if (!current.isCurrent) return;
    current.target = desk.initialTab;
    current.page?._requestTab(current.target);
    return;
  }
  final route = _DeskRoute(desk);
  _desks[navigator] = route;
  try {
    await navigator.push<void>(route);
  } finally {
    if (identical(_desks[navigator], route)) _desks[navigator] = null;
  }
}

class TeamDesk extends StatefulWidget {
  const TeamDesk({
    super.key,
    required this.mesh,
    required this.profile,
    required this.name,
    required this.gateway,
    required this.openPlaces,
    required this.openTasks,
    this.initialTab = 'overview',
  });
  final MeshService mesh;
  final String profile, name;
  final Gateway? gateway;
  final VoidCallback openPlaces, openTasks;
  final String initialTab;
  static Future<void> erase(String profile) => DeskAccess(profile).erase();

  @override
  State<TeamDesk> createState() => _TeamDeskState();
}

class _TeamDeskState extends State<TeamDesk> with WidgetsBindingObserver {
  late final repo = DeskRepository(widget.profile, widget.name, widget.gateway);
  final pin = TextEditingController(), repeat = TextEditingController();
  final scroll = ScrollController();
  final mapKey = GlobalKey();
  int tab = 0, generation = 0;
  late String _pendingTab = widget.initialTab;
  _DeskRoute? _route;
  bool busy = false, loading = true, unlocked = false, setup = false;
  String? issue, filter, assignee;
  Offset center = const Offset(10.3, 51.25);
  double zoom = 1;
  Timer? idle, poll, deadline, positions;
  final _visiblePins = <String>{};
  MeshService get mesh => widget.mesh;
  bool get allowed => unlocked && repo.canRead;
  static const labels = ['Lage', 'Aufgaben', 'Orte', 'Übergabe', 'Team'];
  static const icons = [
    Icons.dashboard_outlined,
    Icons.checklist_rounded,
    Icons.map_outlined,
    Icons.menu_book_outlined,
    Icons.groups_outlined,
  ];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    mesh.addListener(_eventsChanged);
    unawaited(_load());
    poll = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted || !allowed || busy) return;
      if (repo.exercise) {
        setState(() {});
      } else {
        unawaited(_load());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is _DeskRoute && _route == null) {
      _route = route;
      route.page = this;
      _pendingTab = route.target;
    }
  }

  void _requestTab(String target) {
    if (!mounted) return;
    if (!allowed) {
      _pendingTab = target;
      return;
    }
    go(_deskIndex(target), status: _deskFilter(target));
    _activity();
  }

  void _eventsChanged() {
    if (mounted && allowed) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _lock();
    } else if (state == AppLifecycleState.resumed && !repo.exercise && !busy) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _route?.page = null;
    generation++;
    idle?.cancel();
    poll?.cancel();
    deadline?.cancel();
    positions?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    mesh.removeListener(_eventsChanged);
    pin.dispose();
    repeat.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _clearCodes() {
    pin.clear();
    repeat.clear();
  }

  void _activity() {
    idle?.cancel();
    if (allowed) idle = Timer(DeskAccess.inactivity, _lock);
  }

  void _lock() {
    if (!mounted) return;
    generation++;
    idle?.cancel();
    positions?.cancel();
    // In particular close a task editor if the account loses membership.
    final route = ModalRoute.of(context);
    if (route?.isActive == true && !route!.isCurrent) {
      Navigator.of(context).popUntil((r) => r == route || r is! PopupRoute);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _clearCodes();
    _visiblePins.clear();
    setState(() {
      unlocked = false;
      tab = 0;
      filter = null;
      assignee = null;
      issue = null;
      center = const Offset(10.3, 51.25);
      zoom = 1;
    });
  }

  void _deadline() {
    deadline?.cancel();
    if (repo.exercise || repo.team == null) return;
    final end = repo.confirmedAt + DeskAccess.lifetime.inMilliseconds;
    deadline = Timer(
      Duration(milliseconds: (end - repo.access.now).clamp(0, 86400000)),
      () {
        _lock();
        if (!busy) unawaited(_load());
      },
    );
  }

  Future<void> _load({String? seat}) async {
    if (busy) return;
    final before = repo.subject;
    if (seat != null) {
      _lock();
      repo.seat = seat;
    }
    setState(() {
      busy = true;
      issue = null;
      if (!unlocked) loading = true;
    });
    try {
      await repo.refresh();
      if (!mounted) return;
      if (repo.subject != before && unlocked) _lock();
      setup = repo.team != null && !await repo.access.hasCode(repo.codeSeat);
      if (!mounted) return;
      _deadline();
    } catch (e) {
      if (!mounted) return;
      _lock();
      issue = _error(e);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          loading = false;
        });
      }
    }
  }

  Future<void> _enter() async {
    if (busy) return;
    final code = pin.text, epoch = generation;
    if (setup && code != repeat.text) {
      setState(() => issue = 'Die beiden Codes stimmen nicht überein.');
      return;
    }
    if (code.length < 8) {
      setState(
        () => issue = 'Dein Zugangscode braucht mindestens acht Ziffern.',
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      busy = true;
      issue = null;
    });
    _clearCodes();
    try {
      final before = repo.subject;
      if (!repo.exercise) await repo.refresh();
      if (!mounted || epoch != generation) return;
      if (repo.subject != before || !repo.canRead || (repo.offline && setup)) {
        throw const DeskException(
          'Der Zugang hat sich geändert. Bitte aktualisieren.',
        );
      }
      await repo.access.unlock(repo.codeSeat, code, create: setup);
      if (!mounted) return;
      setup = false;
      if (epoch != generation || !repo.canRead) return;
      unlocked = true;
      // Only a successful PIN and the existing membership checks can consume
      // a launcher request. An ordinary re-lock still resets to the overview.
      tab = _deskIndex(_pendingTab);
      filter = _deskFilter(_pendingTab);
      _pendingTab = 'overview';
      if (scroll.hasClients) scroll.jumpTo(0);
      _deadline();
      _activity();
    } catch (e) {
      if (mounted && epoch == generation) issue = _error(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> change(String action, JsonMap input) async {
    if (!mounted || busy || (repo.team != null && !allowed)) return;
    final before = repo.subject;
    setState(() {
      busy = true;
      issue = null;
    });
    try {
      await repo.change(action, input);
      if (!mounted) return;
      if (repo.subject != before) {
        _lock();
        setup = repo.team != null && !await repo.access.hasCode(repo.codeSeat);
      }
      _deadline();
    } catch (e) {
      if (!mounted) return;
      if (!repo.canRead && unlocked) _lock();
      toast(_error(e));
      if (repo.team == null) issue = _error(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _move(Offset point, double scale) {
    if (mounted && allowed) {
      setState(() {
        center = point;
        zoom = scale;
      });
    }
  }

  void _setFilter(String? value) => setState(() => filter = value);
  void go(int index, {String? status, String? member}) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      tab = index;
      filter = status;
      assignee = member;
    });
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final show = allowed;
    return PopScope(
      canPop: !show || tab == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && show && tab != 0) go(assignee != null ? 4 : 0);
      },
      child: Listener(
        onPointerDown: (_) => _activity(),
        onPointerMove: (_) => _activity(),
        child: Scaffold(
          backgroundColor: const Color(0xfff7f8f3),
          appBar: AppBar(
            leading: show && tab != 0
                ? BackButton(onPressed: () => go(assignee != null ? 4 : 0))
                : null,
            title: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Lagezentrum'),
            ),
            actions: [
              if (!repo.exercise)
                IconButton(
                  tooltip: 'Teamstand aktualisieren',
                  onPressed: busy ? null : () => _load(),
                  icon: const Icon(Icons.sync),
                ),
              if (show)
                IconButton(
                  tooltip: 'Jetzt sperren',
                  onPressed: _lock,
                  icon: const Icon(Icons.lock_outline),
                ),
            ],
            bottom: busy
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(3),
                    child: LinearProgressIndicator(minHeight: 3),
                  )
                : null,
          ),
          body: SafeArea(
            child: Row(
              children: [
                if (wide && show)
                  NavigationRail(
                    scrollable: true,
                    selectedIndex: tab,
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      for (final (i, label) in labels.indexed)
                        NavigationRailDestination(
                          icon: Icon(icons[i]),
                          label: Text(label),
                        ),
                    ],
                    onDestinationSelected: go,
                  ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: show ? 940 : 550),
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : ListView(
                              controller: scroll,
                              padding: EdgeInsets.fromLTRB(
                                wide ? 28 : 16,
                                12,
                                wide ? 28 : 16,
                                38,
                              ),
                              children: show ? _content() : _locked(),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: !show || wide
              ? null
              : NavigationBar(
                  selectedIndex: tab,
                  onDestinationSelected: go,
                  labelBehavior:
                      MediaQuery.sizeOf(context).width < 380 ||
                          MediaQuery.textScalerOf(context).scale(14) > 17
                      ? NavigationDestinationLabelBehavior.onlyShowSelected
                      : null,
                  destinations: [
                    for (final (i, label) in labels.indexed)
                      NavigationDestination(icon: Icon(icons[i]), label: label),
                  ],
                ),
        ),
      ),
    );
  }

  List<Widget> _locked() {
    if (repo.team == null) {
      if (issue != null) {
        return [
          _hint(Icons.lock_outline, issue!, warn: true),
          FilledButton.icon(
            onPressed: busy ? null : () => _load(),
            icon: const Icon(Icons.refresh),
            label: const Text('Erneut prüfen'),
          ),
        ];
      }
      return _onboarding();
    }
    Widget input(
      String label,
      TextEditingController control, {
      bool done = false,
    }) => TextField(
      key: ValueKey(label),
      controller: control,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      enableIMEPersonalizedLearning: false,
      enabled: !busy,
      keyboardType: TextInputType.number,
      textInputAction: done ? TextInputAction.done : TextInputAction.next,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(16),
      ],
      onSubmitted: done ? (_) => _enter() : null,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(Icons.password),
        border: const OutlineInputBorder(),
      ),
    );
    return [
      if (repo.exercise) ...[
        _hint(
          Icons.school_outlined,
          'Lokale Rollenübung · Nur auf diesem Gerät. Jede Übungsrolle hat ihren eigenen Code.',
        ),
        DropdownButtonFormField<String>(
          key: ValueKey(repo.seat),
          initialValue: repo.seat,
          decoration: const InputDecoration(
            labelText: 'Übungsrolle',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final r in teamRoles)
              DropdownMenuItem(value: r, child: Text(r)),
          ],
          onChanged: busy
              ? null
              : (s) {
                  if (s != null) _load(seat: s);
                },
        ),
        const SizedBox(height: 16),
      ],
      _panel([
        const Align(
          alignment: Alignment.centerLeft,
          child: CircleAvatar(
            radius: 25,
            backgroundColor: _mint,
            child: Icon(Icons.lock_person_outlined, color: _forest),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          setup ? 'Zugang einrichten' : 'Persönlicher Zugang',
          style: _strong.copyWith(fontSize: 24),
        ),
        const SizedBox(height: 6),
        Text(
          setup
              ? 'Lege 8 bis 16 Ziffern fest. Der persönliche Code gilt auf diesem Gerät. Behalte ihn für dich.'
              : 'Gib deinen persönlichen Code für dieses Gerät ein.',
          style: _small,
        ),
        if (repo.offline)
          Text(
            'Nur lokaler Stand · Zuletzt bestätigt am ${_time(repo.confirmedAt)}',
            style: _small,
          ),
        const SizedBox(height: 18),
        input('Zugangscode', pin, done: !setup),
        if (setup) ...[
          const SizedBox(height: 12),
          input('Code wiederholen', repeat, done: true),
        ],
        if (issue != null) ...[
          const SizedBox(height: 8),
          Text(issue!, style: const TextStyle(color: _rust)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: busy ? null : _enter,
          icon: const Icon(Icons.lock_open_outlined),
          label: Text(
            busy
                ? 'Wird geprüft …'
                : setup
                ? 'Code festlegen'
                : 'Entsperren',
          ),
        ),
      ]),
      const Text(
        'Eine Einladung regelt den Beitritt. Der Code schützt deinen persönlichen Zugang. Nach fünf Minuten ohne Eingabe und beim Wechsel in den Hintergrund sperrt sich die Ansicht.',
        style: _small,
      ),
    ];
  }

  List<Widget> _content() {
    positions?.cancel();
    final now = DateTime.now();
    DateTime? next;
    final visible = currentDeskPlaces(mesh, now);
    final currentPins = {
      for (final item in visible)
        if (!item.mine && item.point != null)
          '${item.event.author}/${item.event.id}/${item.event.version}',
    };
    // A withdrawn pin must also disappear from the map's centre readout.
    if (_visiblePins.difference(currentPins).isNotEmpty) {
      center = const Offset(10.3, 51.25);
      zoom = 1;
    }
    _visiblePins
      ..clear()
      ..addAll(currentPins);
    for (final item in visible) {
      for (final at in [
        item.event.expires,
        item.fix?.measured.add(const Duration(minutes: 10)),
      ]) {
        if (at != null &&
            at.isAfter(now) &&
            (next == null || at.isBefore(next))) {
          next = at;
        }
      }
    }
    if (next != null) positions = Timer(next.difference(now), _eventsChanged);
    final team = repo.team!;
    return [
      if (repo.offline)
        _hint(
          Icons.cloud_off_outlined,
          'Nur lokaler Stand · Zuletzt bestätigt am ${_time(repo.confirmedAt)}. Lesezugriff bis ${_time(repo.confirmedAt + 86400000)}. Über den Dorffunk kannst du weiter koordinieren.',
          warn: true,
        ),
      if (repo.exercise)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Lokale Rollenübung · ${repo.role}',
                style: _small.copyWith(
                  color: _rust,
                  fontWeight: FontWeight.bold,
                ),
              ),
              TextButton(onPressed: _lock, child: const Text('Rolle wechseln')),
            ],
          ),
        ),
      if (!repo.exercise || tab != 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text('${team['name']}  ·  ${repo.role}', style: _small),
        ),
      ...switch (tab) {
        0 => _overview(),
        1 => _board(),
        2 => _locations(),
        3 => _journal(),
        _ => _members(),
      },
    ];
  }
}
