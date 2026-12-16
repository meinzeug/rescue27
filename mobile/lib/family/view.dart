import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../preparedness/handbook.dart' show FieldArt;
import '../preparedness/pantry.dart';
import 'catalog.dart';
import 'controller.dart';

typedef _Map = Map<String, dynamic>;
const _green = Color(0xff173f32),
    _mint = Color(0xffe6f3eb),
    _muted = Color(0xff52675e),
    _line = Color(0xffdce6df),
    _rust = Color(0xff923f13),
    _cream = Color(0xffffebd8);
const _small = TextStyle(fontSize: 13, height: 1.45, color: _muted);
const _strong = TextStyle(
  fontSize: 17,
  height: 1.3,
  fontWeight: FontWeight.w800,
  color: _green,
);
List<_Map> _rows(dynamic list) =>
    list is List ? list.whereType<_Map>().toList() : [];
List<String> _strings(dynamic list) =>
    list is List ? list.whereType<String>().toList() : [];
String _fmt(num n) {
  final parts = n.toStringAsFixed(2).split('.');
  final whole = parts.first.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]}.',
  );
  final decimals = parts.last.replaceFirst(RegExp(r'0+$'), '');
  return decimals.isEmpty ? whole : '$whole,$decimals';
}

String _date(int? ms) {
  if (ms == null || ms <= 0) return 'Stand unbekannt';
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  String p(int x) => x.toString().padLeft(2, '0');
  return '${p(t.day)}.${p(t.month)}.${t.year} · ${p(t.hour)}:${p(t.minute)}';
}

String _people(int n) => n == 1 ? '1 Person' : '$n Personen';
String _days(int n) => n == 1 ? '1 Tag' : '$n Tage';
String _households(int n) => n == 1 ? '1 Haushalt' : '$n Haushalte';
String _dative(int n) => n == 1 ? 'einem Haushalt' : '$n Haushalten';
typedef _Item = ({String name, String unit});
_Item _key(String name, String unit) {
  String normalize(String s) =>
      s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  return (name: normalize(name), unit: normalize(unit));
}

String _pack(String id, num count) {
  final pack = familyPacks[id] ?? '';
  final label = familyProducts[id] ?? id;
  return '${_fmt(count)} × $label${pack.isEmpty ? '' : ' · $pack'}';
}

class _House {
  _House(this.raw, this.mine);
  final _Map raw;
  final bool mine;
  String get id => raw['id'];
  String get name => raw['label'];
  String get display => mine ? '$name (ich)' : name;
  _Map? get summary => raw['summary'] as _Map?;
  int? get people => summary?['people'] as int?;
  int? get stamp => summary?['updatedAt'] as int?;
  bool get old =>
      stamp == null ||
      DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(stamp!)) >
          const Duration(days: 7);
  List<String> get categories => _strings(raw['categories']);
  bool has(String category) =>
      summary != null && (mine || categories.contains(category));
  num? get water => has('Wasser') ? (summary?['liters'] as num?) : null;
  num? get kcal => has('Essen') ? (summary?['kcal'] as num?) : null;
  num amount(String id, {bool pending = false}) {
    if (!has(familyCategories[id] ?? '')) return 0;
    final values = summary?[pending ? 'pending' : 'counts'];
    return values is Map && values[id] is num ? values[id] as num : 0;
  }

  List<_Map> get custom => _rows(summary?['custom']);
  String get state {
    if (summary == null) {
      return mine
          ? 'Noch kein Vorrat erfasst'
          : categories.isEmpty
          ? 'Keine Angaben geteilt'
          : 'Noch kein Stand empfangen';
    }
    final source = raw['source'] as String?;
    return [?source, _date(stamp), if (old) 'Stand prüfen'].join(' · ');
  }
}

/// One group at a time: an online member with a paired radio is still just
/// one household. Shopping intentions never contribute to available stock.
class _Plan {
  _Plan(this.group, this.controller) {
    final distinct = <String>{};
    houses = [
      for (final m in _rows(group['members']))
        if (distinct.add(m['id'])) _House(m, m['id'] == group['me']),
    ];
    mine = houses.where((h) => h.mine).firstOrNull;
    final ids = controller.included;
    present = houses.where((h) => ids.contains(h.id)).toList();
    sources = present
        .where((h) => !controller.withoutStock.contains(h.id))
        .toList();
    days = controller.targetDays ?? (mine?.summary?['days'] as int?) ?? 14;
    for (final h in present) {
      final n = count(h);
      if (n == null) {
        unknown++;
      } else {
        people += n;
      }
    }
    for (final h in sources) {
      liters += h.water ?? 0;
      kcal += h.kcal ?? 0;
    }
  }
  final FamilyController controller;
  final _Map group;
  late final List<_House> houses, present, sources;
  late final _House? mine;
  late final int days;
  int unknown = 0, people = 0;
  num liters = 0, kcal = 0;
  bool get local => group['id'] == 'local';
  bool get owner => group['owner'] == true && !local;
  int? count(_House h) => controller.peopleOverride[h.id] ?? h.people;
  int get waterTarget => people * days * 2;
  int get kcalTarget => people * days * 2200;
  num total(String id, {bool pending = false}) =>
      sources.fold<num>(0, (n, h) => n + h.amount(id, pending: pending));
  int missingData(String category) => sources
      .where(
        (h) =>
            !h.has(category) ||
            category == 'Wasser' && h.water == null ||
            category == 'Essen' && h.kcal == null,
      )
      .length;
  int target(String id) {
    if (people == 0) return 0;
    final pd = people * days;
    return switch (id) {
      'opener' || 'radio' => 1,
      'torch' => (people / 2).ceil(),
      'batteries' => (people / 2).ceil() + 1,
      'powerbank' => (people / 3).ceil(),
      'soap' => (pd / 45).ceil(),
      'paper' => (pd / 32).ceil(),
      'bags' => (pd / 40).ceil(),
      _ => 0,
    };
  }

  String role(_House h) => !present.contains(h)
      ? 'Nicht dabei'
      : sources.contains(h)
      ? 'Mit Vorräten'
      : 'Ohne Vorräte';
}

Widget _panel(
  List<Widget> children, {
  Color color = Colors.white,
  VoidCallback? onTap,
}) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: color == Colors.white ? _line : color),
  ),
  child: Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  ),
);
Widget _title(String text) => Padding(
  padding: const EdgeInsets.fromLTRB(2, 9, 2, 12),
  child: Text(text, style: _strong.copyWith(fontSize: 20)),
);
Widget _note(String body, {bool warn = false}) => _panel([
  Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        warn ? Icons.info_outline : Icons.lock_outline,
        color: warn ? _rust : _green,
        size: 20,
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(body, style: _small.copyWith(color: warn ? _rust : _green)),
      ),
    ],
  ),
], color: warn ? _cream : _mint);
Widget _button(
  String label,
  IconData icon,
  VoidCallback? action, {
  bool primary = false,
}) => primary
    ? FilledButton.icon(
        onPressed: action,
        icon: Icon(icon, size: 19),
        label: Text(label),
      )
    : OutlinedButton.icon(
        onPressed: action,
        icon: Icon(icon, size: 19),
        label: Text(label),
      );

class FamilyPage extends StatefulWidget {
  const FamilyPage(this.controller, {super.key, this.initialTab = 'plan'});
  final FamilyController controller;
  final String initialTab;
  @override
  State<FamilyPage> createState() => _FamilyPageState();
}

class _FamilyPageState extends State<FamilyPage> {
  FamilyController get c => widget.controller;
  bool working = false;
  late int tab = switch (widget.initialTab) {
    'households' => 1,
    'cart' => 2,
    'share' => 3,
    _ => 0,
  };
  // Both shortcuts are filtered views of the selected plan. Keep them on
  // this route so group changes and new consents use the same controller.
  late String section = switch (widget.initialTab) {
    'kit' || 'custom' => widget.initialTab,
    _ => 'plan',
  };
  void _selectTab(int index) => setState(() {
    tab = index;
    if (index == 0) section = 'plan';
  });
  bool get busy => working || c.busy;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !busy) unawaited(_refresh());
    });
  }

  void toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<T?> _task<T>(Future<T> Function() work, {String? done}) async {
    if (!mounted || busy) return null;
    setState(() => working = true);
    try {
      final result = await work();
      if (done != null) toast(done);
      return result;
    } catch (e) {
      final text = e.toString().replaceFirst(
        RegExp(r'^(Exception|Bad state):\s*'),
        '',
      );
      toast(
        text.length > 180 || text.contains('Instance of')
            ? 'Nicht gespeichert. Prüfe Verbindung und Eingaben.'
            : text,
      );
      return null;
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _refresh() async {
    await _task(c.refresh);
  }

  Future<void> _pantry(String page) async {
    await showPantry(context, c.profile, page: page);
    if (mounted) await _refresh();
  }

  bool _same(_Plan p) => mounted && p.group['id'] == c.selectedId;
  Future<bool> _confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
  Future<T?> _sheet<T>(
    String title,
    Widget Function(BuildContext, StateSetter) content,
  ) => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            20 + MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: _strong.copyWith(fontSize: 22)),
              const SizedBox(height: 14),
              content(ctx, update),
            ],
          ),
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final group = c.selected;
      final p = group == null ? null : _Plan(group, c);
      return Scaffold(
        appBar: AppBar(
          title: const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Familienverbund'),
          ),
          actions: [
            IconButton(
              tooltip: 'Aktualisieren',
              onPressed: busy ? null : _refresh,
              icon: const Icon(Icons.sync),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: _selectTab,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.donut_large_outlined),
              label: 'Plan',
            ),
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              label: 'Haushalte',
            ),
            NavigationDestination(
              icon: Icon(Icons.shopping_basket_outlined),
              label: 'Einkauf',
            ),
            NavigationDestination(
              icon: Icon(Icons.lock_outline),
              label: 'Freigabe',
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (busy) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    key: ValueKey('${c.selectedId}.$tab.$section'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 30),
                    children: [
                      _groupPicker(p),
                      if (c.error != null) _note(c.error!, warn: true),
                      if (p == null) ...[
                        if (!busy)
                          _button('Erneut versuchen', Icons.refresh, _refresh),
                      ] else ...[
                        if (!p.local) _syncNote(),
                        if (tab == 0) ..._plan(p),
                        if (tab == 1) ..._householdPage(p),
                        if (tab == 2) ..._shopping(p),
                        if (tab == 3) ..._sharing(p),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _groupPicker(_Plan? p) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: _line),
          borderRadius: BorderRadius.circular(18),
        ),
        child: ListTile(
          leading: Icon(
            p?.local == true ? Icons.cell_tower : Icons.groups_2_outlined,
            color: _green,
          ),
          title: Text(p?.group['name'] ?? 'Verbund auswählen', style: _strong),
          subtitle: Text(
            p?.local == true ? 'Bestätigte Funkkontakte' : 'Onlinegruppe',
            style: _small,
          ),
          trailing: const Icon(Icons.expand_more),
          onTap: busy ? null : _pickGroup,
        ),
      ),
      if (c.account && c.groups.length <= 1)
        Wrap(
          alignment: WrapAlignment.spaceAround,
          children: [
            TextButton(
              onPressed: busy ? null : () => _newGroup(false),
              child: const Text('Gruppe erstellen'),
            ),
            TextButton(
              onPressed: busy ? null : () => _newGroup(true),
              child: const Text('Beitreten'),
            ),
          ],
        ),
      const SizedBox(height: 12),
    ],
  );

  Widget _syncNote() {
    final t = c.syncedAt;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        '${c.online ? "Abgeglichen" : "Offline · letzter Abgleich"} · ${_date(t?.millisecondsSinceEpoch)}',
        style: _small.copyWith(color: c.online ? _muted : _rust),
      ),
    );
  }

  Future<void> _pickGroup() async {
    final result = await _sheet<String>(
      'Verbund wechseln',
      (ctx, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final g in c.groups)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                g['id'] == 'local' ? Icons.cell_tower : Icons.groups_2_outlined,
              ),
              title: Text(g['name']),
              subtitle: Text(
                g['id'] == 'local'
                    ? 'Nur per Funk'
                    : _households(_rows(g['members']).length),
              ),
              trailing: g['id'] == c.selectedId
                  ? const Icon(Icons.check_circle, color: _green)
                  : null,
              onTap: () => Navigator.pop(ctx, g['id']),
            ),
          const Divider(),
          if (c.account) ...[
            _button(
              'Gruppe erstellen',
              Icons.add,
              () => Navigator.pop(ctx, '+create'),
              primary: true,
            ),
            const SizedBox(height: 8),
            _button(
              'Mit Code beitreten',
              Icons.key,
              () => Navigator.pop(ctx, '+join'),
            ),
          ] else
            const Text(
              'Für Onlinegruppen brauchst du ein Dorfspy-Konto. Vor Ort kannst du mit bestätigten QR-Kontakten planen.',
              style: _small,
            ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    if (result == '+create' || result == '+join') {
      return _newGroup(result == '+join');
    }
    if (result != c.selectedId) {
      await _task(() async {
        await c.select(result);
        if (mounted) setState(() => tab = 0);
      });
    }
  }

  Future<void> _newGroup(bool join) async {
    var entry = '', label = c.ownLabel;
    final validName = RegExp(r'^[^<>\x00-\x1f]{1,40}$');
    final fields = await _sheet<_Map>(
      join ? 'Verbund beitreten' : 'Gruppe erstellen',
      (ctx, update) {
        final code = entry.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
        final complete =
            validName.hasMatch(label.trim()) &&
            (join
                ? RegExp(
                    r'^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{16}$',
                  ).hasMatch(code)
                : validName.hasMatch(entry.trim()));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              autocorrect: false,
              enableSuggestions: false,
              maxLength: join ? 32 : 40,
              textCapitalization: join
                  ? TextCapitalization.characters
                  : TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: join ? 'Einladungscode' : 'Gruppenname',
                hintText: join ? '16 Zeichen' : 'Familie am See',
              ),
              onChanged: (s) => update(() => entry = s),
            ),
            TextFormField(
              initialValue: label,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: 'Name meines Haushalts',
                hintText: 'Zum Beispiel Haus am Park',
              ),
              onChanged: (s) => update(() => label = s),
            ),
            const Text(
              'Die Gruppe sieht deinen Haushaltsnamen. Vorräte und Einkäufe bleiben bis zu deiner Freigabe privat.',
              style: _small,
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: complete
                  ? () => Navigator.pop(ctx, {
                      if (join) 'code': code else 'name': entry.trim(),
                      'label': label.trim(),
                    })
                  : null,
              child: Text(join ? 'Einladung prüfen' : 'Gruppe anlegen'),
            ),
          ],
        );
      },
    );
    if (!mounted || fields == null) return;
    if (join) {
      final info = await _task(
        () => c.run('familyPreview', {'code': fields['code']}),
      );
      if (!mounted || info == null) return;
      if (!await _confirm(
        '„${info['name']}“ beitreten?',
        'Einladung von ${info['ownerLabel']}. Gültig bis ${_date(info['expires'])} Uhr. Du trittst als „${fields['label']}“ bei. Alle Freigaben bleiben ausgeschaltet.',
        'Beitreten',
      )) {
        return;
      }
    }
    await _task(() async {
      final r = await c.run(join ? 'familyJoin' : 'familyCreate', fields);
      final id = r['id'];
      if (mounted && id is String && c.selectedId != id) await c.select(id);
      if (mounted) setState(() => tab = 1);
    });
  }

  Future<void> _invite(_Plan p) async {
    final r = await _task(() => c.run('familyInvite', {'id': p.group['id']}));
    if (!_same(p) || r == null || r['code'] is! String) return;
    final code = r['code'] as String;
    final readable = RegExp(
      r'.{1,4}',
    ).allMatches(code).map((m) => m[0]).join(' ');
    await _sheet<void>(
      'Haushalt einladen',
      (ctx, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Einmaliger Code für „${p.group['name']}“', style: _small),
          const SizedBox(height: 10),
          SelectableText(
            readable,
            style: _strong.copyWith(fontSize: 23, letterSpacing: 1),
          ),
          const SizedBox(height: 12),
          Text(
            'Gültig bis ${_date(r['expires'])} Uhr. Gib ihn nur dem gewünschten Haushalt. Er wird nur jetzt vollständig angezeigt.',
          ),
          const SizedBox(height: 12),
          _button('Code kopieren', Icons.copy, () async {
            try {
              await Clipboard.setData(ClipboardData(text: code));
              if (ctx.mounted) Navigator.pop(ctx);
              toast('Einladungscode kopiert.');
            } catch (_) {
              toast('Bitte markiere und kopiere den Code manuell.');
            }
          }, primary: true),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Schließen'),
          ),
        ],
      ),
    );
  }

  List<Widget> _plan(_Plan p) {
    final n = p.people;
    final missing = math.max<num>(0, p.waterTarget - p.liters);
    final planned = p.total('water', pending: true) * 1.5;
    final stale = p.sources.where((h) => h.summary != null && h.old).length;
    return [
      if (section != 'plan') ...[
        _title(section == 'kit' ? 'Gemeinsame Ausstattung' : 'Eigene Artikel'),
        Text(
          '${_households(p.present.length)} · ${_people(n)}${p.unknown > 0 ? ' + ?' : ''} · ${_days(p.days)}',
          style: _small,
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: busy ? null : () => _editPlan(p),
              child: const Text('Auswahl & Szenarien'),
            ),
            TextButton(
              onPressed: () => _selectTab(0),
              child: const Text('Gesamter Plan'),
            ),
          ],
        ),
      ] else
        _panel([
          Text('Wer kommt zusammen?', style: _strong),
          const SizedBox(height: 5),
          Text(
            '${_households(p.present.length)} · ${_people(n)}${p.unknown > 0 ? ' + ?' : ''} · ${_days(p.days)}',
          ),
          if (p.present.isNotEmpty)
            Text(
              p.present
                  .map(
                    (h) =>
                        h.name +
                        (p.sources.contains(h) ? '' : ' (ohne Vorräte)'),
                  )
                  .join(' · '),
              style: _small,
            ),
          const SizedBox(height: 12),
          _button(
            'Auswahl & Szenarien',
            Icons.tune,
            busy ? null : () => _editPlan(p),
          ),
        ], onTap: busy ? null : () => _editPlan(p)),
      if (p.unknown > 0)
        _note(
          'Bei ${_dative(p.unknown)} fehlt die Personenzahl. Wähle eine Schätzung unter „Auswahl & Szenarien“. Der Bedarf gilt bisher nur für bekannte Personen.',
          warn: true,
        ),
      if (p.present.isEmpty)
        _note(
          'Wähle die Haushalte aus, die gemeinsam versorgt werden sollen.',
          warn: true,
        ),
      if (stale > 0)
        _note(
          '${_households(stale)} mit unbekanntem oder über sieben Tage altem Stand. Bitte vor dem Einkauf nachfragen.',
          warn: true,
        ),
      if (section == 'plan') ...[
        _resource(p, 'Wasser', p.liters, p.waterTarget, 'l', [
          for (final h in p.sources)
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(
                '${h.display} · ${h.water == null ? _hidden(h, 'Wasser') : '${_fmt(h.water!)} l'}${h.amount('water', pending: true) > 0 ? ' · ${_fmt(h.amount('water', pending: true) * 1.5)} l geplant' : ''}',
                style: const TextStyle(color: Colors.white, height: 1.35),
              ),
            ),
          if (planned > 0) ...[
            const Divider(color: Colors.white30, height: 24),
            Text(
              '${_fmt(planned)} l zugesagt. ${missing > planned ? 'Danach fehlen rechnerisch noch ${_fmt(missing - planned)} l.' : 'Wenn alle einkaufen, ist der bekannte Bedarf gedeckt.'}',
              style: const TextStyle(color: Color(0xffffd6a5), height: 1.4),
            ),
          ],
        ]),
        _resource(p, 'Essen', p.kcal, p.kcalTarget, 'kcal', const []),
        Text(
          'Planwerte pro Person und Tag sind 2 l zum Trinken und Kochen sowie 2.200 kcal. Passt die Mengen an euren tatsächlichen Bedarf an. Gezählt werden Vorräte im Regal. Bei anderen Haushalten zählen eigene Lebensmittel und Getränke nur mit Artikel- und Kategorienfreigabe.',
          style: _small,
        ),
        const SizedBox(height: 12),
        _button(
          'Einkäufe abstimmen',
          Icons.shopping_basket_outlined,
          () => setState(() => tab = 2),
          primary: true,
        ),
        const SizedBox(height: 12),
      ],
      if (section == 'kit')
        const Text(
          'Hier zählen Ausrüstung und Hygiene aus dem Katalog. Tippe auf einen Artikel, um Bestand und geplante Einkäufe je Haushalt zu sehen.',
          style: _small,
        ),
      if (section != 'custom')
        for (final category in ['Ausrüstung', 'Hygiene']) ...[
          _title(category),
          _panel([
            if (p.missingData(category) > 0)
              Text(
                'Von ${_dative(p.missingData(category))} fehlen Angaben.',
                style: _small.copyWith(color: _rust),
              ),
            for (final id in familyProducts.keys.where(
              (id) => familyCategories[id] == category,
            ))
              _equipment(p, id),
          ]),
        ],
      if (section != 'kit') ..._custom(p),
      if (p.local && p.houses.length <= 1)
        _note(
          'Bestätige im Dorfmodus einen Kontakt per QR-Code, um vor Ort mit anderen Haushalten zu planen. Du entscheidest für jede Person, was sie erhält.',
        ),
    ];
  }

  String _hidden(_House h, String category) => h.mine
      ? 'Noch kein Stand'
      : h.categories.contains(category)
      ? 'Stand fehlt'
      : 'Nicht geteilt';

  Future<void> _breakdown(_Plan p, String category, {String? product}) async {
    final water = category == 'Wasser';
    final label = product == null
        ? (water ? 'Trinkwasser' : 'Lebensmittel')
        : familyProducts[product]!;
    final unit = product == null
        ? (water ? 'l' : 'kcal')
        : familyUnits[product] ?? '';
    String contribution(_House h) {
      if (!p.sources.contains(h)) return p.role(h);
      if (!h.has(category)) return _hidden(h, category);
      final value = product == null
          ? (water ? h.water : h.kcal)
          : h.amount(product);
      if (value == null) return _hidden(h, category);
      final planned = product == null
          ? (water ? h.amount('water', pending: true) * 1.5 : 0)
          : h.amount(product, pending: true);
      return '${_fmt(value)} $unit vorhanden${planned > 0 ? ' · ${_fmt(planned)} $unit geplant' : ''}';
    }

    final result = await _sheet<String>(
      '$label nach Haushalt',
      (ctx, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (product == null)
            Text(
              '${_people(p.people)} × ${_days(p.days)} × ${water ? '2 l' : '2.200 kcal'} = ${_fmt(water ? p.waterTarget : p.kcalTarget)} $unit',
              style: _strong,
            ),
          if (p.unknown > 0)
            const Text(
              'Der Bedarf gilt nur für Personen mit bekannter Anzahl.',
              style: _small,
            ),
          const SizedBox(height: 8),
          const Text(
            'Geplante Einkäufe zählen erst zum Vorrat, wenn sie im Regal liegen.',
            style: _small,
          ),
          for (final h in p.houses) ...[
            const Divider(height: 24),
            Text(h.display, style: _strong),
            Text(contribution(h)),
            Text(
              h.state,
              style: _small.copyWith(
                color: h.old && h.summary != null ? _rust : _muted,
              ),
            ),
          ],
          const SizedBox(height: 14),
          _button(
            'Haushalte ansehen',
            Icons.home_outlined,
            () => Navigator.pop(ctx, 'houses'),
          ),
          _button(
            'Einkäufe abstimmen',
            Icons.shopping_basket_outlined,
            () => Navigator.pop(ctx, 'cart'),
            primary: true,
          ),
          _button(
            'Mein Vorrat',
            Icons.inventory_2_outlined,
            () => Navigator.pop(ctx, 'stock'),
          ),
          _button(
            'Freigaben prüfen',
            Icons.lock_outline,
            () => Navigator.pop(ctx, 'share'),
          ),
        ],
      ),
    );
    if (!mounted || !_same(p) || result == null) return;
    if (result == 'stock') {
      await _pantry('stock');
      return;
    }
    final next = switch (result) {
      'houses' => 1,
      'cart' => 2,
      _ => 3,
    };
    if (tab == next) return;
    final previous = tab;
    ModalRoute.of(context)?.addLocalHistoryEntry(
      LocalHistoryEntry(
        onRemove: () {
          if (_same(p) && tab == next) setState(() => tab = previous);
        },
      ),
    );
    setState(() => tab = next);
  }

  Widget _resource(
    _Plan p,
    String category,
    num value,
    int target,
    String unit,
    List<Widget> detail,
  ) {
    final water = category == 'Wasser';
    final gap = math.max<num>(0, target - value);
    final unknown = p.missingData(category);
    final color = water ? Colors.white : _green;
    final sub = water ? const Color(0xffccdfd6) : _muted;
    final accent = water ? const Color(0xffffcd92) : _rust;
    final complete = p.unknown == 0 && unknown == 0;
    final hidden = unknown > 0 && unknown == p.sources.length;
    final label = water ? 'Trinkwasser' : 'Lebensmittel';
    return _panel(
      [
        Row(
          children: [
            FieldArt(water ? 'bottle' : 'food', size: 38),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label, style: _strong.copyWith(color: color)),
            ),
            Icon(Icons.chevron_right, color: color),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          hidden ? 'Stand offen' : '${_fmt(value)} $unit',
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            color: color,
            letterSpacing: -.8,
          ),
        ),
        if (target > 0) ...[
          Text(
            '${hidden ? 'Bedarf' : 'von'} ${_fmt(target)} $unit für ${_days(p.days)}',
            style: TextStyle(color: sub),
          ),
          const SizedBox(height: 13),
          if (!hidden)
            LinearProgressIndicator(
              value: (value / target).clamp(0, 1),
              minHeight: 9,
              color: water ? const Color(0xffffbd74) : _green,
              backgroundColor: water ? Colors.white24 : _mint,
              borderRadius: BorderRadius.circular(10),
              semanticsLabel: label,
            ),
          const SizedBox(height: 10),
          if (!hidden)
            Text(
              gap > 0
                  ? '${complete ? 'Es fehlen' : 'Rechnerische Lücke'} ${_fmt(gap)} $unit'
                  : complete
                  ? 'Ziel erreicht'
                  : 'Bekannter Bedarf gedeckt',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: gap > 0 ? accent : color,
              ),
            ),
        ] else
          Text('Bedarf offen', style: TextStyle(color: accent)),
        if (unknown > 0)
          Text(
            'Von ${_dative(unknown)} fehlen Angaben. Nur bekannte Mengen sind eingerechnet.',
            style: _small.copyWith(color: sub),
          ),
        if (detail.isNotEmpty) ...[const SizedBox(height: 6), ...detail],
      ],
      color: water ? _green : Colors.white,
      onTap: () => _breakdown(p, category),
    );
  }

  Widget _equipment(_Plan p, String id) {
    final qty = p.total(id), target = p.target(id);
    final pending = p.total(id, pending: true);
    final missing = math.max<num>(0, target - qty);
    final hidden =
        p.sources.isNotEmpty &&
        p.missingData(familyCategories[id]!) == p.sources.length;
    return InkWell(
      onTap: () => _breakdown(p, familyCategories[id]!, product: id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Icon(
              target > 0 && missing == 0
                  ? Icons.check_circle_outline
                  : Icons.circle_outlined,
              color: hidden
                  ? _muted
                  : missing > 0
                  ? _rust
                  : _green,
              size: 21,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    familyProducts[id]!,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    hidden
                        ? 'Stand offen${target > 0 ? ' · Bedarf $target ${familyUnits[id] ?? ''}' : ''}'
                        : '${_fmt(qty)}${target > 0 ? ' von $target' : ''} ${familyUnits[id] ?? ''}${missing > 0 ? ' · ${_fmt(missing)} fehlen' : ''}${pending > 0 ? ' · ${_fmt(pending)} geplant' : ''}',
                    style: _small,
                  ),
                ],
              ),
            ),
            if (!hidden && missing > pending)
              IconButton(
                tooltip: '${familyProducts[id]} einplanen',
                onPressed: busy ? null : () => _buy(id, missing - pending),
                icon: const Icon(Icons.add_shopping_cart),
              ),
            const Icon(Icons.chevron_right, color: _green),
          ],
        ),
      ),
    );
  }

  Future<void> _editPlan(_Plan p) async {
    final ids = {for (final h in p.present) h.id};
    final empty = <String>{...c.withoutStock};
    final counts = <String, int>{...c.peopleOverride};
    int? days = c.targetDays;
    var name = '';
    final scenarios = Map<String, List<String>>.of(c.scenarios);
    final result = await _sheet<_Map>('Wer kommt zusammen?', (ctx, update) {
      Widget choice(_House h) {
        final selected = ids.contains(h.id);
        final current = counts[h.id] ?? h.people;
        return _panel([
          Text(h.display, style: _strong),
          const SizedBox(height: 8),
          DropdownButton<String>(
            value: !selected
                ? 'Nicht dabei'
                : empty.contains(h.id)
                ? 'Ohne Vorräte'
                : 'Mit Vorräten',
            isExpanded: true,
            itemHeight: null,
            items: [
              for (final s in ['Mit Vorräten', 'Ohne Vorräte', 'Nicht dabei'])
                DropdownMenuItem(
                  value: s,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(s),
                  ),
                ),
            ],
            onChanged: (v) => update(() {
              if (v == 'Nicht dabei') {
                ids.remove(h.id);
              } else {
                ids.add(h.id);
              }
              if (v == 'Ohne Vorräte') {
                empty.add(h.id);
              } else {
                empty.remove(h.id);
              }
            }),
          ),
          if (selected) ...[
            Text(
              current == null ? 'Personenzahl fehlt' : _people(current),
              style: _strong,
            ),
            Text(
              counts.containsKey(h.id)
                  ? 'Für diese Auswahl angepasst'
                  : h.people == null
                  ? 'Bitte schätzen oder offen lassen.'
                  : 'Laut Haushalt',
              style: _small,
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Eine Person weniger bei ${h.name}',
                  onPressed: current == null || current <= 1
                      ? null
                      : () => update(() => counts[h.id] = current - 1),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                IconButton(
                  tooltip: 'Eine Person mehr bei ${h.name}',
                  onPressed: current != null && current >= 12
                      ? null
                      : () => update(() => counts[h.id] = (current ?? 0) + 1),
                  icon: const Icon(Icons.add_circle_outline),
                ),
                if (counts.containsKey(h.id))
                  TextButton(
                    onPressed: () => update(() => counts.remove(h.id)),
                    child: const Text('Zurücksetzen'),
                  ),
              ],
            ),
          ],
        ]);
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scenarios.isNotEmpty) ...[
            Text('Gespeicherte Szenarien', style: _strong),
            for (final s in scenarios.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.key),
                subtitle: Text(_households(s.value.length)),
                onTap: () => Navigator.pop(ctx, {'load': s.key}),
                trailing: IconButton(
                  tooltip: 'Szenario löschen',
                  onPressed: () => Navigator.pop(ctx, {'remove': s.key}),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            const Divider(),
          ],
          const Text(
            'Diese Auswahl bleibt auf deinem Handy. „Ohne Vorräte“ zählt Personen mit, lässt ihren Bestand und ihre Einkäufe außen vor.',
            style: _small,
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => update(() {
                  ids
                    ..clear()
                    ..addAll(p.houses.map((h) => h.id));
                  empty.clear();
                }),
                child: const Text('Alle'),
              ),
              TextButton(
                onPressed: () => update(() {
                  ids
                    ..clear()
                    ..add(p.group['me']);
                  empty.clear();
                }),
                child: const Text('Nur ich'),
              ),
            ],
          ),
          for (final h in p.houses) choice(h),
          const Text('Planungszeitraum', style: _strong),
          const SizedBox(height: 6),
          Wrap(
            spacing: 7,
            children: [
              for (final d in <int?>[null, 7, 10, 14, 30, 60, 90])
                ChoiceChip(
                  label: Text(
                    d == null
                        ? 'Mein Ziel (${_days(p.mine?.summary?['days'] ?? 14)})'
                        : _days(d),
                  ),
                  selected: days == d,
                  onSelected: (_) => update(() => days = d),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            maxLength: 40,
            decoration: const InputDecoration(
              labelText: 'Szenarioname (optional)',
              hintText: 'Zum Beispiel Bei Mama',
            ),
            onChanged: (v) => name = v.trim(),
          ),
          _button(
            'Auswahl übernehmen',
            Icons.check,
            ids.isEmpty ? null : () => Navigator.pop(ctx, {'save': name}),
            primary: true,
          ),
        ],
      );
    });
    if (!_same(p) || result == null) return;
    if (result['load'] != null) {
      await _task(() => c.applyScenario(result['load']));
      return;
    }
    if (result['remove'] != null) {
      if (await _confirm(
            'Szenario löschen?',
            '„${result['remove']}“ wird von diesem Handy entfernt. Alle Vorräte bleiben erhalten.',
            'Löschen',
          ) &&
          _same(p)) {
        await _task(() => c.removeScenario(result['remove']));
      }
      return;
    }
    if (name.isNotEmpty &&
        scenarios.containsKey(name) &&
        !await _confirm(
          'Szenario ersetzen?',
          '„$name“ wird mit der neuen Auswahl gespeichert.',
          'Ersetzen',
        )) {
      return;
    }
    if (!_same(p)) return;
    await _task(() async {
      await c.include(ids);
      if (!_same(p)) return;
      await c.options(
        withoutStock: empty.intersection(ids),
        peopleOverride: {
          for (final e in counts.entries)
            if (ids.contains(e.key)) e.key: e.value,
        },
        targetDays: days,
      );
      if (name.isNotEmpty && _same(p)) await c.saveScenario(name);
    });
  }

  List<Widget> _custom(_Plan p) {
    final labels = <_Item, _Item>{};
    final totals = <_Item, num>{};
    final details = <_Item, List<String>>{};
    void collect(_Map item, [_House? h]) {
      final name = item['name'] as String, unit = item['unit'] as String;
      final key = _key(name, unit);
      labels.putIfAbsent(key, () => (name: name, unit: unit));
      if (h != null) {
        final qty = item['qty'] as num;
        totals[key] = (totals[key] ?? 0) + qty;
        details
            .putIfAbsent(key, () => [])
            .add('${h.display} · ${_fmt(qty)} $unit');
      }
    }

    for (final h in p.sources) {
      for (final item in h.custom) {
        collect(item, h);
      }
    }
    for (final goal in c.customGoals) {
      collect(goal);
    }
    Widget entry(_Item key) {
      final label = labels[key]!;
      final quantity = totals[key] ?? 0;
      final target = c.goalFor(label.name, label.unit);
      final gap = math.max<num>(0, (target ?? 0) - quantity);
      return _panel([
        Text(label.name, style: _strong),
        const SizedBox(height: 5),
        Text(
          '${_fmt(quantity)}${target == null ? '' : ' von ${_fmt(target)}'} ${label.unit}',
        ),
        if (target != null)
          Text(
            gap > 0 ? 'Es fehlen ${_fmt(gap)} ${label.unit}' : 'Ziel erreicht',
            style: _small.copyWith(color: gap > 0 ? _rust : _green),
          ),
        for (final line in details[key] ?? const <String>[])
          Text(line, style: _small),
        Wrap(
          spacing: 10,
          children: [
            TextButton(
              onPressed: busy ? null : () => _customGoal(p, label, target),
              child: Text(target == null ? 'Ziel setzen' : 'Ziel ändern'),
            ),
            if (gap > 0)
              TextButton(
                onPressed: busy ? null : () => _buyCustom(p, label, gap),
                child: const Text('Einkauf planen'),
              ),
          ],
        ),
      ]);
    }

    return [
      if (section != 'custom') _title('Eigene Artikel'),
      const Text(
        'Gleiche Namen und Einheiten werden zusammengezählt. Ziele gelten nur für diesen Verbund auf deinem Handy.',
        style: _small,
      ),
      const SizedBox(height: 10),
      if (labels.isEmpty)
        _note(
          'Für diese Auswahl sind keine eigenen Artikel sichtbar. Andere Haushalte entscheiden für jeden Artikel einzeln über die Freigabe.',
        ),
      for (final key in labels.keys) entry(key),
      _button(
        'Eigenen Artikel anlegen',
        Icons.add_box_outlined,
        () => _pantry('stock'),
      ),
      const SizedBox(height: 7),
      const Text(
        'Erfasse im Vorrat den Namen, die Menge und die Einheit. Für andere wird der Artikel erst nach eigener Freigabe sichtbar.',
        style: _small,
      ),
    ];
  }

  Future<num?> _quantity(
    String title,
    String message,
    num? initial, {
    bool whole = false,
    bool clear = false,
  }) async {
    num? number = initial;
    return _sheet<num>(
      title,
      (ctx, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message, style: _small),
          const SizedBox(height: 12),
          TextFormField(
            initialValue: initial == null
                ? ''
                : initial.toString().replaceAll('.', ','),
            keyboardType: TextInputType.numberWithOptions(decimal: !whole),
            autofocus: true,
            decoration: InputDecoration(labelText: whole ? 'Anzahl' : 'Menge'),
            onChanged: (text) => update(() {
              final value = text.trim().replaceAll(',', '.');
              number =
                  RegExp(whole ? r'^\d+$' : r'^\d+(?:\.\d+)?$').hasMatch(value)
                  ? num.tryParse(value)
                  : null;
            }),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed:
                number != null &&
                    number!.isFinite &&
                    number! > 0 &&
                    number! <= 1000000
                ? () => Navigator.pop(ctx, number)
                : null,
            child: Text(clear ? 'Ziel speichern' : 'Auf meine Liste'),
          ),
          if (clear && initial != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 0),
              child: const Text('Ziel entfernen'),
            ),
        ],
      ),
    );
  }

  Future<void> _customGoal(_Plan p, _Item item, num? initial) async {
    final n = await _quantity(
      '${item.name} · ${item.unit}',
      'Welche Gesamtmenge braucht ihr in diesem Verbund?',
      initial,
      clear: true,
    );
    if (_same(p) && n != null) {
      await _task(() => c.customGoal(item.name, item.unit, n == 0 ? null : n));
    }
  }

  Future<void> _buyCustom(_Plan p, _Item item, num proposed) async {
    final n = await _quantity(
      '${item.name} · ${item.unit}',
      'Eigene Einkaufsartikel bleiben privat. Prüfe, ob du den Artikel schon eingeplant hast.',
      proposed,
    );
    if (_same(p) && n != null) {
      await _task(
        () => c.buyCustom(item.name, item.unit, n),
        done: 'Zur eigenen Einkaufsliste hinzugefügt.',
      );
    }
  }

  Future<void> _buy(String id, num proposed) async {
    final quantity = await _quantity(
      familyProducts[id]!,
      '${familyUnits[id]} · ${familyPacks[id]}. Die Menge kommt auf deine eigene Einkaufsliste. Prüfe vorab die Zusagen der anderen Haushalte.',
      proposed.ceil(),
      whole: true,
    );
    if (mounted && quantity != null) {
      await _task(
        () => c.buy(id, quantity.toInt()),
        done: 'Zur eigenen Einkaufsliste hinzugefügt.',
      );
    }
  }

  List<Widget> _shopping(_Plan p) {
    final pending = p.total('water', pending: true) * 1.5;
    final gap = math.max<num>(0, p.waterTarget - p.liters);
    final rest = math.max<num>(0, gap - pending);
    final plannedKcal = familyKcal.entries.fold<num>(
      0,
      (n, e) => n + e.value * p.total(e.key, pending: true),
    );
    return [
      _title('Wer übernimmt was?'),
      _note(
        'Einkaufslisten zeigen Zusagen. Erst nach dem Einlagern zählen die Mengen als Vorrat. Berücksichtigt sind die Haushalte deiner Auswahl mit Vorräten.',
      ),
      _panel([
        const Text('Trinkwasser', style: _strong),
        const SizedBox(height: 6),
        Text('${_fmt(p.liters)} l vorhanden · ${_fmt(gap)} l fehlen'),
        Text('${_fmt(pending)} l geplant', style: _small),
        if (p.unknown > 0 || p.missingData('Wasser') > 0)
          const Text(
            'Angaben fehlen. Bitte vor dem Einkauf bei den anderen Haushalten nachfragen.',
            style: TextStyle(color: _rust),
          ),
        if (rest > 0) ...[
          const SizedBox(height: 8),
          Text('Nach den Zusagen fehlen rechnerisch noch ${_fmt(rest)} l.'),
          const SizedBox(height: 10),
          _button(
            'Trinkwasser einplanen',
            Icons.add_shopping_cart,
            busy ? null : () => _buy('water', rest / 1.5),
            primary: true,
          ),
        ] else if (p.waterTarget > 0)
          Text(
            gap > 0
                ? 'Mit den Zusagen wäre der bekannte Bedarf gedeckt.'
                : 'Der bekannte Bedarf ist schon gedeckt.',
            style: _small,
          ),
      ]),
      _panel([
        const Text('Lebensmittel', style: _strong),
        const SizedBox(height: 6),
        Text(
          '${_fmt(p.kcal)} kcal vorhanden · ${_fmt(math.max<num>(0, p.kcalTarget - p.kcal))} kcal fehlen',
        ),
        Text('${_fmt(plannedKcal)} kcal geplant', style: _small),
        if (p.unknown > 0 || p.missingData('Essen') > 0)
          const Text(
            'Die Angaben zum Bedarf oder Bestand sind unvollständig.',
            style: TextStyle(color: _rust),
          ),
      ]),
      for (final h in p.sources) _shoppingHouse(h),
      if (p.sources.isEmpty)
        const Text(
          'Kein Haushalt bringt Vorräte mit. Passe die Auswahl im Plan an.',
        ),
      _button(
        'Meine Einkaufsliste',
        Icons.shopping_basket_outlined,
        () => _pantry('shop'),
      ),
      const SizedBox(height: 10),
      _button(
        'Vorrat aktualisieren',
        Icons.inventory_2_outlined,
        () => _pantry('stock'),
      ),
      const SizedBox(height: 10),
      const Text(
        'Eigene Einkaufszeilen bleiben privat. Für gemeinsame Zusagen verwendet die Artikel aus dem Katalog.',
        style: _small,
      ),
    ];
  }

  Widget _shoppingHouse(_House h) {
    final ids = familyProducts.keys.where(
      (id) => h.amount(id, pending: true) > 0,
    );
    return _panel([
      Text(h.display, style: _strong),
      Text(
        h.state,
        style: _small.copyWith(
          color: h.summary != null && h.old ? _rust : _muted,
        ),
      ),
      const SizedBox(height: 8),
      if (ids.isEmpty && h.summary != null)
        const Text('Keine sichtbaren Einkaufszusagen.'),
      for (final id in ids)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            id == 'water'
                ? 'Trinkwasser · ${_fmt(h.amount(id, pending: true) * 1.5)} l geplant'
                : _pack(id, h.amount(id, pending: true)),
          ),
        ),
      if (!h.mine && h.summary != null)
        Text(
          'Geteilte Bereiche · ${h.categories.isEmpty ? 'Keine' : h.categories.join(', ')}',
          style: _small,
        ),
    ]);
  }

  List<Widget> _householdPage(_Plan p) {
    final invites = _rows(p.group['invites']);
    return [
      _title('${_households(p.houses.length)} im Verbund'),
      if (p.owner) ...[
        _button(
          'Haushalt einladen',
          Icons.person_add_alt_outlined,
          busy || p.houses.length + invites.length >= 12
              ? null
              : () => _invite(p),
          primary: true,
        ),
        const SizedBox(height: 10),
        if (p.houses.length + invites.length >= 12)
          const Text(
            'Alle zwölf Plätze sind belegt oder für Einladungen reserviert.',
            style: _small,
          ),
        for (final v in invites)
          _panel([
            Text(
              'Offene Einladung · bis ${_date(v['expires'])} Uhr',
              style: _small,
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => _destructive(
                      p,
                      'familyRevoke',
                      'Einladung widerrufen?',
                      'Dieser Code wird ungültig.',
                      'Widerrufen',
                      {'inviteId': v['id']},
                    ),
              child: const Text('Code widerrufen'),
            ),
          ]),
      ],
      if (p.local)
        _note(
          'Hier erscheinen bestätigte QR-Kontakte. Die Personenauswahl im Plan ändert keine Freigaben. Gleiche Haushalte mit mehreren Handys bitte nur einmal einplanen.',
        ),
      for (final h in p.houses) _house(p, h),
      if (!p.local)
        _button(
          p.owner ? 'Gruppe auflösen' : 'Gruppe verlassen',
          Icons.exit_to_app,
          busy
              ? null
              : () => _destructive(
                  p,
                  p.owner ? 'familyDelete' : 'familyLeave',
                  p.owner ? 'Gruppe auflösen?' : 'Gruppe verlassen?',
                  p.owner
                      ? '„${p.group['name']}“ wird für alle aufgelöst. Die einzelnen Vorräte bleiben erhalten. Bereits übermittelte Angaben können auf anderen Handys verbleiben.'
                      : 'Du verlässt „${p.group['name']}“. Dein eigener Vorrat bleibt erhalten. Bereits übermittelte Angaben können auf anderen Handys verbleiben.',
                  p.owner ? 'Auflösen' : 'Verlassen',
                ),
        ),
    ];
  }

  Future<void> _destructive(
    _Plan p,
    String action,
    String title,
    String body,
    String button, [
    _Map fields = const {},
  ]) async {
    if (await _confirm(title, body, button) && _same(p)) {
      await _task(() => c.run(action, {'id': p.group['id'], ...fields}));
    }
  }

  Widget _house(_Plan p, _House h) {
    final peers = c.peers;
    final linked = h.raw['peerId'];
    final name = peers.where((e) => e.id == linked).firstOrNull?.name;
    return _panel([
      Row(
        children: [
          Expanded(child: Text(h.display, style: _strong)),
          if (h.mine)
            IconButton(
              tooltip: 'Haushalt umbenennen',
              onPressed: busy ? null : () => _rename(p, h),
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      if (h.raw['owner'] == true && !p.local)
        const Text('Gruppenleitung', style: _small),
      Text(
        '${p.role(h)}${p.count(h) != null ? ' · ${_people(p.count(h)!)}' : ' · Personen offen'}',
        style: _small,
      ),
      Text(
        h.state,
        style: _small.copyWith(
          color: h.summary != null && h.old ? _rust : _muted,
        ),
      ),
      const Divider(height: 22),
      Text(
        'Wasser · ${h.water == null ? _hidden(h, 'Wasser') : '${_fmt(h.water!)} l vorhanden'}',
      ),
      if (h.water != null)
        Text(
          '${_fmt(h.amount('water', pending: true) * 1.5)} l auf der Einkaufsliste',
          style: _small,
        ),
      const SizedBox(height: 6),
      Text(
        'Essen · ${h.kcal == null ? _hidden(h, 'Essen') : '${_fmt(h.kcal!)} kcal'}',
      ),
      if (h.summary != null)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 10),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: const Text('Artikel & Mengen'),
          children: [
            for (final category in shareCategories) ...[
              Text(category, style: _strong),
              if (!h.has(category))
                Text(_hidden(h, category), style: _small)
              else if (!familyProducts.keys.any(
                (id) => familyCategories[id] == category && h.amount(id) > 0,
              ))
                const Text('Kein Katalogbestand', style: _small)
              else
                for (final id in familyProducts.keys)
                  if (familyCategories[id] == category && h.amount(id) > 0)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(_pack(id, h.amount(id)), style: _small),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _breakdown(p, category, product: id),
                    ),
              const SizedBox(height: 8),
            ],
            if (h.custom.isNotEmpty) ...[
              const Text('Eigene Artikel', style: _strong),
              for (final item in h.custom)
                Text(
                  '${item['name']} · ${_fmt(item['qty'])} ${item['unit']}',
                  style: _small,
                ),
            ],
          ],
        ),
      if (h.mine)
        TextButton(
          onPressed: () => _pantry('stock'),
          child: const Text('Meinen Vorrat öffnen'),
        ),
      if (!h.mine && !p.local && (peers.isNotEmpty || linked != null)) ...[
        if (linked != null)
          Text(
            'Funkkontakt · ${name ?? 'Nicht mehr verfügbar'}',
            style: _small,
          ),
        TextButton(
          onPressed: busy ? null : () => _link(p, h),
          child: Text(
            linked != null ? 'Funkzuordnung lösen' : 'Funkkontakt zuordnen',
          ),
        ),
      ],
      if (!h.mine && p.owner)
        TextButton(
          onPressed: busy
              ? null
              : () => _destructive(
                  p,
                  'familyRemove',
                  'Haushalt entfernen?',
                  '„${h.name}“ verliert den Gruppenzugang. Die privaten Vorräte bleiben erhalten. Bereits übermittelte Angaben können auf anderen Handys verbleiben.',
                  'Entfernen',
                  {'memberId': h.id},
                ),
          child: const Text(
            'Haushalt entfernen',
            style: TextStyle(color: _rust),
          ),
        ),
    ]);
  }

  Future<void> _rename(_Plan p, _House h) async {
    var label = h.name;
    final result = await _sheet<String>(
      'Haushalt umbenennen',
      (ctx, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            initialValue: label,
            maxLength: 40,
            decoration: const InputDecoration(
              labelText: 'Name meines Haushalts',
            ),
            onChanged: (v) => update(() => label = v.trim()),
          ),
          FilledButton(
            onPressed: label.isEmpty || label == h.name
                ? null
                : () => Navigator.pop(ctx, label),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    if (!_same(p) || result == null) return;
    if (p.local) {
      await _task(() => c.labelLocal(result));
    } else {
      await _task(
        () => c.run('familyLabel', {'id': p.group['id'], 'label': result}),
      );
    }
  }

  Future<void> _link(_Plan p, _House h) async {
    if (h.raw['peerId'] != null) {
      if (await _confirm(
            'Zuordnung lösen?',
            'Der Funkkontakt wird nicht mehr als „${h.name}“ in dieser Gruppe berücksichtigt. Prüfe getrennt die Freigaben unter „Vor Ort“.',
            'Zuordnung lösen',
          ) &&
          _same(p)) {
        await _task(() => c.link(h.id, null));
      }
      return;
    }
    final used = p.houses.map((v) => v.raw['peerId']).toSet();
    final selected = await _sheet<String>(
      'Bestätigten Kontakt wählen',
      (ctx, _) => Column(
        children: [
          for (final contact in c.peers)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(contact.name),
              subtitle: Text(
                used.contains(contact.id)
                    ? 'Bereits zugeordnet'
                    : contact.fingerprint,
              ),
              enabled: !used.contains(contact.id),
              onTap: () => Navigator.pop(ctx, contact.id),
            ),
        ],
      ),
    );
    if (!_same(p) || selected == null) return;
    final peer = c.peers.where((v) => v.id == selected).firstOrNull;
    if (peer == null) return;
    final confirm = await _confirm(
      'Dieselbe Person?',
      'Bestätige, dass „${h.name}“ und der Funkkontakt „${peer.name}“ denselben Haushalt vertreten. Dann können dieselben freigegebenen Kategorien auch offline in beide Richtungen übertragen werden. Der Haushalt zählt nur einmal.',
      'Identität bestätigen',
    );
    if (confirm && _same(p)) await _task(() => c.link(h.id, selected));
  }

  List<Widget> _sharing(_Plan p) => [
    _title('Mein Haushalt teilt'),
    _note(
      p.local
          ? 'Du entscheidest für jeden bestätigten Funkkontakt einzeln. Eine Änderung erreicht das andere Handy erst, wenn es wieder eine Verbindung gibt.'
          : 'Die Auswahl gilt für alle aktuellen und später beitretenden Haushalte in „${p.group['name']}“. Andere Gruppen haben eigene Freigaben.',
    ),
    if (p.local && p.houses.length <= 1)
      const Text(
        'Noch keine bestätigten Kontakte. Verbinde die Handys im Dorfmodus über die gegenseitige QR-Bestätigung.',
      ),
    for (final h in p.houses)
      if (p.local ? !h.mine : h.mine) _shareCard(p, h),
    const Text(
      'Geteilt werden Mengen und Einkaufszusagen aus den gewählten Katalogbereichen, dazu Personenzahl, Planungsdauer und Stand. Einzelne eigene Artikel kannst du zusätzlich auswählen. Gesundheitsartikel, gekühlte und abgelaufene Vorräte bleiben außen vor.',
      style: _small,
    ),
    const SizedBox(height: 10),
    const Text(
      'Ein Widerruf stoppt die Freigabe. Bereits empfangene Angaben können auf anderen Geräten erhalten bleiben.',
      style: _small,
    ),
  ];

  Widget _shareCard(_Plan p, _House h) {
    final categories = p.local ? _strings(h.raw['toPeer']) : h.categories;
    final custom = _strings(h.raw[p.local ? 'toPeerCustom' : 'customIds']);
    final active = categories.isNotEmpty || custom.isNotEmpty;
    final target = p.local ? h.name : p.group['name'] as String;
    return _panel([
      Text(target, style: _strong),
      if (p.local)
        Text(
          c.peers.where((v) => v.id == h.id).firstOrNull?.fingerprint ?? '',
          style: _small,
        ),
      const SizedBox(height: 8),
      Text(
        active
            ? [
                ...categories,
                if (custom.isNotEmpty) 'Eigene Artikel (${custom.length})',
              ].join(' · ')
            : 'Keine Freigabe',
        style: TextStyle(color: active ? _green : _muted),
      ),
      const SizedBox(height: 10),
      _button(
        active ? 'Freigabe ändern' : 'Freigabe auswählen',
        Icons.tune,
        busy ? null : () => _editShare(p, h, categories, custom, target),
      ),
      if (active)
        TextButton(
          onPressed: busy
              ? null
              : () async {
                  if (await _confirm(
                        'Freigabe beenden?',
                        '„$target“ soll keine weiteren Vorratsangaben über diesen Weg erhalten.',
                        'Freigabe beenden',
                      ) &&
                      _same(p)) {
                    await _share(p, h, [], [], c.pantryVersion);
                  }
                },
          child: const Text('Freigabe beenden', style: TextStyle(color: _rust)),
        ),
    ]);
  }

  Future<void> _editShare(
    _Plan p,
    _House h,
    List<String> categories,
    List<String> custom,
    String target,
  ) async {
    final version = c.pantryVersion;
    final items = List<_Map>.of(c.customItems);
    final selected = categories.toSet();
    final ids = custom.where((id) => items.any((v) => v['id'] == id)).toSet();
    final yes = await _sheet<bool>(
      'Freigabe für $target',
      (ctx, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            p.local
                ? 'Nur dieser Funkkontakt erhält die ausgewählten Angaben.'
                : 'Alle Haushalte dieser Gruppe sehen die Auswahl, auch bei späterem Beitritt.',
            style: _small,
          ),
          const SizedBox(height: 14),
          const Text('Katalog & Einkauf', style: _strong),
          for (final category in shareCategories)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(category),
              value: selected.contains(category),
              onChanged: (on) => update(() {
                if (on == true) {
                  selected.add(category);
                } else {
                  selected.remove(category);
                }
              }),
            ),
          const Divider(),
          const Text('Einzelne eigene Artikel', style: _strong),
          const Text(
            'Nur angekreuzte Artikel werden mit Name, Einheit und Menge geteilt. Bei Wasser und Essen fließen ihre Werte nur mit passender Kategorienfreigabe in die Summen ein.',
            style: _small,
          ),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('Keine geeigneten eigenen Artikel im Regal.'),
            ),
          if (items.length > 32)
            Text('${ids.length} von 32 ausgewählt', style: _small),
          for (final item in items)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(item['name']),
              subtitle: Text('${_fmt(item['qty'])} ${item['unit']}'),
              value: ids.contains(item['id']),
              onChanged: ids.length >= 32 && !ids.contains(item['id'])
                  ? null
                  : (on) => update(() {
                      if (on == true) {
                        ids.add(item['id']);
                      } else {
                        ids.remove(item['id']);
                      }
                    }),
            ),
          const SizedBox(height: 8),
          if (selected.isNotEmpty || ids.isNotEmpty)
            const Text(
              'Auch Personenzahl, Planungsdauer und Stand werden sichtbar.',
              style: _small,
            ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              selected.isEmpty && ids.isEmpty
                  ? 'Nichts freigeben'
                  : 'Freigabe speichern',
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Abbrechen'),
          ),
        ],
      ),
    );
    if (yes == true && _same(p)) {
      final current = {for (final item in c.customItems) item['id']: item};
      // Local edits can change a private row before a new server version
      // exists. Require consent again if the item behind an ID has changed.
      final changed = items.where((item) => ids.contains(item['id'])).any((
        item,
      ) {
        final latest = current[item['id']];
        return latest == null ||
            latest['name'] != item['name'] ||
            latest['unit'] != item['unit'] ||
            latest['qty'] != item['qty'];
      });
      if ((version != c.pantryVersion || changed) && ids.isNotEmpty) {
        toast('Der Vorrat hat sich geändert. Prüfe deine Auswahl erneut.');
        return;
      }
      await _share(p, h, selected.toList(), ids.toList(), version);
    }
  }

  Future<void> _share(
    _Plan p,
    _House h,
    List<String> categories,
    List<String> custom,
    int version,
  ) async {
    if (p.local) {
      await _task(
        () => c.shareLocal(h.id, categories, customIds: custom),
        done: 'Freigabe für ${h.name} gespeichert.',
      );
    } else {
      await _task(
        () => c.run('familyShare', {
          'id': p.group['id'],
          'categories': categories,
          'customIds': custom,
          if (custom.isNotEmpty) 'pantryVersion': version,
        }),
        done: 'Gruppenfreigabe gespeichert.',
      );
    }
  }
}
