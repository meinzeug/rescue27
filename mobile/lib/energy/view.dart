import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../preparedness/pantry.dart';
import 'data.dart';
import 'feed.dart';

const _pine = Color(0xff133f33),
    _ink = Color(0xff20372e),
    _muted = Color(0xff50665e),
    _line = Color(0xffdce6dd),
    _mint = Color(0xffe6f1e8),
    _rust = Color(0xff873411),
    _peach = Color(0xffffefdc);
const _small = TextStyle(fontSize: 13, height: 1.45, color: _muted);
const _bold = TextStyle(fontWeight: FontWeight.w800, color: _pine);
const _gap = SizedBox(height: 8);
const _radius = BorderRadius.all(Radius.circular(18));

String _time(DateTime stamp) {
  final date = stamp.toLocal();
  String n(int i) => i.toString().padLeft(2, '0');
  return '${n(date.day)}.${n(date.month)}.${date.year} · ${n(date.hour)}:${n(date.minute)} Uhr';
}

IconData _icon(EnergyKind kind) => switch (kind) {
  EnergyKind.power => Icons.bolt_rounded,
  EnergyKind.storage => Icons.data_usage_outlined,
  EnergyKind.gas => Icons.local_fire_department_outlined,
  EnergyKind.news => Icons.newspaper_outlined,
};

Future<void> showEnergy(
  BuildContext context, {
  String? profile,
  String? tab,
  EnergyFeed? feed,
}) async {
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => EnergyPage(profile: profile, initialTab: tab, feed: feed),
    ),
  );
}

class EnergyLink extends StatelessWidget {
  const EnergyLink({super.key, this.profile});
  final String? profile;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: _radius,
      side: BorderSide(color: _line),
    ),
    child: InkWell(
      borderRadius: _radius,
      onTap: () => showEnergy(context, profile: profile),
      child: const Padding(
        padding: EdgeInsets.fromLTRB(13, 10, 12, 10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 19,
              backgroundColor: _peach,
              child: Icon(Icons.bolt_rounded, color: _rust, size: 25),
            ),
            SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Energielage', style: _bold),
                  Text('Strom, Gas und Speicher', style: _small),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: _muted),
          ],
        ),
      ),
    ),
  );
}

class EnergyPage extends StatefulWidget {
  const EnergyPage({super.key, this.feed, this.profile, this.initialTab});
  final String? profile;
  final EnergyFeed? feed;
  final String? initialTab;

  @override
  State<EnergyPage> createState() => _EnergyPageState();
}

class _EnergyPageState extends State<EnergyPage> {
  late final _feed = widget.feed ?? EnergyFeed.shared;
  final _query = TextEditingController();
  final _scroll = ScrollController();
  void _focusArea(String area) {
    setState(() {
      _query.text = area;
      _filter = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  final _expanded = <String>{};
  late EnergyKind? _filter = EnergyKind.values
      .where((kind) => kind.name == widget.initialTab)
      .firstOrNull;
  bool _top = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final top = ModalRoute.isCurrentOf(context) ?? true;
    if (_top == top) return;
    _top = top;
    if (top) {
      _feed.start();
    } else {
      _feed.stop();
    }
  }

  @override
  void dispose() {
    if (_top) _feed.stop();
    _scroll.dispose();
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _feed,
    builder: (context, _) => _content(context),
  );

  Widget _content(BuildContext context) {
    final report = _feed.report;
    final rowsBySource = <EnergySource, List<EnergyRow>>{};
    final search = _query.text.trim();
    final exactCode =
        search.length == 2 &&
        (report?.sources.any(
              (s) => s.rows.any((r) => r.code == search.toUpperCase()),
            ) ??
            false);
    for (final source in report?.sources ?? const <EnergySource>[]) {
      if (_filter != null && source.kind != _filter) continue;
      final rows = source.rows
          .where(
            (row) => exactCode
                ? row.code == search.toUpperCase()
                : row.matches(search),
          )
          .toList();
      if (search.isEmpty || rows.isNotEmpty) rowsBySource[source] = rows;
    }
    final outdated = _feed.outdated;
    final failed = _feed.error != null;
    final older = outdated || failed || _feed.cacheOnly;
    return Scaffold(
      backgroundColor: const Color(0xfff7f8f3),
      appBar: AppBar(
        title: const FittedBox(child: Text('Energielage')),
        actions: [
          IconButton(
            tooltip: 'Aktualisieren',
            onPressed: _feed.busy ? null : _feed.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: _feed.busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: RefreshIndicator(
              onRefresh: _feed.refresh,
              child: ListView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  _status(report, outdated),
                  const SizedBox(height: 12),
                  const Text(
                    'Fehlende Meldungen schließen einen Ausfall nicht aus. Die Quellen decken unterschiedliche Regionen und Zeiträume ab.',
                    style: _small,
                  ),
                  if (widget.profile != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: const Icon(Icons.checklist_rounded),
                        label: const Text(
                          'Vorsorge mit der BBK-Checkliste prüfen',
                        ),
                        onPressed: () =>
                            showPantry(context, widget.profile!, page: 'bbk'),
                      ),
                    ),
                  if (report != null && report.sources.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: _query,
                      onChanged: (_) => setState(() {}),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        labelText: 'Land, Ländercode oder Meldung',
                        hintText: 'Deutschland, DE, EU …',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _query.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Suche löschen',
                                onPressed: () => setState(_query.clear),
                                icon: const Icon(Icons.close),
                              ),
                        filled: true,
                        fillColor: Colors.white,
                        border: const OutlineInputBorder(borderRadius: _radius),
                      ),
                    ),
                    _gap,
                    Wrap(
                      spacing: 7,
                      children: [
                        for (final kind in [null, ...EnergyKind.values])
                          ChoiceChip(
                            selected: _filter == kind,
                            label: Text(kind?.title ?? 'Alle'),
                            onSelected: (_) => setState(() => _filter = kind),
                            selectedColor: _mint,
                          ),
                      ],
                    ),
                    if (rowsBySource.isEmpty) ...[
                      const SizedBox(height: 18),
                      const Text(
                        'Keine passenden Daten für diese Auswahl.',
                        style: _bold,
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _filter = null;
                          _query.clear();
                        }),
                        child: const Text('Alle Quellen zeigen'),
                      ),
                    ],
                    for (final entry in rowsBySource.entries)
                      _SourceCard(
                        source: entry.key,
                        focusArea: _focusArea,
                        rows: entry.value,
                        older: older,
                        expanded:
                            search.isNotEmpty ||
                            _expanded.contains(entry.key.id),
                        canToggle: search.isEmpty,
                        toggle: () => setState(() {
                          if (!_expanded.add(entry.key.id)) {
                            _expanded.remove(entry.key.id);
                          }
                        }),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _status(EnergyReport? report, bool outdated) {
    final warning =
        _feed.error != null || _feed.cacheOnly || (report != null && outdated);
    final checked = report?.checkedAt;
    final heading = report == null
        ? (_feed.busy ? 'Energiedaten werden geladen' : 'Keine Daten verfügbar')
        : checked == null
        ? 'Noch keine Serverprüfung'
        : outdated
        ? 'Veralteter Stand'
        : _feed.error != null || _feed.cacheOnly
        ? 'Letzter verfügbarer Stand'
        : 'Öffentliche Energiedaten';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: warning ? _peach : _mint,
        borderRadius: _radius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                warning ? Icons.history : Icons.bolt_rounded,
                color: warning ? _rust : _pine,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  heading,
                  style: _bold.copyWith(
                    fontSize: 17,
                    color: warning ? _rust : _pine,
                  ),
                ),
              ),
            ],
          ),
          _gap,
          if (_feed.error != null)
            Text(
              _feed.error!,
              style: const TextStyle(color: _rust, height: 1.4),
            ),
          if (report == null && !_feed.busy)
            const Text(
              'Für den ersten Abruf brauchst du Internet.',
              style: _small,
            ),
          if (checked != null)
            Text('Serverprüfung · ${_time(checked)}', style: _small),
          if (_feed.savedAt != null)
            Text('Lokal gespeichert · ${_time(_feed.savedAt!)}', style: _small),
          if (_feed.storageError)
            const Text(
              'Lokaler Speicher nicht verfügbar. Der letzte Stand ist offline möglicherweise nicht abrufbar.',
              style: TextStyle(color: _rust),
            ),
          const Text(
            'Automatischer Abruf alle 2 Minuten im Vordergrund.',
            style: _small,
          ),
          if (_feed.error != null && !_feed.busy)
            TextButton.icon(
              onPressed: _feed.refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Erneut versuchen'),
            ),
        ],
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.source,
    required this.focusArea,
    required this.rows,
    required this.older,
    required this.expanded,
    required this.canToggle,
    required this.toggle,
  });
  final EnergySource source;
  final ValueChanged<String> focusArea;
  final List<EnergyRow> rows;
  final bool older, expanded, canToggle;
  final VoidCallback toggle;

  @override
  Widget build(BuildContext context) {
    final last = source.lastSuccess;
    final flag = older || source.stale;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 8),
      decoration: BoxDecoration(
        borderRadius: _radius,
        color: Colors.white,
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_icon(source.kind), size: 19, color: _pine),
              const SizedBox(width: 6),
              Expanded(child: Text(source.kind.title, style: _bold)),
            ],
          ),
          const SizedBox(height: 4),
          Text(source.name, style: _bold.copyWith(fontSize: 17)),
          const SizedBox(height: 4),
          if (flag)
            Text(
              last == null
                  ? 'Noch kein erfolgreicher Abruf'
                  : source.stale
                  ? 'Quelle veraltet oder nicht erreichbar'
                  : 'Älterer Abruf',
              style: const TextStyle(color: _rust, fontWeight: FontWeight.w700),
            ),
          if (last != null)
            Text('Quelle abgerufen · ${_time(last)}', style: _small),
          if (source.coverage.isNotEmpty) ...[
            _gap,
            Text(source.coverage, style: _small),
          ],
          if (source.url != null) _ExternalLink(source.url!, 'Quelle öffnen'),
          if (rows.isEmpty) ...[
            const Divider(color: _line),
            const Text('Keine Einträge übermittelt.', style: _small),
            _gap,
          ],
          for (final row in expanded ? rows : rows.take(3)) _row(context, row),
          if (canToggle && rows.length > 3)
            TextButton.icon(
              onPressed: toggle,
              label: Text(
                expanded ? 'Weniger anzeigen' : 'Alle ${rows.length} Einträge',
              ),
              icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
            ),
        ],
      ),
    );
  }

  Future<void> _details(
    BuildContext context,
    EnergyRow row,
    String? number,
  ) async {
    final area = row.code.isNotEmpty ? row.code : row.country;
    final country = row.country.isNotEmpty ? row.country : area;
    final target = row.url ?? source.url;
    final choice = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [
                  source.kind.title,
                  country,
                ].where((s) => s.isNotEmpty).join(' · '),
                style: _bold,
              ),
              _gap,
              Text(
                number ?? (row.title.isEmpty ? source.name : row.title),
                style: _bold.copyWith(fontSize: 22),
              ),
              if (number != null && row.title.isNotEmpty && row.title != number)
                Text(row.title),
              if (row.detail.isNotEmpty) ...[_gap, Text(row.detail)],
              if (row.date != null)
                Text('Datenstand · ${row.date}', style: _small),
              if (older || source.stale)
                const Text(
                  'Letzter verfügbarer Stand. Angaben können veraltet sein.',
                  style: TextStyle(color: _rust),
                ),
              const Divider(height: 28),
              Text(source.name, style: _bold),
              if (source.lastSuccess != null)
                Text(
                  'Quelle abgerufen · ${_time(source.lastSuccess!)}',
                  style: _small,
                ),
              if (source.coverage.isNotEmpty)
                Text(source.coverage, style: _small),
              if (target != null)
                _ExternalLink(
                  target,
                  row.url == null ? 'Quelle öffnen' : 'Zum Eintrag',
                ),
              if (area.isNotEmpty) ...[
                _gap,
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.filter_list),
                  label: Text('Alle Energiedaten für $country'),
                ),
              ],
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Zurück zur Liste'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == true && context.mounted) focusArea(area);
  }

  Widget _row(BuildContext context, EnergyRow row) {
    final count = row.count;
    final percent = row.percent;
    final String? number;
    if (source.kind == EnergyKind.power && source.id != 'mowas') {
      number = count == null
          ? 'Anzahl der Meldungen unbekannt'
          : '$count ${count == 1 ? 'Störungsmeldung' : 'Störungsmeldungen'}';
    } else if (percent != null) {
      number = '${percent.toString().replaceAll('.', ',')} %';
    } else {
      number = null;
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _details(context, row, number),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(color: _line, height: 18),
              if (row.country.isNotEmpty || row.code.isNotEmpty)
                Text(
                  [
                    row.country,
                    row.code,
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: _bold,
                ),
              if (number != null) ...[
                const SizedBox(height: 3),
                Text(
                  number,
                  style: _bold.copyWith(
                    color: (count ?? 0) > 0 ? _rust : _ink,
                    fontSize: count == null && percent == null ? 14 : 18,
                  ),
                ),
              ],
              if (row.title.isNotEmpty &&
                  row.title != number &&
                  (source.id != 'grid' || count == null))
                Text(
                  row.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              if (row.detail.isNotEmpty)
                Text(
                  row.detail,
                  style: _small,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              if (row.date != null)
                Text('Datenstand · ${row.date}', style: _small),
              const SizedBox(height: 6),
              const Row(
                children: [
                  Expanded(child: Text('Details und Quelle', style: _bold)),
                  Icon(Icons.chevron_right, color: _pine),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExternalLink extends StatelessWidget {
  const _ExternalLink(this.url, this.label);
  final Uri url;
  final String label;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: TextButton.styleFrom(
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.zero,
    ),
    onPressed: () async {
      try {
        if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Keep the offline reading available when opening a browser fails.
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Link konnte nicht geöffnet werden.')),
        );
      }
    },
    icon: const Icon(Icons.open_in_new, size: 17),
    label: Text(label),
  );
}
