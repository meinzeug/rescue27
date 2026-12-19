import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../cloud.dart' show vault;
import '../energy/view.dart' show EnergyLink;
import 'knowledge.dart';
import 'pantry.dart';

const _pine = Color(0xff143e32),
    _mint = Color(0xffe2efe6),
    _rust = Color(0xff8d3915),
    _cream = Color(0xffffebd5),
    _line = Color(0xffdce6dd);
const _small = TextStyle(color: Color(0xff50665e), fontSize: 13, height: 1.45);
const _title = TextStyle(
  fontSize: 19,
  letterSpacing: -.35,
  fontWeight: FontWeight.w800,
  color: _pine,
);
typedef _Shelf = ({
  String name,
  String area,
  String kind,
  IconData icon,
  String hint,
});

const _shelves = <_Shelf>[
  (
    name: 'Wohnung & Alltag',
    area: 'wohnung',
    kind: 'basics',
    icon: Icons.apartment_outlined,
    hint: 'Trinkwasser, Vorräte und Familie',
  ),
  (
    name: 'Haus & Umgebung',
    area: 'haus',
    kind: 'basics',
    icon: Icons.home_outlined,
    hint: 'Brandschutz, Starkregen und Nachbarschaft',
  ),
  (
    name: 'Draußen & Wildnis',
    area: 'wildnis',
    kind: 'basics',
    icon: Icons.terrain_outlined,
    hint: 'Verirrt, Kälte und Wetterschutz',
  ),
  (
    name: 'Vorsorge & Übungen',
    area: 'haus',
    kind: 'practice',
    icon: Icons.checklist_rounded,
    hint: 'Absprachen, Packproben und Warnmeldungen',
  ),
  (
    name: 'Touren & Orientierung',
    area: 'wildnis',
    kind: 'practice',
    icon: Icons.explore_outlined,
    hint: 'Offline-Navigation, Wetterfenster und Umkehrzeit',
  ),
  (
    name: 'Vorratsküche',
    area: 'wohnung',
    kind: 'meals',
    icon: Icons.soup_kitchen_outlined,
    hint: 'Einfache Mahlzeiten aus dem Vorrat',
  ),
];

/// A single, cached plate serves nine pictures. Only the matching cell is
/// visible. Instructions and warnings remain readable if decoding fails.
class FieldArt extends StatelessWidget {
  const FieldArt(this.name, {super.key, this.size = 62});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final i = illustrations.indexOf(name);
    if (i < 0) return Icon(Icons.menu_book_outlined, size: size * .65);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: OverflowBox(
            minWidth: 3 * size,
            maxWidth: 3 * size,
            minHeight: 3 * size,
            maxHeight: 3 * size,
            alignment: Alignment(i % 3 - 1.0, (i % 9) ~/ 3 - 1.0),
            child: Image.asset(
              'assets/fieldart/tafel${i ~/ 9 + 1}.webp',
              fit: BoxFit.fill,
              cacheWidth: 900,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, _, _) => const ColoredBox(color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showHandbook(
  BuildContext context,
  String profile, {
  String destination = 'home',
}) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => HandbookScreen(profile: profile, destination: destination),
  ),
);

class PreparednessLinks extends StatelessWidget {
  const PreparednessLinks(this.profile, {super.key});
  final String profile;
  @override
  Widget build(BuildContext context) {
    Widget button(String text, String image, VoidCallback onTap) => Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: _line),
        borderRadius: BorderRadius.circular(17),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 9, 7, 9),
          child: Row(
            children: [
              FieldArt(image, size: 42),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: _pine,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final stock = button('Vorräte', 'can', () => showPantry(context, profile));
    final book = button(
      'Handbuch',
      'book',
      () => showHandbook(context, profile),
    );
    return Column(
      children: [
        LayoutBuilder(
          builder: (_, box) =>
              box.maxWidth < 300 ||
                  MediaQuery.textScalerOf(context).scale(14) > 17
              ? Column(children: [stock, const SizedBox(height: 8), book])
              : Row(
                  children: [
                    Expanded(child: stock),
                    const SizedBox(width: 9),
                    Expanded(child: book),
                  ],
                ),
        ),
        const SizedBox(height: 9),
        EnergyLink(profile: profile),
      ],
    );
  }
}

class HandbookScreen extends StatefulWidget {
  const HandbookScreen({
    super.key,
    required this.profile,
    this.destination = 'home',
  });
  final String profile, destination;
  static String bookmarkKey(String profile) => 'r27.bookmarks.1.$profile';
  static Future<void> erase(String profile) =>
      vault.delete(key: bookmarkKey(profile));
  @override
  State<HandbookScreen> createState() => _HandbookScreenState();
}

/// A search can open another handbook above an existing article. All open
/// views of this profile share marks until the last view is closed.
class _Marks extends ChangeNotifier {
  static final _open = <String, _Marks>{};
  static _Marks acquire(String key) {
    final marks = _open.putIfAbsent(key, () => _Marks(key));
    marks.readers++;
    return marks;
  }

  _Marks(this.key);
  final String key;
  int readers = 0;
  bool writing = false;
  final saved = <String>{};
  late final Future<void> ready = _read();

  Future<void> _read() async {
    final raw = await vault.read(key: key);
    if (raw != null) {
      saved.addAll((jsonDecode(raw) as List).whereType<String>());
    }
    if (readers > 0) notifyListeners();
  }

  Future<void> toggle(String id) async {
    if (writing) return;
    writing = true;
    try {
      await ready;
      final next = Set.of(saved);
      if (!next.remove(id)) next.add(id);
      await vault.write(key: key, value: jsonEncode(next.toList()));
      saved
        ..clear()
        ..addAll(next);
      if (readers > 0) notifyListeners();
    } finally {
      writing = false;
      if (readers == 0) _close();
    }
  }

  void release() {
    if (--readers == 0 && !writing) _close();
  }

  void _close() {
    _open.remove(key);
    dispose();
  }
}

class _HandbookScreenState extends State<HandbookScreen> {
  final search = TextEditingController();
  late Future<GuideLibrary> data = GuideLibrary.load();
  late final marks = _Marks.acquire(key);
  Set<String> get saved => marks.saved;
  void _changed() => setState(() {});
  String? area, topic, collection;
  int resultLimit = 24;
  bool bookmarks = false, emergencies = false;
  bool get browsing =>
      collection != null ||
      area != null ||
      bookmarks ||
      emergencies ||
      search.text.trim().isNotEmpty;
  String get key => HandbookScreen.bookmarkKey(widget.profile);

  @override
  void initState() {
    super.initState();
    marks.addListener(_changed);
    unawaited(_restore());
    final dest = widget.destination;
    if (areaLabels.containsKey(dest)) area = dest;
    if (collectionLabels.containsKey(dest)) {
      collection = dest;
    }
    emergencies = dest == 'urgent';
    bookmarks = dest == 'saved';
    if (dest.startsWith('find:')) search.text = dest.substring(5);
    if (dest.startsWith('entry:')) unawaited(_openCard(dest.substring(6)));
  }

  Future<void> _openCard(String id) async {
    GuideLibrary lib;
    try {
      lib = await data;
    } catch (_) {
      return;
    }
    final card = lib.cards.where((c) => c.id == id).firstOrNull;
    if (card == null || !mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    detail(card, lib);
  }

  Future<void> _restore() async {
    try {
      await marks.ready;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Merkliste nicht verfügbar. Das Handbuch ist offline lesbar.',
            ),
          ),
        );
      }
    }
  }

  Future<void> toggle(String id) async {
    try {
      await marks.toggle(id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Die Merkliste konnte nicht gespeichert werden.'),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    marks
      ..removeListener(_changed)
      ..release();
    search.dispose();
    super.dispose();
  }

  void reset({
    String? group,
    String text = '',
    bool marks = false,
    bool urgent = false,
    String? section,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      area = group;
      collection = section;
      topic = null;
      resultLimit = 24;
      bookmarks = marks;
      emergencies = urgent;
      search.text = text;
    });
  }

  void detail(GuideCard card, GuideLibrary library) {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ListenableBuilder(
          listenable: marks,
          builder: (_, _) => _Detail(
            card: card,
            related: library.cards
                .where(
                  (other) =>
                      other.id != card.id &&
                      other.topic == card.topic &&
                      other.area == card.area,
                )
                .take(3)
                .toList(),
            open: (other) => detail(other, library),
            profile: widget.profile,
            isMarked: () => saved.contains(card.id),
            toggle: () => toggle(card.id),
          ),
        ),
      ),
    );
  }

  void _backWithinHandbook() {
    if (topic != null ||
        search.text.trim().isNotEmpty &&
            (area != null || collection != null || emergencies || bookmarks)) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        topic = null;
        search.clear();
        resultLimit = 24;
      });
    } else {
      reset();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !browsing,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && browsing) _backWithinHandbook();
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text(
          'Handbuch',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'Merkliste',
            onPressed: () => reset(marks: !bookmarks),
            icon: Badge.count(
              isLabelVisible: saved.isNotEmpty,
              count: saved.length,
              backgroundColor: _rust,
              child: Icon(bookmarks ? Icons.bookmark : Icons.bookmark_border),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 730),
            child: FutureBuilder<GuideLibrary>(
              future: data,
              builder: (ctx, snap) {
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Das lokale Handbuch konnte nicht gelesen werden.',
                          ),
                          FilledButton(
                            onPressed: () =>
                                setState(() => data = GuideLibrary.load()),
                            child: const Text('Erneut öffnen'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final lib = snap.data;
                if (lib == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                      child: TextField(
                        controller: search,
                        textInputAction: TextInputAction.search,
                        onChanged: (_) => setState(() => resultLimit = 24),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          labelText: 'Handbuch durchsuchen',
                          hintText: 'Stromausfall, Feuer, verirrt …',
                          suffixIcon: search.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Suche löschen',
                                  icon: const Icon(Icons.close),
                                  onPressed: () => setState(() {
                                    search.clear();
                                    resultLimit = 24;
                                  }),
                                ),
                        ),
                      ),
                    ),
                    Expanded(child: browsing ? _results(lib) : _home(lib)),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );

  Widget _home(GuideLibrary lib) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 34),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: _pine,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.offline_pin_outlined,
                  color: Color(0xffc5eacf),
                  size: 18,
                ),
                SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'AUF DIESEM GERÄT',
                    style: TextStyle(
                      color: Color(0xffc5eacf),
                      letterSpacing: 1.7,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${lib.cards.length} Wissenskarten',
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: -.7,
              ),
            ),
            const SizedBox(height: 5),
            const Text(
              'Bei akuter Gefahr zuerst in Sicherheit bringen. In Deutschland bei Brand oder medizinischem Notfall sofort 112 versuchen.',
              style: TextStyle(color: Colors.white, height: 1.45),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xffffc688),
                foregroundColor: const Color(0xff3f2a15),
              ),
              onPressed: () => reset(urgent: true),
              icon: const Icon(Icons.health_and_safety_outlined),
              label: const Text('Akute Situationen'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 19),
      const Text('Themen entdecken', style: _title),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (_, box) {
          final columns =
              box.maxWidth >= 520 &&
              MediaQuery.textScalerOf(context).scale(16) <= 21;
          final width = columns ? (box.maxWidth - 10) / 2 : box.maxWidth;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final shelf in _shelves)
                SizedBox(
                  width: width,
                  child: _navigationTile(
                    shelf.name,
                    shelf.hint,
                    shelf.icon,
                    () => reset(group: shelf.area, section: shelf.kind),
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 14),
      const Text('Häufig gesucht', style: _title),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 3,
        children: [
          for (final v in [
            'Stromausfall',
            'Wasser',
            'Hochwasser',
            'Hitze',
            'Kälte',
            'Verirrt',
            'Notgepäck',
          ])
            ActionChip(
              label: Text(v),
              onPressed: () => reset(text: v),
            ),
        ],
      ),
      const SizedBox(height: 14),
      const Text(
        'Deutschland · Stand 16.12.2026. Achte immer auf aktuelle örtliche Warnungen und die Anweisungen der Einsatzkräfte. Die Karten sind allgemeine Orientierungshilfen.',
        style: _small,
      ),
    ],
  );

  Widget _navigationTile(
    String label,
    String subtitle,
    IconData icon,
    VoidCallback open,
  ) => _paper(
    onTap: open,
    child: Row(
      children: [
        ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _mint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: _pine),
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: _title.copyWith(fontSize: 16)),
              Text(subtitle, style: _small),
            ],
          ),
        ),
        const SizedBox(width: 4),
        const Icon(Icons.chevron_right, color: _pine),
      ],
    ),
  );

  Widget _results(GuideLibrary lib) {
    final shelf = _shelves
        .where((entry) => entry.area == area && entry.kind == collection)
        .firstOrNull;
    final selected =
        shelf?.name ??
        collectionLabels[collection] ??
        areaLabels[area] ??
        (bookmarks
            ? 'Merkliste'
            : emergencies
            ? 'Akute Situationen'
            : 'Suche');
    final inCategory = area != null || collection != null;
    final topicOverview =
        inCategory && topic == null && search.text.trim().isEmpty;
    final matches = lib.find(
      query: search.text,
      area: area,
      topic: topic,
      marked: bookmarks ? saved : null,
      urgentOnly: emergencies,
      collection: collection,
    );
    final topics = <String, int>{};
    if (topicOverview) {
      for (final card in matches) {
        topics.update(card.topic, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final topicNames = topics.keys.toList()
      ..sort((a, b) => normalize(a).compareTo(normalize(b)));
    final visible = matches.take(resultLimit).toList();
    Widget heading(String detail) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _backWithinHandbook,
            icon: const Icon(Icons.arrow_back, size: 18),
            label: Text(
              topic != null || inCategory && !topicOverview
                  ? 'Zur Kategorie'
                  : 'Zur Übersicht',
            ),
          ),
        ),
        Semantics(
          header: true,
          child: Text(topic ?? selected, style: _title.copyWith(fontSize: 23)),
        ),
        const SizedBox(height: 4),
        Text(detail, style: _small),
        const SizedBox(height: 12),
      ],
    );
    if (topicOverview) {
      return ListView(
        key: ValueKey(('topics', area, collection)),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          heading('${topics.length} Themen · ${matches.length} Karten'),
          for (final name in topicNames)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _navigationTile(
                name,
                '${topics[name]} Karten',
                Icons.folder_open_outlined,
                () => setState(() {
                  topic = name;
                  resultLimit = 24;
                }),
              ),
            ),
        ],
      );
    }
    return ListView.builder(
      key: ValueKey((
        area,
        collection,
        topic,
        search.text,
        bookmarks,
        emergencies,
      )),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 30),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: visible.length + 1 + (visible.length < matches.length ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading(
                topic == null
                    ? '${matches.length} Karten'
                    : '$selected · ${matches.length} Karten',
              ),
              if (emergencies)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Eigenschutz zuerst. Bei Brand oder medizinischem Notfall in Deutschland 112 versuchen. Nicht auf eine Nachricht warten.',
                    style: TextStyle(color: _rust, fontWeight: FontWeight.bold),
                  ),
                ),
              if (matches.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    bookmarks && saved.isEmpty
                        ? 'Öffne eine Anleitung und tippe auf das Lesezeichen. So findest du sie im Ernstfall sofort wieder.'
                        : 'Kein Treffer. Versuche ein kürzeres Stichwort oder öffne die Übersicht, um alle Filter zu löschen.',
                  ),
                ),
            ],
          );
        }
        if (index > visible.length) {
          return OutlinedButton(
            onPressed: () => setState(() => resultLimit += 24),
            child: const Text('Weitere Karten anzeigen'),
          );
        }
        final c = visible[index - 1];
        return Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: _paper(
            onTap: () => detail(c, lib),
            child: Row(
              children: [
                FieldArt(c.art.first, size: 54),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${areaLabels[c.area]} · ${c.topic}',
                        style: _small.copyWith(fontSize: 12),
                      ),
                      Text(
                        c.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          height: 1.32,
                        ),
                      ),
                      if (c.urgent)
                        const Text(
                          'Akut',
                          style: TextStyle(
                            color: _rust,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  saved.contains(c.id) ? Icons.bookmark : Icons.chevron_right,
                  size: 21,
                  color: _pine,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Widget _paper({
  required Widget child,
  VoidCallback? onTap,
  Color color = Colors.white,
}) => Material(
  color: color,
  clipBehavior: Clip.antiAlias,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(18),
    side: const BorderSide(color: _line),
  ),
  child: InkWell(
    onTap: onTap,
    child: Padding(padding: const EdgeInsets.all(12), child: child),
  ),
);

class _Detail extends StatefulWidget {
  const _Detail({
    required this.card,
    required this.related,
    required this.open,
    required this.profile,
    required this.isMarked,
    required this.toggle,
  });
  final GuideCard card;
  final List<GuideCard> related;
  final ValueChanged<GuideCard> open;
  final String profile;
  final bool Function() isMarked;
  final Future<void> Function() toggle;
  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  final seen = <int>{};
  bool busy = false;
  Future<void> _launch(Uri url) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            url.scheme == 'tel'
                ? 'Öffne die Telefon-App und wähle ${url.path}.'
                : 'Quelle nicht erreichbar. Die Anleitung bleibt offline verfügbar.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.card;
    final marked = widget.isMarked();
    return Scaffold(
      appBar: AppBar(
        title: Text(areaLabels[c.area]!),
        actions: [
          IconButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    await widget.toggle();
                    if (mounted) setState(() => busy = false);
                  },
            tooltip: marked ? 'Von Merkliste entfernen' : 'Auf Merkliste',
            icon: Icon(marked ? Icons.bookmark : Icons.bookmark_border),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(17, 5, 17, 34),
              children: [
                Text(
                  c.topic.toUpperCase(),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: _rust,
                    fontSize: 12,
                    letterSpacing: 1.35,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  c.title,
                  style: const TextStyle(
                    height: 1.13,
                    color: _pine,
                    fontSize: 27,
                    letterSpacing: -.65,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 14),
                if (c.collection != 'basics') ...[
                  _paper(
                    color: _mint,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          c.collection == 'practice'
                              ? Icons.checklist_rounded
                              : Icons.soup_kitchen_outlined,
                          color: _pine,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            c.collection == 'meals'
                                ? 'Rezeptidee für den Vorrat. Prüfe Allergene, Zubereitung und Lagerung auf der Packung.'
                                : c.area == 'wildnis'
                                ? 'Übung mit Beispielsituation. Prüfe Weg, Wetter und Zeiten für deine tatsächliche Tour.'
                                : 'Vorsorgeübung. Passe die Beispiele an deinen Haushalt und die örtlichen Gegebenheiten an.',
                            style: _small,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (c.urgent || c.warn.isNotEmpty) ...[
                  _paper(
                    color: _cream,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (c.warn.isNotEmpty)
                          Text(
                            c.warn,
                            style: const TextStyle(
                              fontSize: 15,
                              color: Color(0xff642909),
                              fontWeight: FontWeight.bold,
                              height: 1.4,
                            ),
                          ),
                        if (c.urgent) ...[
                          if (c.warn.isNotEmpty) const SizedBox(height: 7),
                          if (c.police) ...[
                            const Text(
                              'Vermisstenmeldung in Deutschland sofort an die Polizei. Bei akuter Bergnot oder einem medizinischen Notfall 112 rufen.',
                            ),
                            const SizedBox(height: 9),
                            FilledButton.icon(
                              onPressed: () => _launch(Uri.parse('tel:110')),
                              icon: const Icon(Icons.phone_outlined),
                              label: const Text('110 · Polizei öffnen'),
                            ),
                          ] else
                            const Text(
                              'Achte auf deine eigene Sicherheit. Bei Brand oder medizinischem Notfall in Deutschland sofort 112 versuchen.',
                            ),
                          const SizedBox(height: 9),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: _rust,
                            ),
                            onPressed: () => _launch(Uri.parse('tel:112')),
                            icon: const Icon(Icons.phone_outlined),
                            label: const Text('112 im Telefon öffnen'),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 13),
                ],
                for (int i = 0; i < c.steps.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _paper(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            button: true,
                            label: 'Bild zu Schritt ${i + 1} vergrößern',
                            child: InkWell(
                              onTap: () => showDialog<void>(
                                context: context,
                                builder: (ctx) => Dialog(
                                  backgroundColor: Colors.white,
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        LayoutBuilder(
                                          builder: (_, box) => FieldArt(
                                            c.art[i],
                                            size: box.maxWidth.clamp(
                                              1.0,
                                              320.0,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          c.steps[i],
                                          style: const TextStyle(
                                            fontSize: 19,
                                            height: 1.42,
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('Schließen'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              child: FieldArt(
                                c.art[i],
                                size: MediaQuery.sizeOf(context).width < 360
                                    ? 60
                                    : 79,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Schritt ${i + 1}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                          color: _pine,
                                        ),
                                      ),
                                    ),
                                    if (!c.urgent)
                                      SizedBox(
                                        height: 38,
                                        width: 40,
                                        child: Checkbox(
                                          semanticLabel:
                                              'Schritt ${i + 1} abhaken',
                                          value: seen.contains(i),
                                          onChanged: (v) => setState(() {
                                            if (v == true) {
                                              seen.add(i);
                                            } else {
                                              seen.remove(i);
                                            }
                                          }),
                                        ),
                                      ),
                                  ],
                                ),
                                Text(
                                  c.steps[i],
                                  style: const TextStyle(
                                    fontSize: 16,
                                    height: 1.38,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                _paper(
                  color: _mint,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Gut zu wissen',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        c.tip,
                        style: const TextStyle(height: 1.45, fontSize: 15),
                      ),
                    ],
                  ),
                ),
                if (!c.urgent &&
                    c.art.any(
                      (a) => const {
                        'water',
                        'bottle',
                        'food',
                        'can',
                        'bowl',
                        'battery',
                        'light',
                        'radio',
                        'hygiene',
                        'medicine',
                        'bag',
                      }.contains(a),
                    ))
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          showPantry(context, widget.profile, page: 'stock'),
                      icon: const Icon(Icons.inventory_2_outlined),
                      label: const Text('Eigenen Vorrat prüfen'),
                    ),
                  ),
                if (!c.urgent &&
                    c.art.any(
                      (a) => const {
                        'battery',
                        'light',
                        'radio',
                        'solar',
                        'bag',
                      }.contains(a),
                    ))
                  OutlinedButton.icon(
                    icon: const Icon(Icons.checklist_rounded),
                    label: const Text('BBK-Checkliste öffnen'),
                    onPressed: () =>
                        showPantry(context, widget.profile, page: 'bbk'),
                  ),
                if (c.collection == 'meals')
                  TextButton.icon(
                    onPressed: () =>
                        showPantry(context, widget.profile, page: 'shop'),
                    icon: const Icon(Icons.shopping_basket_outlined),
                    label: const Text('Einkaufsliste prüfen'),
                  ),
                if (!c.urgent && widget.related.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Weitere Anleitungen · ${c.topic}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _pine,
                    ),
                  ),
                  for (final other in widget.related)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: FieldArt(other.art.first, size: 38),
                      title: Text(other.title),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => widget.open(other),
                    ),
                ],
                const SizedBox(height: 18),
                Text(
                  'Grundlage · ${c.source}',
                  style: _small.copyWith(fontWeight: FontWeight.bold),
                ),
                const Text(
                  'Stand 16.12.2026 · Für Deutschland. Die Hinweise sind für RESCUE27 zusammengefasst. Örtliche Anweisungen haben Vorrang.',
                  style: _small,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _launch(Uri.parse(c.url)),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Quelle online öffnen'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
