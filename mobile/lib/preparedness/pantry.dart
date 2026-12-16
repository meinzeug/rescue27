import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'sync.dart';
import '../server.dart' show dorf, dorfServer;
import 'barcode.dart';
export 'sync.dart' show PantryStore;

// A second WebView would own an independent snapshot of the same household.
// Reserve the profile immediately, including the frame before initState runs.
final _opening = <String>{};
final _editors = <String, _PantryScreenState>{};

bool isPantryOpen(String profile) =>
    _opening.contains(profile) || _editors.containsKey(profile);

/// True means an existing editor handled the request, even if an unfinished
/// form prevented navigation. Only false permits opening a new editor.
Future<bool> jumpInPantry(String profile, String page) async {
  final editor = _editors[profile];
  if (editor == null) return _opening.contains(profile);
  await editor._jump(page);
  return true;
}

/// Never pop a covering route, e.g. a barcode scanner or sync confirmation.
Future<bool> closeActivePantry(String profile) async {
  final editor = _editors[profile];
  if (editor == null) return !_opening.contains(profile);
  return editor._back(close: true);
}

Future<void> showPantry(
  BuildContext context,
  String profile, {
  String page = 'home',
}) async {
  final editor = _editors[profile];
  if (editor != null) return editor._jump(page);
  if (!_opening.add(profile)) return;
  try {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'rescue/pantry'),
        builder: (_) => PantryScreen(profile: profile, page: page),
      ),
    );
  } finally {
    _opening.remove(profile);
  }
}

class PantryScreen extends StatefulWidget {
  const PantryScreen({super.key, required this.profile, this.page = 'home'});
  final String profile, page;
  @override
  State<PantryScreen> createState() => _PantryScreenState();
}

class _PantryScreenState extends State<PantryScreen> {
  static const asset = 'assets/pantry/index.html';
  WebViewController? web;
  Timer? timeout;
  bool scanning = false, jumping = false;
  bool ready = false, backBusy = false, saving = false;
  String? failure, unsaved;
  int revision = 0;
  late final PantrySync? sync = PantrySync.forProfile(widget.profile);
  @override
  void initState() {
    super.initState();
    _opening.remove(widget.profile);
    _editors[widget.profile] = this;
    sync?.enter();
    unawaited(_open());
  }

  @override
  void dispose() {
    if (_editors[widget.profile] == this) _editors.remove(widget.profile);
    timeout?.cancel();
    sync?.leave();
    super.dispose();
  }

  bool get _current => mounted && ModalRoute.of(context)?.isCurrent == true;

  void _hint(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _jump(String page) async {
    if (!_current || scanning || backBusy || jumping) {
      _hint('Bitte zuerst die aktuelle Ansicht schließen.');
      return;
    }
    if (!ready || saving || unsaved != null || failure != null) {
      _hint(
        unsaved == null
            ? 'Bitte warte, bis der Vorrat bereit ist.'
            : 'Bitte speichere zuerst die letzte Änderung.',
      );
      return;
    }
    jumping = true;
    try {
      final result = await web!.runJavaScriptReturningResult(
        'window.jumpPantry(${jsonEncode(page)})',
      );
      if (result.toString() != 'true' && result != 1) {
        _hint(
          'Bitte zuerst die aktuelle Eingabe abschließen oder den Dialog schließen.',
        );
      }
    } catch (_) {
      _hint(
        'Das Ziel konnte nicht geöffnet werden. Dein Vorrat bleibt geöffnet.',
      );
    } finally {
      jumping = false;
    }
  }

  void _error() {
    if (!mounted) return;
    timeout?.cancel();
    setState(
      () => failure =
          'Die Vorräte konnten nicht geöffnet werden. Prüfe den Gerätespeicher und die System-WebView. Gespeicherte Einträge bleiben erhalten.',
    );
  }

  bool _isLocal(String address) {
    final uri = Uri.tryParse(address);
    return uri != null &&
        uri.scheme == 'file' &&
        uri.host.isEmpty &&
        uri.path.endsWith('/flutter_assets/$asset');
  }

  Future<void> _open() async {
    try {
      final initial = await PantryStore.read(widget.profile);
      if (!mounted) return;
      final c = WebViewController();
      web = c;
      await c.setBackgroundColor(const Color(0xfff8f8f2));
      await c.setJavaScriptMode(JavaScriptMode.unrestricted);
      await c.addJavaScriptChannel(
        'RescueStore',
        onMessageReceived: (message) {
          if (!mounted || !ready || c != web) return;
          if (message.message == 'product.scan') {
            unawaited(_scan());
          } else {
            unawaited(_save(message.message));
          }
        },
      );
      await c.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (r) {
            if (_isLocal(r.url)) return NavigationDecision.navigate;
            final uri = Uri.tryParse(r.url);
            if (r.isMainFrame &&
                uri != null &&
                uri.scheme == 'https' &&
                uri.host.isNotEmpty) {
              unawaited(_external(uri));
            }
            return NavigationDecision.prevent;
          },
          onPageFinished: (url) async {
            if (!mounted || web != c || ready || !_isLocal(url)) return;
            try {
              final ok = await c.runJavaScriptReturningResult(
                'window.rescueCanScan=$dorf;window.startPantry(${jsonEncode(initial)},${jsonEncode(widget.page)})',
              );
              if (ok.toString() != 'true' && ok != 1) {
                throw StateError('Startseite fehlt.');
              }
              if (!mounted || web != c) return;
              timeout?.cancel();
              setState(() {
                ready = true;
                failure = null;
              });
            } catch (_) {
              if (web == c) _error();
            }
          },
          onWebResourceError: (error) {
            if (web == c && error.isForMainFrame == true && !ready) _error();
          },
        ),
      );
      if (!mounted) return;
      setState(() {});
      timeout = Timer(const Duration(seconds: 25), _error);
      await c.loadFlutterAsset(asset);
    } catch (_) {
      _error();
    }
  }

  Future<void> _scan() async {
    if (!dorf || !mounted || !ready || saving || scanning || unsaved != null) {
      return;
    }
    final c = web!;
    scanning = true;
    try {
      final canStart = await c.runJavaScriptReturningResult(
        '!document.querySelector("dialog[open]")',
      );
      if (!mounted || c != web) return;
      if (canStart != true && canStart.toString() != 'true') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Bitte zuerst die aktuelle Eingabe abschließen.'),
          ),
        );
        return;
      }
      final product = await scanPantryCode(context, dorfServer.product);
      if (product == null || !mounted || web != c) return;
      await c.runJavaScript('window.rescueProduct(${jsonEncode(product)})');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Bitte den Artikel von Hand eintragen.'),
          ),
        );
      }
    } finally {
      scanning = false;
    }
  }

  Future<void> _external(Uri uri) async {
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Im Browser öffnen?'),
        content: Text(
          '${uri.host} benötigt Internet. Die Planung und alle Rezepte funktionieren auch offline.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hier bleiben'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Öffnen'),
          ),
        ],
      ),
    );
    if (open != true || !mounted) return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Browser nicht verfügbar.')));
    }
  }

  Future<void> _save(String raw) async {
    final v = ++revision;
    setState(() {
      saving = true;
      unsaved = null;
    });
    try {
      await PantryStore.save(widget.profile, raw);
    } catch (_) {
      if (mounted && v == revision) setState(() => unsaved = raw);
    } finally {
      if (mounted && v == revision) setState(() => saving = false);
    }
  }

  Future<void> _compare(PantrySync service) async {
    try {
      final details = await service.comparison();
      if (!mounted || saving || unsaved != null) return;
      final keep = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Welcher Stand soll bleiben?'),
          content: SingleChildScrollView(child: Text(details)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Später'),
            ),
            if (service.pending)
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Handy behalten'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Aus Konto laden'),
            ),
          ],
        ),
      );
      if (keep == null || !mounted || saving || unsaved != null) return;
      if (await service.resolve(keepLocal: keep) && mounted && !keep) {
        timeout?.cancel();
        setState(() {
          ready = false;
          web = null;
          failure = null;
        });
        await _open();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Stand konnte nicht übernommen werden.'),
          ),
        );
      }
    }
  }

  Future<bool> _back({bool close = false}) async {
    if (!_current || backBusy || saving || scanning || jumping) return false;
    backBusy = true;
    final before = revision;
    try {
      if (!close && ready) {
        final handled = await web!.runJavaScriptReturningResult(
          'window.rescueBack()',
        );
        if (handled.toString() == 'true' || handled == 1) return false;
      }
      final draft = close && ready
          ? await web!.runJavaScriptReturningResult('window.pantryHasDraft()')
          : false;
      if (!mounted || !_current || saving || before != revision) return false;
      if (unsaved != null || draft.toString() == 'true' || draft == 1) {
        final discard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Vorrat schließen?'),
            content: Text(
              unsaved != null
                  ? 'Wenn du den Vorrat jetzt schließt, gehen die letzten Änderungen verloren.'
                  : 'Offene Eingaben und eine noch nicht übernommene Auswahl gehen beim Schließen verloren.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Bleiben'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Verwerfen'),
              ),
            ],
          ),
        );
        if (discard != true ||
            !mounted ||
            !_current ||
            saving ||
            before != revision) {
          return false;
        }
      }
      Navigator.pop(context);
      if (_editors[widget.profile] == this) _editors.remove(widget.profile);
      return true;
    } catch (_) {
      _hint(
        'Der Eingabestand konnte nicht geprüft werden. Der Vorrat bleibt geöffnet.',
      );
      return false;
    } finally {
      backBusy = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) unawaited(_back());
    },
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: _back),
        title: const Text('Vorräte & Küche'),
        actions: [
          if (dorf)
            IconButton(
              tooltip: 'Artikel per Barcode einlagern',
              onPressed: ready && !saving ? _scan : null,
              icon: const Icon(Icons.qr_code_scanner),
            ),
          IconButton(
            tooltip: 'Vorräte schließen',
            onPressed: () => _back(close: true),
            icon: const Icon(Icons.close),
          ),
        ],
        bottom: saving
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (sync case final service?)
              ListenableBuilder(
                listenable: service,
                builder: (context, _) => Material(
                  color: service.choice
                      ? const Color(0xffffeadb)
                      : const Color(0xffe6efe6),
                  child: InkWell(
                    onTap: saving || unsaved != null
                        ? null
                        : service.choice
                        ? () => _compare(service)
                        : service.sync,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            service.choice ? Icons.compare_arrows : Icons.sync,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              service.message,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          if (service.choice) const Text('Prüfen ›'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (unsaved != null)
              MaterialBanner(
                content: const Text('Änderung nicht gespeichert.'),
                actions: [
                  TextButton(
                    onPressed: () => _save(unsaved!),
                    child: const Text('Erneut versuchen'),
                  ),
                ],
              ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (web != null && failure == null)
                    WebViewWidget(controller: web!),
                  if (!ready)
                    ColoredBox(
                      color: const Color(0xfff7f8f3),
                      child: Center(
                        child: failure == null
                            ? const CircularProgressIndicator()
                            : Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(failure!),
                                    const SizedBox(height: 16),
                                    FilledButton(
                                      onPressed: () {
                                        setState(() {
                                          failure = null;
                                          web = null;
                                        });
                                        unawaited(_open());
                                      },
                                      child: const Text('Erneut öffnen'),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
