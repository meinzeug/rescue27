import 'dart:async';
import 'dart:math';
import 'package:app_links/app_links.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'auth.dart';
import 'team/desk.dart';
import 'cloud.dart';
import 'lending/lending.dart';
import 'mesh/mesh.dart';
import 'village/coordination.dart';
import 'village/mode.dart';
import 'village/places.dart';
import 'village/village.dart';

Future<void> main() => launch();
Future<void> launch({FirebaseOptions? options}) async {
  WidgetsFlutterBinding.ensureInitialized();
  var connected = false;
  try {
    if (appFlavor == 'live' && (demo || localBackend)) {
      throw StateError('Testdaten in Live-App gesperrt');
    }
    if (appFlavor == 'demo' && !demo) {
      throw StateError('Demo benötigt DEMO=true');
    }
    await initializeCloud(options: options);
    connected = !demo;
  } catch (_) {
    connected = false;
  }
  runApp(RescueApp(connected: connected));
}

ThemeData rescueTheme() {
  const green = Color(0xff173f32), paper = Color(0xfff7f8f3);
  final scheme = ColorScheme.fromSeed(seedColor: green).copyWith(
    primary: green,
    onPrimary: Colors.white,
    secondary: const Color(0xff9a451c),
    surface: paper,
    onSurface: const Color(0xff192e27),
    surfaceContainer: const Color(0xffe9efe9),
  );
  final theme = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Manrope',
    scaffoldBackgroundColor: paper,
  );
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      headlineMedium: theme.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -.8,
      ),
      titleLarge: theme.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -.45,
      ),
      titleMedium: theme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.bold,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: const TextStyle(
          fontFamily: 'Manrope',
          fontSize: 15,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xffc4d2cb)),
      ),
    ),
    listTileTheme: const ListTileThemeData(iconColor: green),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: const Color(0xffcbe7d4),
      height: 76,
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(
          fontFamily: 'Manrope',
          fontWeight: FontWeight.bold,
          fontSize: 11,
        ),
      ),
    ),
  );
}

class RescueApp extends StatefulWidget {
  const RescueApp({super.key, required this.connected});
  final bool connected;
  @override
  State<RescueApp> createState() => _RescueAppState();
}

class _RescueAppState extends State<RescueApp> {
  bool guest = false;
  User? user;
  StreamSubscription<User?>? auth;
  StreamSubscription<Uri>? links;
  @override
  void initState() {
    super.initState();
    if (widget.connected) {
      user = FirebaseAuth.instance.currentUser;
      auth = FirebaseAuth.instance.authStateChanges().listen((u) {
        if (mounted) setState(() => user = u);
      });
      if (const bool.fromEnvironment('INVITE_DOMAIN_VERIFIED')) {
        links = AppLinks().uriLinkStream.listen((uri) {
          if (uri.scheme == 'https' &&
              uri.host ==
                  const String.fromEnvironment(
                    'INVITE_DOMAIN',
                    defaultValue: 'friendshare.org',
                  ) &&
              uri.pathSegments.length == 2 &&
              uri.pathSegments.first == 'invite' &&
              RegExp(
                r'^[A-Za-z0-9_-]{6,90}$',
              ).hasMatch(uri.pathSegments.last)) {
            pendingInvitation.value = uri.pathSegments.last;
          }
        });
      }
    }
  }

  @override
  void dispose() {
    auth?.cancel();
    links?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = guest
        ? 'guest'
        : demo
        ? 'demo'
        : user?.uid;
    return MaterialApp(
      key: ValueKey(id),
      debugShowCheckedModeBanner: false,
      title: 'RESCUE27',
      theme: rescueTheme(),
      locale: const Locale('de', 'DE'),
      supportedLocales: const [Locale('de', 'DE')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: id == null
          ? Login(
              connected: widget.connected,
              guest: () => setState(() => guest = true),
            )
          : Home(
              profile: id,
              user: user,
              guest: guest,
              exitGuest: () => setState(() => guest = false),
            ),
    );
  }
}

class Home extends StatefulWidget {
  const Home({
    super.key,
    required this.profile,
    this.user,
    required this.guest,
    required this.exitGuest,
  });
  final String profile;
  final User? user;
  final bool guest;
  final VoidCallback exitGuest;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  final mode = Mode(
    down: const Duration(
      seconds: int.fromEnvironment('OFFLINE_SECONDS', defaultValue: 60),
    ),
    up: const Duration(
      seconds: int.fromEnvironment('ONLINE_SECONDS', defaultValue: 60),
    ),
  );
  MeshService? mesh;
  Mailbox? mail;
  VillageSession? session;
  Timer? timer;
  List<String> inventory = [];
  String displayName = '', alias = '';
  String? failure;
  bool foreground = true, checking = false, leaving = false, exercise = false;
  String get pref => 'r27.pref.${widget.profile}.';
  bool get local => demo || widget.guest;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    open();
  }

  Future<void> open() async {
    try {
      displayName = widget.user?.displayName ?? (demo ? 'Alex' : 'Gast');
      alias =
          await vault.read(key: '${pref}alias') ??
          (local
              ? 'Handy ${1000 + Random.secure().nextInt(9000)}'
              : displayName);
      await vault.write(key: '${pref}alias', value: alias);
      mode.manual =
          widget.guest || await vault.read(key: '${pref}manual') == 'yes';
      mode.automatic =
          !mode.manual && await vault.read(key: '${pref}auto') == 'yes';
      final service = await MeshService.open(
        profile: widget.profile,
        name: alias,
      );
      if (!mounted) {
        service.dispose();
        return;
      }
      if (!local) {
        mail = Mailbox(widget.profile, service, callCloud);
        await mail!.read();
      }
      final s = VillageSession(
        profile: widget.profile,
        alias: alias,
        mesh: service,
        mail: mail,
        mode: mode,
        inventory: () => inventory,
        showCatalog: catalog,
        leave: leave,
        guest: widget.guest,
      );
      await s.restore();
      if (!mounted) {
        LocationSharing.detach(service);
        service.dispose();
        return;
      }
      setState(() {
        mesh = service;
        session = s;
        failure = null;
      });
      await s.resumeRadio();
      timer = Timer.periodic(const Duration(seconds: 10), (_) => tick());
      await tick();
    } catch (_) {
      if (mounted) {
        setState(
          () => failure =
              'Speicher nicht verfügbar. Entsperre das Handy und versuche es erneut. Bestehende Daten bleiben erhalten.',
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground) {
      tick();
    } else {
      mode.resetWindow();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    mail?.bridge.close();
    if (mail != null) mail!.closed = true;
    if (mesh != null) LocationSharing.detach(mesh!);
    mesh?.dispose();
    super.dispose();
  }

  void refresh() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {});
  }

  Future<void> tick() async {
    if (checking || mesh == null || leaving) return;
    if (!foreground) {
      if (mesh!.backgroundActive && mail != null) {
        unawaited(mail!.sync());
      }
      return;
    }
    checking = true;
    try {
      final ok = local ? !exercise : await probe(callCloud);
      if (!mounted || !foreground || leaving) return;
      final was = mode.village;
      final wasAutomatic = mode.automatic;
      if (!local || exercise || mode.reachable != null || mode.automatic) {
        mode.record(
          ok,
          DateTime.now(),
          coordinating: Coordination(mesh!).active,
        );
      }
      if (was != mode.village || wasAutomatic != mode.automatic) {
        if (was != mode.village) refresh();
        await vault.write(
          key: '${pref}auto',
          value: mode.automatic ? 'yes' : 'no',
        );
        if (!mode.village) await session!.end();
      } else if (mounted) {
        setState(() {});
      }
      await session!.resumeRadio();
      if (ok && mail != null) {
        await mail!.sync();
        if (mounted) setState(() {});
      }
    } finally {
      checking = false;
    }
  }

  Future<void> village() async {
    mode.enter();
    refresh();
    await vault.write(key: '${pref}manual', value: 'yes');
    await session!.resumeRadio();
  }

  Future<void> catalog() async {
    await LocationSharing.stop(mesh!);
    mode.inspectCatalog = true;
    refresh();
  }

  Future<void> leave() async {
    if (leaving) return;
    if (Coordination(mesh!).active &&
        !await confirmAction(
          context,
          'Koordination läuft',
          'Offene Meldungen bleiben bis zum Ablauf bestehen. Standortfreigaben und Weiterleitung enden.',
          'Trotzdem beenden',
        )) {
      return;
    }
    leaving = true;
    try {
      await session!.end();
      mode.leave();
      await vault.write(key: '${pref}manual', value: 'no');
      await vault.write(key: '${pref}auto', value: 'no');
      if (widget.guest) {
        widget.exitGuest();
      } else {
        refresh();
      }
    } finally {
      leaving = false;
    }
  }

  Future<void> delete() async {
    try {
      if (!await deleteRemote(context, widget.user!)) return;
      leaving = true;
      timer?.cancel();
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
      await mail?.erase();
      if (mounted) setState(() => session = null);
      LocationSharing.detach(mesh!);
      await mesh!.erase();
      await TeamDesk.erase(widget.profile);
      await LendingController.erase(widget.profile);
      await PlacesPage.erase(widget.profile);
      for (final k in ['alias', 'manual', 'auto', 'radio']) {
        await vault.delete(key: '$pref$k');
      }
      await FirebaseAuth.instance.signOut();
    } catch (_) {
      if (mounted) {
        notice(
          context,
          'Löschen nicht abgeschlossen. Prüfe Verbindung und Passwort.',
        );
      }
    }
  }

  void profile() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  displayName,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                subtitle: Text(
                  demo
                      ? 'Lokale Demo · Beispielgeräte'
                      : widget.user?.email ?? '',
                ),
              ),
              ListTile(
                leading: const Icon(Icons.hub_outlined),
                title: const Text('Mein Dorf'),
                subtitle: const Text(
                  'Freunde verbinden, Karte und Funk vorbereiten',
                ),
                onTap: () {
                  Navigator.pop(c);
                  openSettings(context, session!);
                },
              ),
              ListTile(
                leading: const Icon(Icons.cell_tower),
                title: const Text('Dorfmodus'),
                onTap: () {
                  Navigator.pop(c);
                  village();
                },
              ),
              if (demo)
                SwitchListTile(
                  value: exercise,
                  title: const Text('Netzausfall üben'),
                  subtitle: const Text(
                    'Simuliert die Dienstprüfung. Nach 60 Sekunden wechselt die Ansicht. Keine Testmeldung wird versendet.',
                  ),
                  onChanged: (v) {
                    Navigator.pop(c);
                    exercise = v;
                    if (mode.checked == null) {
                      mode.record(true, DateTime.now(), coordinating: false);
                    }
                    tick();
                  },
                ),
              if (!local) ...[
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Abmelden'),
                  onTap: () async {
                    Navigator.pop(c);
                    await session!.end();
                    await FirebaseAuth.instance.signOut();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Konto löschen'),
                  onTap: () {
                    Navigator.pop(c);
                    delete();
                  },
                ),
              ],
              const SizedBox(height: 18),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (failure != null) {
      return Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(failure!),
              FilledButton(
                onPressed: open,
                child: const Text('Erneut versuchen'),
              ),
              TextButton(
                onPressed: () => openGuide(context, widget.profile),
                child: const Text('Offline-Hilfekarten'),
              ),
            ],
          ),
        ),
      );
    }
    if (session == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return IndexedStack(
      index: mode.village ? 1 : 0,
      children: [
        if (!widget.guest)
          LendingHome(
            userId: widget.profile,
            name: displayName,
            demo: demo,
            openVillage: village,
            openProfile: profile,
            callBackend: callCloud,
            onInventory: (v) => inventory = v,
            onDemoName: (v) => displayName = v,
          )
        else
          const SizedBox.shrink(),
        if (mode.village)
          Village(session: session!)
        else
          const SizedBox.shrink(),
      ],
    );
  }
}
