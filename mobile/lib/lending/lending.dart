import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as im;
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'core.dart';
import 'contact.dart';
import 'controller.dart';
import 'labels.dart';
import '../preparedness/handbook.dart';
import '../calls/view.dart';
import '../family/access.dart';

export 'controller.dart' show LendingController;
part 'visuals.dart';
part 'details.dart';
part 'media.dart';
part 'friends.dart';

final pendingInvitation = ValueNotifier<String?>(null);

enum LendingShortcut {
  home,
  search,
  mine,
  addDevice,
  labels,
  loans,
  requests,
  borrowed,
  lent,
  friends,
  invite,
  enterCode,
  scan,
  profile,
}

class LendingHome extends StatefulWidget {
  const LendingHome({
    super.key,
    required this.userId,
    required this.name,
    required this.demo,
    this.active = true,
    required this.openVillage,
    required this.openProfile,
    required this.callBackend,
    required this.onInventory,
    this.onDemoName,
    this.controller,
  });
  final String userId, name;
  final bool demo, active;
  final VoidCallback openVillage, openProfile;
  final LoanGateway callBackend;
  final ValueChanged<List<String>> onInventory;
  final ValueChanged<String>? onDemoName;
  @visibleForTesting
  final LendingController? controller;
  @override
  LendingHomeState createState() => LendingHomeState();
}

class LendingHomeState extends State<LendingHome> with WidgetsBindingObserver {
  late final c =
      widget.controller ??
      LendingController(
        userId: widget.userId,
        name: widget.name,
        gateway: widget.callBackend,
        demo: const bool.fromEnvironment('DEMO') && widget.demo,
      );
  final _text = TextEditingController();
  final _scroll = ScrollController();
  bool _searchOnly = false;
  Timer? _timer, _typing;
  int tab = 0;
  String loanFilter = 'Alle';
  void _select(int selected, [String label = 'Alle', bool searchOnly = false]) {
    FocusScope.of(context).unfocus();
    setState(() {
      tab = selected;
      loanFilter = label;
      _searchOnly = searchOnly;
    });
    if (selected != 0 && !c.demo) unawaited(c.refresh());
  }

  void _home() {
    _typing?.cancel();
    _text.clear();
    _select(0);
    if (c.query.isNotEmpty) unawaited(c.refresh(search: ''));
  }

  /// Reuse the active controller, including its offline cache and access checks.
  void openShortcut(LendingShortcut target) {
    if (!mounted || !widget.active) return;
    switch (target) {
      case LendingShortcut.home:
        _home();
      case LendingShortcut.search:
        _select(0, 'Alle', true);
      case LendingShortcut.mine ||
          LendingShortcut.addDevice ||
          LendingShortcut.labels:
        _select(2);
        if (target == LendingShortcut.addDevice && c.ready) {
          _edit(context, c);
        } else if (target == LendingShortcut.labels) {
          _labels();
        }
      case LendingShortcut.loans:
        _select(1);
      case LendingShortcut.requests:
        _select(1, 'Anfragen');
      case LendingShortcut.borrowed:
        _select(1, 'Geliehen');
      case LendingShortcut.lent:
        _select(1, 'Verliehen');
      case LendingShortcut.friends ||
          LendingShortcut.invite ||
          LendingShortcut.enterCode:
        _select(3);
        if (target == LendingShortcut.invite) _codeOptions(invite: true);
        if (target == LendingShortcut.enterCode) _enterCode(context, c);
      case LendingShortcut.scan:
        _select(0, 'Alle', true);
        _codeOptions(invite: false);
      case LendingShortcut.profile:
        widget.openProfile();
        return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void _labels() => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => _BatchLabels(c)),
  );

  // Both entry points need a second, explicit choice before creating a code
  // or asking Android for camera access.
  Future<void> _codeOptions({required bool invite}) async {
    final chosen = await showModalBottomSheet<LendingShortcut>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          padding: _inset,
          shrinkWrap: true,
          children: [
            Text(invite ? 'Freund einladen' : 'Code scannen', style: _large),
            _gap,
            Text(
              invite
                  ? 'Erstelle einen persönlichen Code oder nutze eine Einladung, die du erhalten hast.'
                  : 'Scanne ein Geräteetikett oder eine Einladung. Du kannst die Nummer auch selbst eingeben.',
              style: _body,
            ),
            _largeGap,
            if (invite)
              ListenableBuilder(
                listenable: c,
                builder: (_, _) => FilledButton.icon(
                  onPressed: !c.ready || c.busy
                      ? null
                      : () => Navigator.pop(sheet, LendingShortcut.invite),
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  label: const Text('Einladungscode erstellen'),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('Kamera öffnen'),
              onTap: () => Navigator.pop(sheet, LendingShortcut.scan),
            ),
            ListTile(
              leading: const Icon(Icons.keyboard_alt_outlined),
              title: const Text('Freundescode eingeben'),
              onTap: () => Navigator.pop(sheet, LendingShortcut.enterCode),
            ),
            if (!invite)
              ListTile(
                leading: const Icon(Icons.search),
                title: const Text('Gerätenummer suchen'),
                onTap: () => Navigator.pop(sheet, LendingShortcut.search),
              ),
            TextButton(
              onPressed: () => Navigator.pop(sheet),
              child: const Text('Abbrechen'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || !widget.active || chosen == null) return;
    if (chosen == LendingShortcut.scan) {
      await _scan();
    } else if (chosen == LendingShortcut.invite) {
      await _invite(context, c);
    } else {
      openShortcut(chosen);
    }
  }

  bool foreground = true;
  String? _lastDemo;
  List<String>? _lastItems;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    pendingInvitation.addListener(_incoming);
    c.addListener(_changed);
    if (c.ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _changed();
      });
    } else {
      unawaited(c.start());
    }
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted || !foreground || c.busy) return;
      if (c.demo) return;
      unawaited(c.refresh());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground && c.ready) unawaited(c.refresh());
  }

  void _incoming() {
    if (!mounted ||
        !c.ready ||
        c.busy ||
        pendingInvitation.value == null ||
        c.demo) {
      return;
    }
    final value = pendingInvitation.value!;
    pendingInvitation.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _accept(context, c, value);
    });
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (!c.ready || c.busy) return;
    if (c.demo && c.displayName != _lastDemo) {
      _lastDemo = c.displayName;
      widget.onDemoName?.call(c.displayName);
    }
    final items = [
      for (final item in c.own)
        if (item['loaned'] != true) item['name'] as String,
    ];
    if (!listEquals(_lastItems, items)) {
      _lastItems = items;
      widget.onInventory(items);
    }
    _incoming();
    if (_text.text.trim() != c.query &&
        tab == 0 &&
        !(_typing?.isActive ?? false)) {
      _search(_text.text);
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    _timer?.cancel();
    pendingInvitation.removeListener(_incoming);
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_changed);
    if (widget.controller == null) c.dispose();
    _scroll.dispose();
    _text.dispose();
    super.dispose();
  }

  void _search(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 330), () {
      if (mounted && c.query != text.trim()) c.refresh(search: text.trim());
    });
  }

  Future<void> _scan() async {
    final raw = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const _ScanPage()),
    );
    if (!mounted || raw == null) return;
    if (parseInvite(raw) != null) {
      await _accept(context, c, raw);
      return;
    }
    final id = await _protect(context, () => c.scan(raw));
    if (id != null && mounted) _open(id);
  }

  void _open(String id) => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => _Detail(c, id)),
  );
  Future<void> _switch() async {
    final network = c.practice;
    if (network == null || c.busy) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: _inset,
        children: [
          const Text('Lokale Demo', style: _large),
          _gap,
          const Text(
            'Alle Personen sind erfunden. Frage als Alex nach der Flex, wechsle zu Ben und antworte unter „Ausleihen“.',
            style: _body,
          ),
          _gap,
          for (final id in network.people.keys)
            ListTile(
              leading: CircleAvatar(
                backgroundColor: id == c.uid ? _forest : _mist,
                foregroundColor: id == c.uid ? Colors.white : _forest,
                child: Text(id),
              ),
              title: Text(network.contact(id)['name'], style: _strong),
              trailing: id == c.uid
                  ? const Icon(Icons.check_circle, color: _forest)
                  : null,
              onTap: () => Navigator.pop(ctx, id),
            ),
        ],
      ),
    );
    if (selected != null && selected != c.uid && mounted) {
      _typing?.cancel();
      _text.clear();
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      await _protect(context, () => c.changePerson(selected));
      if (mounted) {
        loanFilter = 'Alle';
        setState(
          () => tab = c.requests.any((v) => v['ownerId'] == c.uid) ? 1 : 0,
        );
      }
    }
  }

  Widget _header() {
    final largeText =
        MediaQuery.textScalerOf(context).scale(14) > 17 ||
        MediaQuery.sizeOf(context).width <
            (CallAccess.of(context) == null ? 340 : 383);
    final profile = IconButton(
      tooltip: 'Profil öffnen',
      onPressed: widget.openProfile,
      icon: const Icon(Icons.account_circle_outlined, color: _forest, size: 28),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(19, 12, 10, 8),
      child: Row(
        children: [
          if (tab == 0 && !_searchOnly)
            const CustomPaint(size: Size.square(37), painter: _Mark())
          else
            IconButton(
              tooltip: 'Zur Startseite',
              icon: const Icon(Icons.arrow_back),
              onPressed: _home,
            ),
          const SizedBox(width: 9),
          if (!largeText)
            const Text(
              'RESCUE27',
              style: TextStyle(
                fontSize: 16,
                letterSpacing: .45,
                fontWeight: FontWeight.w900,
                color: _forest,
              ),
            ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: _mist,
                  foregroundColor: _forest,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 42),
                ),
                onPressed: widget.openVillage,
                icon: const Icon(Icons.holiday_village_outlined, size: 19),
                label: const Text(
                  'Dorfmodus',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          const PhoneButton(),
          profile,
        ],
      ),
    );
  }

  Widget _searchPage() {
    final list = c.results;
    final search = TextField(
      controller: _text,
      onChanged: (value) {
        setState(() {});
        _search(value);
      },
      maxLength: 120,
      onSubmitted: (value) {
        _typing?.cancel();
        c.refresh(search: value.trim());
      },
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        counterText: '',
        hintText: 'Gerät oder Nummer',
        hintStyle: _body,
        prefixIcon: const Icon(Icons.search_rounded, color: _forest),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          vertical: 17,
          horizontal: 14,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(17),
          borderSide: const BorderSide(color: _line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(17),
          borderSide: const BorderSide(color: _forest, width: 1.75),
        ),
        suffixIcon: _text.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Suche löschen',
                icon: const Icon(Icons.close),
                onPressed: () {
                  _text.clear();
                  _typing?.cancel();
                  setState(() {});
                  c.refresh(search: '');
                },
              ),
      ),
    );
    final scanner = FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: _forest,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
      ),
      onPressed: _scan,
      icon: const Icon(Icons.qr_code_scanner_rounded, size: 21),
      label: const Text('Scannen'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Was brauchst du?', style: _large),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (_, box) =>
              box.maxWidth < 328 ||
                  MediaQuery.textScalerOf(context).scale(14) > 16
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [search, _gap, scanner],
                )
              : Row(
                  children: [
                    Expanded(child: search),
                    const SizedBox(width: 9),
                    scanner,
                  ],
                ),
        ),
        _gap,
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (int i = 1; i <= 4; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: ChoiceChip(
                    label: Text(_reach(i)),
                    selected: c.depth == i,
                    showCheckmark: false,
                    selectedColor: _mist,
                    backgroundColor: Colors.white,
                    side: BorderSide(color: i == c.depth ? _forest : _line),
                    shape: const StadiumBorder(),
                    labelStyle: _small.copyWith(
                      fontWeight: FontWeight.w700,
                      color: c.depth == i ? _forest : _muted,
                    ),
                    onSelected: (_) {
                      if (!c.busy && c.depth != i) {
                        _protect(
                          context,
                          () => c.online({'action': 'profile', 'depth': i}),
                        );
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            Expanded(
              child: _section(
                c.query.isEmpty ? 'Geräte im Kreis' : 'Suchergebnisse',
              ),
            ),
            IconButton(
              onPressed: c.busy ? null : () => c.refresh(),
              icon: const Icon(Icons.refresh_rounded, size: 21, color: _muted),
              tooltip: 'Aktualisieren',
            ),
          ],
        ),
        if (c.partial)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              c.offline
                  ? 'Offline · Nur zuletzt geprüfte Geräte'
                  : 'Die Suche ist unvollständig.',
              style: _small,
            ),
          ),
        if (list.isEmpty && !c.busy)
          _empty(
            Icons.search_rounded,
            c.query.isEmpty ? 'Der Anfang ist leicht' : 'Kein passendes Gerät',
            c.query.isEmpty
                ? 'Lade einen Freund ein oder trage ein eigenes Gerät ein.'
                : 'Probiere einen anderen Namen oder erweitere den Freundeskreis.',
            buttons: [
              FilledButton.icon(
                onPressed: () => _invite(context, c),
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: const Text('Freund einladen'),
              ),
              _gap,
              OutlinedButton.icon(
                onPressed: () => _edit(context, c),
                icon: const Icon(Icons.add),
                label: const Text('Gerät eintragen'),
              ),
            ],
          ),
        for (final item in list) _DeviceRow(item, c, () => _open(item['id'])),
        if (c.next != null && !c.offline)
          OutlinedButton(
            onPressed: c.busy ? null : () => c.refresh(append: true),
            child: const Text('Mehr laden'),
          ),
      ],
    );
  }

  Map<String, int> get _loanCounts => {
    'Anfragen': c.requests.length,
    'Geliehen': c.loans.where((d) => d['ownerId'] != c.uid).length,
    'Verliehen': c.loans.where((d) => d['ownerId'] == c.uid).length,
  };

  Widget _shortcuts() => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Material(
      color: _forest,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(17),
      child: LayoutBuilder(
        builder: (_, b) {
          final stacked =
              MediaQuery.textScalerOf(context).scale(13) > b.maxWidth / 19;
          final links = [
            for (final entry in _loanCounts.entries)
              InkWell(
                onTap: () => _select(1, entry.key),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  child: Flex(
                    direction: stacked ? Axis.horizontal : Axis.vertical,
                    crossAxisAlignment: stacked
                        ? CrossAxisAlignment.center
                        : CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${entry.value}',
                            style: const TextStyle(
                              fontSize: 20,
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.chevron_right,
                            color: Color(0xffabd5be),
                            size: 17,
                          ),
                        ],
                      ),
                      if (stacked) const SizedBox(width: 8),
                      Text(
                        entry.key,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ];
          return stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: links,
                )
              : Row(
                  children: [for (final link in links) Expanded(child: link)],
                );
        },
      ),
    ),
  );

  Widget _loansPage() {
    final borrowed = c.loans.where((d) => d['ownerId'] != c.uid);
    final lent = c.loans.where((d) => d['ownerId'] == c.uid);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Ausleihen', style: _large),
        _gap,
        Wrap(
          spacing: 7,
          children: [
            for (final label in ['Alle', ..._loanCounts.keys])
              ChoiceChip(
                label: Text(
                  label == 'Alle' ? label : '$label · ${_loanCounts[label]}',
                ),
                selected: loanFilter == label,
                onSelected: (_) => setState(() => loanFilter = label),
              ),
          ],
        ),
        if (loanFilter != 'Alle' && _loanCounts[loanFilter] == 0)
          _empty(
            Icons.task_alt,
            'Hier ist gerade nichts offen',
            'Wähle einen anderen Bereich oder zeige alle Ausleihen.',
            buttons: [
              TextButton(
                onPressed: () => setState(() => loanFilter = 'Alle'),
                child: const Text('Alle Ausleihen'),
              ),
            ],
          )
        else if (c.requests.isEmpty && c.loans.isEmpty && c.waiting == 0) ...[
          _gap,
          _empty(
            Icons.swap_horiz_rounded,
            'Alles zurück',
            'Hier siehst du offene Anfragen und wer gerade welches Gerät hat.',
            buttons: [
              FilledButton(
                onPressed: () => setState(() => tab = 0),
                child: const Text('Gerät finden'),
              ),
            ],
          ),
        ] else ...[
          if (loanFilter == 'Alle' || loanFilter == 'Anfragen') ...[
            _section('Offene Anfragen · ${c.requests.length}'),
            for (final r in c.requests)
              _RequestCard(r, c, open: () => _open(r['deviceId'])),
          ],
          if (loanFilter == 'Alle' || loanFilter == 'Geliehen') ...[
            _section('Geliehen · ${borrowed.length}'),
            for (final d in borrowed) _DeviceRow(d, c, () => _open(d['id'])),
          ],
          if (loanFilter == 'Alle' || loanFilter == 'Verliehen') ...[
            _section('Verliehen · ${lent.length}'),
            for (final d in lent)
              _DeviceRow(
                d,
                c,
                () => _open(d['id']),
                action: rows(d['conflict']).isNotEmpty
                    ? _conflict(context, c, d)
                    : FilledButton.tonalIcon(
                        onPressed: c.busy || c.pending(d['id'])
                            ? null
                            : () => _act(context, c, 'return', d),
                        icon: const Icon(Icons.check),
                        label: const Text('Wieder da'),
                      ),
              ),
          ],
        ],
      ],
    );
  }

  Widget _myPage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Meine Geräte', style: _large),
        _largeGap,
        FilledButton.icon(
          onPressed: () => _edit(context, c),
          icon: const Icon(Icons.add),
          label: const Text('Gerät eintragen'),
        ),
        if (c.own.isNotEmpty) ...[
          _gap,
          OutlinedButton.icon(
            onPressed: _labels,
            icon: const Icon(Icons.print_outlined),
            label: const Text('Etiketten drucken'),
          ),
          _largeGap,
          for (final d in c.own) _DeviceRow(d, c, () => _open(d['id'])),
          if (c.moreMine != null)
            OutlinedButton(
              onPressed: c.busy ? null : () => c.refresh(appendOwn: true),
              child: const Text('Weitere Geräte laden'),
            ),
        ] else ...[
          _largeGap,
          _empty(
            Icons.inventory_2_outlined,
            'Platz für deine Geräte',
            'Ein Name genügt. Fotos, Ort und Notizen kannst du später ergänzen.',
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final incoming =
        c.requests.where((r) => r['ownerId'] == c.uid).length +
        c.loans
            .where(
              (v) =>
                  v['ownerId'] == c.uid &&
                  (v['reported'] == true || rows(v['conflict']).isNotEmpty),
            )
            .length;
    return PopScope(
      canPop: !widget.active || tab == 0 && !_searchOnly && _text.text.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (popped || !widget.active) return;
        _home();
      },
      child: Scaffold(
        backgroundColor: _cream,
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  _header(),
                  if (c.demo)
                    Material(
                      color: _softOrange,
                      child: InkWell(
                        onTap: _switch,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 19,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.swap_horiz_rounded,
                                size: 20,
                                color: _burnt,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  'Lokale Demo · ${c.displayName}',
                                  style: _small.copyWith(
                                    color: _burnt,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                'Wechseln',
                                style: _small.copyWith(
                                  color: _burnt,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Icon(
                                Icons.expand_more,
                                size: 17,
                                color: _burnt,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (c.busy && !c.ready)
                    const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () => c.ready ? c.refresh() : c.start(),
                      child: ListView(
                        controller: _scroll,
                        key: PageStorageKey(
                          'lending/${c.uid}/$tab/$loanFilter/$_searchOnly',
                        ),
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(19, 19, 19, 42),
                        children: [
                          if (tab == 0 &&
                              !_searchOnly &&
                              _text.text.isEmpty) ...[
                            PreparednessLinks(widget.userId),
                            const FamilyLink(),
                            if (c.ready) _shortcuts(),
                            const SizedBox(height: 16),
                          ],
                          if (c.offline || c.problem != null || c.waiting > 0)
                            _SyncNotice(c),
                          for (final issue in c.issues)
                            _Plate(
                              color: _softOrange,
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${issue['name'] ?? 'Ausleihe'} · Abgleich offen',
                                    style: _strong,
                                  ),
                                  Text(
                                    '${issue['why']} Prüfe den tatsächlichen Stand${issue['peer'] == null ? '' : ' mit ${issue['peer']}'} und kläre die Übergabe.',
                                    style: _body,
                                  ),
                                  TextButton(
                                    onPressed: () => c.clearIssue(issue),
                                    child: const Text('Geklärt'),
                                  ),
                                ],
                              ),
                            ),
                          if (!c.ready && c.problem == null)
                            const Center(child: CircularProgressIndicator())
                          else if (c.ready)
                            switch (tab) {
                              0 => _searchPage(),
                              1 => _loansPage(),
                              2 => _myPage(),
                              _ => _Friends(c, _scan, widget.openVillage),
                            },
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: _select,
          backgroundColor: Colors.white,
          indicatorColor: _mist,
          elevation: 0,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.search_rounded),
              label: 'Suche',
            ),
            NavigationDestination(
              icon: Badge.count(
                count: incoming,
                isLabelVisible: incoming > 0,
                backgroundColor: _orange,
                child: const Icon(Icons.swap_horiz_rounded),
              ),
              label: 'Ausleihen',
            ),
            const NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              label: 'Geräte',
            ),
            const NavigationDestination(
              icon: Icon(Icons.people_alt_outlined),
              label: 'Freunde',
            ),
          ],
        ),
      ),
    );
  }
}

class _SyncNotice extends StatelessWidget {
  const _SyncNotice(this.c);
  final LendingController c;
  @override
  Widget build(BuildContext context) => _Plate(
    color: _softOrange,
    Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (c.problem != null) Text(c.problem!, style: _body),
              if (c.offline)
                Text(
                  c.syncedAt == 0
                      ? 'Offline · Kein geprüfter Stand'
                      : 'Offline · Stand ${shortTime(c.syncedAt)} Uhr',
                  style: _body,
                ),
              if (c.waiting > 0)
                Text(
                  'Noch nicht abgeglichen · ${c.waiting}',
                  style: _small.copyWith(
                    color: _burnt,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          onPressed: c.busy ? null : () => c.ready ? c.refresh() : c.start(),
          icon: const Icon(Icons.refresh_rounded),
          tooltip: 'Erneut versuchen',
        ),
      ],
    ),
  );
}
