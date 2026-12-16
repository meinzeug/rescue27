import 'dart:async';
import 'dart:math';
import 'dart:io' show Platform;
import 'calls/service.dart';
import 'calls/view.dart';
import 'family/controller.dart';
import 'energy/feed.dart';
import 'family/access.dart';
import 'package:app_links/app_links.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'auth.dart';
import 'preparedness/sync.dart';
import 'preparedness/handbook.dart';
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
    if ((appFlavor == 'dorf') != dorf || dorf && (demo || localBackend)) {
      throw StateError('Die Dorf-Variante benötigt ausschließlich DORF=true.');
    }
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
  static const _preloadEnergy = appFlavor == 'dorf' && dorf && !demo && !localBackend;
  bool guest = false;
  User? user;
  StreamSubscription<User?>? auth;
  StreamSubscription<Uri>? links;
  void _serverChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    if (_preloadEnergy) EnergyFeed.shared.start();
    if (widget.connected) {
      if (dorf) {
        dorfServer.addListener(_serverChanged);
      } else {
        user = FirebaseAuth.instance.currentUser;
        auth = FirebaseAuth.instance.authStateChanges().listen((u) {
          if (mounted) setState(() => user = u);
        });
      }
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
    if (_preloadEnergy) EnergyFeed.shared.stop();
    if (dorf) dorfServer.removeListener(_serverChanged);
    auth?.cancel();
    links?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final serverUser = dorf && widget.connected ? dorfServer.user : null;
    final id = guest
        ? 'guest'
        : demo
        ? 'demo'
        : serverUser?.uid ?? user?.uid;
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
              serverUser: guest ? null : serverUser,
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
    this.serverUser,
    required this.guest,
    required this.exitGuest,
  });
  final String profile;
  final User? user;
  final DorfUser? serverUser;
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
  late final Gateway gateway = gatewayFor(widget.profile);
  PantrySync? pantry;
  CallService? calls;
  FamilyController? family;
  int _familyTicks = 0;
  Future<void>? _pantryWork;
  bool _verified = false;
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
      displayName =
          widget.serverUser?.name ??
          widget.user?.displayName ??
          (demo ? 'Alex' : 'Gast');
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
      // A broken pantry snapshot must never prevent access to the village.
      try {
        await PantryStore.read(widget.profile);
      } catch (_) {}
      if (!mounted) return;
      final service = await MeshService.open(
        profile: widget.profile,
        name: alias,
      );
      if (!mounted) {
        service.dispose();
        return;
      }
      if (!local) {
        mail = Mailbox(widget.profile, service, gateway);
        await mail!.read();
        if (!mounted) {
          service.dispose();
          return;
        }
        if (dorf && widget.serverUser != null) {
          pantry?.dispose();
          pantry = PantrySync(widget.profile, gateway);
          unawaited(_syncPantry());
        }
      }
      final s = VillageSession(
        profile: widget.profile,
        alias: alias,
        mesh: service,
        mail: mail,
        mode: mode,
        inventory: () => [
          ...inventory,
          ...PantryStore.equipment(widget.profile),
        ],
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
      if (Platform.isAndroid) {
        calls?.dispose();
        final remote = dorf && widget.serverUser != null && !local;
        final phone = CallService(
          service,
          gateway: remote ? gateway : null,
          socketFactory: remote
              ? () => dorfServer.connectCalls(widget.profile)
              : null,
        );
        calls = phone;
        phone.present = (call) {
          if (!mounted || calls != phone) return;
          unawaited(showCall(context, phone, call));
        };
      }
      family?.dispose();
      final households = FamilyController(
        widget.profile,
        service,
        gateway: dorf && widget.serverUser != null && !local ? gateway : null,
        paused: () => !foreground || calls?.busy == true,
      );
      family = households;
      try {
        await households.open();
      } catch (_) {
        households.dispose();
        family = null;
      }
      if (!mounted) {
        service.dispose();
        return;
      }
      setState(() {
        mesh = service;
        session = s;
        failure = null;
      });
      await s.resumeRadio();
      if (!mounted) return;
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
      calls?.foreground(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      calls?.foreground(false);
    }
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
    family?.dispose();
    calls?.dispose();
    pantry?.dispose();
    mail?.bridge.close();
    if (mail != null) mail!.closed = true;
    if (mesh != null) LocationSharing.detach(mesh!);
    mesh?.dispose();
    super.dispose();
  }

  Future<void> _syncPantry() =>
      _pantryWork ??= _syncOnce().whenComplete(() => _pantryWork = null);

  Future<void> _syncOnce() async {
    try {
      await pantry?.sync();
    } catch (_) {
      // Offline changes remain in the local pantry for the next successful poll.
    }
  }

  void refresh() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {});
  }

  Future<void> tick() async {
    if (checking || mesh == null || leaving || calls?.busy == true) return;
    if (!foreground) {
      if (mesh!.backgroundActive && mail != null) {
        unawaited(mail!.sync());
      }
      return;
    }
    checking = true;
    try {
      final ok = local ? !exercise : await probe(gateway);
      if (!mounted || !foreground || leaving) return;
      if (!ok) _verified = false;
      if (dorf && !local && ok && !_verified) {
        try {
          await dorfServer.verify(widget.profile);
          _verified = true;
        } on ServerFailure {
          // A lost connection preserves the cached profile. An authoritative
          // rejection invalidates the session and rebuilds the login screen.
          return;
        }
        if (!mounted || !foreground || leaving) return;
      }
      if (family != null && (!ok || _familyTicks++ % 6 == 0)) {
        if (ok) {
          unawaited(family!.refresh());
        } else {
          family!.disconnected();
        }
      }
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
        if (pantry != null) unawaited(_syncPantry());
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

  Future<void> _eraseLocal() async {
    leaving = true;
    timer?.cancel();
    await family?.erase();
    family = null;
    calls?.dispose();
    calls = null;
    pantry?.dispose();
    pantry = null;
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    LocationSharing.detach(mesh!);
    await mail?.erase();
    if (mounted) setState(() => session = null);
    await mesh!.erase();
    await TeamDesk.erase(widget.profile);
    await LendingController.erase(widget.profile);
    await PlacesPage.erase(widget.profile);
    await PantryStore.erase(widget.profile);
    await HandbookScreen.erase(widget.profile);
    for (final k in ['alias', 'manual', 'auto', 'radio']) {
      await vault.delete(key: '$pref$k');
    }
  }

  Future<void> delete() async {
    if (leaving) return;
    try {
      await deleteRemote(context, widget.user, _eraseLocal);
    } catch (e) {
      if (mounted) {
        notice(
          context,
          e is ServerFailure
              ? e.message
              : 'Löschen nicht abgeschlossen. Prüfe Verbindung und Passwort.',
        );
      }
    }
  }

  Future<void> signOut() async {
    if (leaving) return;
    leaving = true;
    try {
      await session?.end();
    } catch (_) {
      // A failing storage or network operation must not block local logout.
    }
    try {
      if (dorf) {
        await dorfServer.signOut();
      } else {
        await FirebaseAuth.instance.signOut();
      }
    } catch (_) {
      if (mounted) {
        notice(context, 'Abmeldung fehlgeschlagen. Bitte erneut versuchen.');
      }
    } finally {
      leaving = false;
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
                      : widget.serverUser != null
                      ? '${widget.serverUser!.username} · rescue.dorfspy.de'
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
                    await signOut();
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
              PreparednessLinks(widget.profile),
              const SizedBox(height: 18),
              Text(failure!),
              FilledButton(
                onPressed: open,
                child: const Text('Erneut versuchen'),
              ),
              if (!local)
                TextButton(onPressed: signOut, child: const Text('Abmelden')),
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
    return FamilyAccess(
      family: family,
      child: CallAccess(
        service: calls,
        child: IndexedStack(
          index: mode.village ? 1 : 0,
          children: [
            if (!widget.guest)
              LendingHome(
                active: !mode.village,
                userId: widget.profile,
                name: displayName,
                demo: demo,
                openVillage: village,
                openProfile: profile,
                callBackend: gateway,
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
        ),
      ),
    );
  }
}
