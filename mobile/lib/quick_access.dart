import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'quick_catalog.dart';
import 'preparedness/knowledge.dart';

const _forest = Color(0xff133f32),
    _mint = Color(0xffe6f0e9),
    _ink = Color(0xff123c2f),
    _muted = Color(0xff546e62);
const _switchKey = 'mode';
const _paletteRoute = 'rescue/quick';

/// Pages can protect edits before a shortcut unwinds their navigation stack.
/// The callbacks share the lifetime of their routes and carry no profile state.
final quickExitChecks = Expando<Future<bool> Function()>();

/// One observer per profile. No history or queries are persisted between accounts.
class QuickRoutes extends NavigatorObserver {
  final crisis = ValueNotifier(false);
  final modal = ValueNotifier(false);
  Route<dynamic>? top;
  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    top = topRoute;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator?.mounted == true && identical(top, topRoute)) {
        modal.value = topRoute is PopupRoute;
      }
    });
  }

  /// Respect back guards and local history (such as an active filter in a tab).
  Future<bool> toStart({
    required Future<bool> Function() closeEditor,
    required bool Function() protected,
    String? until,
  }) async {
    final nav = navigator;
    if (nav == null || !nav.mounted || protected()) return false;
    for (int count = 0; count < 64; count++) {
      final route = top;
      if (route == null || !nav.mounted || protected()) return false;
      if (route.isFirst || (until != null && route.settings.name == until)) {
        return true;
      }
      if (route is PopupRoute && route.settings.name != _paletteRoute) {
        return false;
      }
      final check = quickExitChecks[route];
      if (check != null &&
          (!await check() ||
              !nav.mounted ||
              !identical(top, route) ||
              protected())) {
        return false;
      }
      if (route.settings.name == 'rescue/pantry') {
        if (!await closeEditor()) return false;
      } else {
        final stop = route.popDisposition == RoutePopDisposition.doNotPop;
        if (!await nav.maybePop()) return false;
        await WidgetsBinding.instance.endOfFrame;
        if (identical(top, route) &&
            stop &&
            route.popDisposition == RoutePopDisposition.doNotPop) {
          return false;
        }
      }
    }
    return false;
  }
}

class QuickAccessLayer extends StatefulWidget {
  const QuickAccessLayer({
    super.key,
    required this.routes,
    required this.onOpen,
    required this.onSwitch,
    required this.hasAccount,
    required this.child,
  });
  final QuickRoutes routes;
  final Future<void> Function(QuickTarget target) onOpen;
  final Future<void> Function() onSwitch;
  final bool hasAccount;
  final Widget child;
  @override
  State<QuickAccessLayer> createState() => _QuickAccessLayerState();
}

class _QuickAccessLayerState extends State<QuickAccessLayer> {
  bool showing = false, switching = false;
  int? pointer;
  Offset? start;
  Duration? down;
  double progress = 0;
  bool recognized = false;
  Future<void> open() async {
    final overlay = widget.routes.navigator?.overlay;
    if (showing ||
        switching ||
        overlay == null ||
        widget.routes.top is PopupRoute) {
      return;
    }
    showing = true;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final item = await showModalBottomSheet<QuickTarget>(
        context: overlay.context,
        isScrollControlled: true,
        useSafeArea: true,
        routeSettings: const RouteSettings(name: _paletteRoute),
        backgroundColor: const Color(0xfff8f9f4),
        constraints: const BoxConstraints(maxWidth: 680),
        builder: (_) => QuickMenu(
          crisis: widget.routes.crisis.value,
          hasAccount: widget.hasAccount,
        ),
      );
      if (item == null || !mounted) return;
      if (item.id == _switchKey) {
        await toggle();
        return;
      }
      await widget.onOpen(item);
    } finally {
      showing = false;
    }
  }

  Future<void> toggle() async {
    if (switching) return;
    switching = true;
    try {
      if (widget.routes.top?.settings.name == _paletteRoute) {
        widget.routes.navigator?.pop();
        await WidgetsBinding.instance.endOfFrame;
      }
      if (mounted) await widget.onSwitch();
    } finally {
      switching = false;
    }
  }

  void cancel() {
    start = null;
    pointer = null;
    down = null;
    recognized = false;
    if (progress != 0 && mounted) setState(() => progress = 0);
  }

  void dragStart(PointerDownEvent e) {
    if (pointer != null) {
      cancel();
      return;
    }
    if (e.position.dx > 44 || e.position.dx < 0 || switching) return;
    pointer = e.pointer;
    start = e.position;
    down = e.timeStamp;
  }

  void drag(PointerMoveEvent e) {
    if (pointer != e.pointer || start == null) return;
    final delta = e.position - start!;
    if (e.timeStamp - down! > const Duration(milliseconds: 1100) ||
        delta.dx < -6 ||
        delta.dy.abs() > math.max(18, delta.dx * .5)) {
      cancel();
      return;
    }
    final distance = (MediaQuery.sizeOf(context).width * .23).clamp(
      72.0,
      112.0,
    );
    final next = (delta.dx / distance).clamp(0.0, 1.0);
    if (next != progress) setState(() => progress = next);
    recognized = next >= 1;
  }

  void dragEnd(PointerUpEvent e) {
    if (pointer != e.pointer) return;
    final fire =
        recognized && e.timeStamp - down! < const Duration(milliseconds: 1200);
    cancel();
    if (fire) unawaited(toggle());
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final height = mq.padding.top + 48;
    final page = mq
        .removePadding(removeTop: true)
        .copyWith(
          size: Size(mq.size.width, math.max(0, mq.size.height - height)),
        );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): open,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): open,
      },
      child: Listener(
        onPointerDown: dragStart,
        onPointerMove: drag,
        onPointerUp: dragEnd,
        onPointerCancel: (e) {
          if (e.pointer == pointer) cancel();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            Column(
              children: [
                _QuickBar(routes: widget.routes, toggle: toggle, open: open),
                Expanded(
                  child: MediaQuery(data: page, child: widget.child),
                ),
              ],
            ),
            ValueListenableBuilder<bool>(
              valueListenable: widget.routes.crisis,
              builder: (context, crisis, _) {
                final color = crisis ? const Color(0xff943e19) : _forest;
                return Stack(
                  children: [
                    Positioned(
                      left: 0,
                      top: mq.size.height * .5 - 34,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: const BorderRadius.horizontal(
                              right: Radius.circular(14),
                            ),
                          ),
                          child: SizedBox(
                            width: 9 + progress * 26,
                            height: 68,
                            child: Center(
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: 9 + progress * 17,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (progress > .2)
                      Positioned(
                        left: 40,
                        top: mq.size.height * .5 - 24,
                        right: 20,
                        child: IgnorePointer(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Material(
                              color: color,
                              borderRadius: BorderRadius.circular(18),
                              elevation: 4,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Text(
                                  crisis
                                      ? 'Zum Normalbetrieb'
                                      : 'Zum Krisenmodus',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Reserve space for both actions so even the crisis view stays unobscured.
class _QuickBar extends StatelessWidget {
  const _QuickBar({
    required this.routes,
    required this.open,
    required this.toggle,
  });
  final QuickRoutes routes;
  final VoidCallback open, toggle;

  Widget _label(IconData icon, String title) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 22),
          const SizedBox(width: 7),
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buttons(bool crisis) => Row(
    children: [
      Expanded(
        child: Semantics(
          label: crisis
              ? 'Krisenmodus. Zum Normalbetrieb wechseln'
              : 'Normalbetrieb. Zum Krisenmodus wechseln',
          button: true,
          excludeSemantics: true,
          onTap: toggle,
          child: InkWell(
            onTap: toggle,
            child: Center(
              child: _label(
                Icons.swap_horiz_rounded,
                crisis ? 'Krise' : 'Normal',
              ),
            ),
          ),
        ),
      ),
      Expanded(
        flex: 2,
        child: InkWell(
          key: const ValueKey('rescue-quick-button'),
          onTap: open,
          child: Semantics(
            button: true,
            child: Container(
              alignment: Alignment.center,
              margin: const EdgeInsets.fromLTRB(2, 6, 12, 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .13),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: Colors.white.withValues(alpha: .2)),
              ),
              child: _label(Icons.search_rounded, 'Schnellzugriff'),
            ),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: ListenableBuilder(
      listenable: Listenable.merge([routes.crisis, routes.modal]),
      builder: (context, _) {
        final crisis = routes.crisis.value, modal = routes.modal.value;
        return Material(
          color: crisis ? const Color(0xff873814) : _forest,
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 48,
              child: ExcludeSemantics(
                excluding: modal,
                child: IgnorePointer(
                  ignoring: modal,
                  child: Opacity(
                    opacity: modal ? .52 : 1,
                    child: _buttons(crisis),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class QuickMenu extends StatefulWidget {
  const QuickMenu({super.key, required this.crisis, required this.hasAccount});
  final bool crisis, hasAccount;
  @override
  State<QuickMenu> createState() => _QuickMenuState();
}

class _QuickMenuState extends State<QuickMenu> {
  final search = TextEditingController();
  final scroll = ScrollController();
  QuickGroup? group;
  Timer? timer;
  List<GuideCard> suggestions = [];
  bool reading = false, failed = false;
  void changed() {
    timer?.cancel();
    if (scroll.hasClients) scroll.jumpTo(0);
    final q = search.text.trim();
    setState(() {
      failed = false;
      suggestions = [];
      reading = q.length >= 3 && (group == null || group == QuickGroup.book);
    });
    if (!reading) return;
    timer = Timer(const Duration(milliseconds: 180), () async {
      try {
        final library = await GuideLibrary.load();
        if (!mounted || q != search.text.trim() || !reading) return;
        final found = library.find(query: q, limit: 4);
        setState(() {
          suggestions = found;
          reading = false;
        });
      } catch (_) {
        if (mounted && q == search.text.trim()) {
          setState(() {
            reading = false;
            failed = true;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  void select(QuickTarget target) => Navigator.pop(context, target);
  Widget line(QuickTarget t, {String? subtitle}) {
    final online = !widget.hasAccount && t.requiresAccount;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: ValueKey(t.key),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: _mint,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(t.icon, color: _forest, size: 22),
        ),
        title: Text(
          t.label,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 15,
            color: _ink,
          ),
        ),
        subtitle: Text(
          subtitle ??
              (online
                  ? 'Anmeldung erforderlich'
                  : '${t.group.label} · ${t.hint}'),
          style: const TextStyle(fontSize: 12, color: _muted),
        ),
        trailing: Icon(
          online ? Icons.lock_outline : Icons.chevron_right,
          color: _forest,
          size: 20,
        ),
        onTap: () => select(t),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = search.text.trim();
    final items = searchFunctions(q, group: group);
    final overview = q.isEmpty && group == null;
    final visible = overview
        ? items
              .where((t) => t.key != 'core.normal' && t.key != 'village.home')
              .toList()
        : items;
    final shownFirst = q.isEmpty ? items.length : 4;
    final target = QuickTarget(
      QuickGroup.core,
      _switchKey,
      widget.crisis ? 'Zum Normalbetrieb' : 'Zum Krisenmodus',
      '',
      Icons.swap_horiz_rounded,
    );
    final entries = <WidgetBuilder>[
      if (overview)
        (_) => Material(
          color: widget.crisis ? _forest : const Color(0xffffe7d2),
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            key: const ValueKey('core.mode'),
            onTap: () => select(target),
            leading: const Icon(Icons.swap_horiz_rounded),
            textColor: widget.crisis ? Colors.white : _ink,
            iconColor: widget.crisis ? Colors.white : _ink,
            title: Text(
              target.label,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: const Text(
              'Vom linken Rand nach rechts wischen',
              style: TextStyle(fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right),
          ),
        ),
      for (final item in visible.take(shownFirst)) (_) => line(item),
      if (reading) (_) => const LinearProgressIndicator(),
      if (failed) (_) => const Text('Handbuch konnte nicht geladen werden.'),
      if (suggestions.isNotEmpty) ...[
        (_) => const Padding(
          padding: EdgeInsets.only(top: 10),
          child: Text(
            'Im Offline-Handbuch',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        for (final c in suggestions)
          (_) => line(
            QuickTarget(QuickGroup.book, 'entry:${c.id}', c.title),
            subtitle: '${areaLabels[c.area]} · ${c.topic}',
          ),
        (_) => line(
          QuickTarget(
            QuickGroup.book,
            'find:$q',
            'Alle Treffer im Handbuch',
            '',
            Icons.search,
          ),
        ),
      ],
      for (final item in visible.skip(shownFirst)) (_) => line(item),
      if (!reading && items.isEmpty && suggestions.isEmpty)
        (_) => Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              const Text('Kein passendes Ziel gefunden.'),
              TextButton(
                onPressed: () {
                  group = null;
                  search.clear();
                  changed();
                },
                child: const Text('Alle Funktionen zeigen'),
              ),
            ],
          ),
        ),
    ];
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final height = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: height * .91,
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxHeight < 365;
              return Column(
                children: [
                  if (!compact)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(19, 12, 10, 6),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Schnellzugriff',
                              style: TextStyle(
                                fontSize: 21,
                                color: _ink,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Zur Übersicht',
                            icon: const Icon(Icons.home_outlined),
                            onPressed: () => select(
                              quickTargets.firstWhere(
                                (t) =>
                                    t.key ==
                                    (widget.crisis
                                        ? 'village.home'
                                        : 'core.normal'),
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            tooltip: 'Schließen',
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                    child: TextField(
                      controller: search,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => changed(),
                      onSubmitted: (_) {
                        if (q.isNotEmpty && items.isNotEmpty) {
                          select(items.first);
                        } else if (q.isNotEmpty) {
                          select(
                            QuickTarget(QuickGroup.book, 'find:$q', 'Handbuch'),
                          );
                        }
                      },
                      decoration: InputDecoration(
                        hintText: 'Funktion oder Wissen suchen',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: q.isNotEmpty
                            ? IconButton(
                                tooltip: 'Suche leeren',
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  search.clear();
                                  changed();
                                },
                              )
                            : compact
                            ? IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () => Navigator.pop(context),
                              )
                            : null,
                        fillColor: Colors.white,
                        filled: true,
                      ),
                    ),
                  ),
                  if (!compact || group != null)
                    SizedBox(
                      height: 48,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        children: [
                          for (final g in <QuickGroup?>[
                            null,
                            ...QuickGroup.values,
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 7),
                              child: ChoiceChip(
                                showCheckmark: false,
                                label: Text(g?.label ?? 'Alle'),
                                selected: group == g,
                                onSelected: (_) {
                                  group = group == g ? null : g;
                                  changed();
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                      controller: scroll,
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 7),
                      itemBuilder: (context, i) => entries[i](context),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
