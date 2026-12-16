import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'cloud.dart';
import 'preparedness/handbook.dart';

String authMessage(Object e) {
  if (e is ServerFailure) return e.message;
  if (e is FirebaseAuthException) {
    return switch (e.code) {
      'weak-password' => 'Wähle ein längeres Passwort.',
      'invalid-email' => 'Bitte prüfe deine E-Mail-Adresse.',
      'email-already-in-use' =>
        'E-Mail bereits vergeben. Melde dich an oder setze das Passwort zurück.',
      'network-request-failed' => 'Keine Verbindung zum Anmeldedienst.',
      'too-many-requests' => 'Zu viele Versuche. Bitte warte etwas.',
      _ => 'Anmeldung fehlgeschlagen. Prüfe E-Mail und Passwort.',
    };
  }
  return 'Der Dienst ist gerade nicht erreichbar.';
}

class Login extends StatefulWidget {
  const Login({super.key, required this.guest, required this.connected});
  final VoidCallback guest;
  final bool connected;
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final mail = TextEditingController(),
      pass = TextEditingController(),
      name = TextEditingController();
  bool create = false, busy = false, googleBusy = false, googleNote = false;
  String? note;
  @override
  void dispose() {
    mail.dispose();
    pass.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> _google() async {
    if (busy || !dorf) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = googleBusy = googleNote = true;
      note = null;
    });
    try {
      await dorfServer.signInWithGoogle();
    } catch (e) {
      note = authMessage(e);
    } finally {
      if (mounted) setState(() => busy = googleBusy = false);
    }
  }

  Future<void> run({bool reset = false}) async {
    if (busy || (dorf && reset)) return;
    final email = mail.text.trim(),
        alias = name.text.trim(),
        password = pass.text;
    if (email.isEmpty ||
        !reset && (password.isEmpty || create && alias.isEmpty)) {
      setState(() => note = 'Bitte fülle die Felder aus.');
      return;
    }
    setState(() {
      busy = true;
      googleNote = false;
      note = null;
    });
    try {
      if (dorf) {
        await dorfServer.signIn(
          username: email,
          password: password,
          name: create ? alias : null,
        );
        return;
      }
      final auth = FirebaseAuth.instance;
      if (reset) {
        await auth.sendPasswordResetEmail(email: email);
        note = 'Falls ein Konto besteht, erhältst du eine E-Mail.';
      } else if (create) {
        final result = await auth.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
        await result.user!.updateDisplayName(alias);
        await callCloud({'action': 'profile', 'name': alias});
      } else {
        await auth.signInWithEmailAndPassword(email: email, password: password);
      }
    } catch (e) {
      note = authMessage(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'RESCUE27',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 32),
                Text(
                  create ? 'Neu dabei' : 'Willkommen zurück',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Geräte im Freundeskreis teilen und vor Ort zusammenhelfen.',
                ),
                const SizedBox(height: 20),
                if (widget.connected) ...[
                  if (dorf) ...[
                    const Text(
                      'Konto auf rescue.dorfspy.de. Nach der ersten Anmeldung kannst du dein Profil auch offline öffnen.',
                    ),
                    if (!kIsWeb &&
                        defaultTargetPlatform == TargetPlatform.android) ...[
                      const SizedBox(height: 16),
                      _GoogleButton(onTap: busy ? null : _google),
                      const SizedBox(height: 7),
                      Text(
                        googleBusy
                            ? 'Google-Konto wird bestätigt …'
                            : 'Beim ersten Mal entsteht ein eigenes RESCUE27-Konto. Ein bestehendes Passwortkonto bleibt getrennt.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (note != null && !busy && googleNote)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(note!),
                          ),
                        ),
                      const SizedBox(height: 16),
                      const Row(
                        children: [
                          Expanded(child: Divider()),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 10),
                            child: Text('oder'),
                          ),
                          Expanded(child: Divider()),
                        ],
                      ),
                    ],
                    if (dorfServer.notice != null && note == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(dorfServer.notice!),
                      ),
                    const SizedBox(height: 16),
                  ],
                  if (create)
                    TextField(
                      enabled: !busy,
                      controller: name,
                      maxLength: 50,
                      decoration: const InputDecoration(
                        labelText: 'Vorname oder Spitzname',
                      ),
                    ),
                  TextField(
                    controller: mail,
                    enabled: !busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: dorf
                        ? TextInputType.text
                        : TextInputType.emailAddress,
                    autofillHints: const [
                      dorf ? AutofillHints.username : AutofillHints.email,
                    ],
                    decoration: InputDecoration(
                      labelText: dorf ? 'Benutzername' : 'E-Mail',
                      helperMaxLines: 3,
                      helperText: dorf && create
                          ? '3–40 Zeichen, a–z, 0–9, Punkt, Unterstrich oder Bindestrich. Beginne mit Buchstabe oder Zahl.'
                          : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pass,
                    enabled: !busy,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    autofillHints: [
                      create
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
                    ],
                    onSubmitted: (_) => run(),
                    decoration: InputDecoration(
                      labelText: 'Passwort',
                      helperMaxLines: 3,
                      helperText: dorf && create
                          ? '12–128 Zeichen, Leerzeichen erlaubt. Bewahre das Passwort sicher auf. Es gibt keine Wiederherstellung per E-Mail.'
                          : null,
                    ),
                  ),
                  if (note != null && !googleNote)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(note!),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : run,
                    child: Text(
                      busy && !googleBusy
                          ? 'Bitte warten …'
                          : create
                          ? 'Konto erstellen'
                          : 'Anmelden',
                    ),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            create = !create;
                            pass.clear();
                            note = null;
                          }),
                    child: Text(
                      create ? 'Zur Anmeldung' : 'Neues Konto erstellen',
                    ),
                  ),
                  if (!create && !dorf)
                    TextButton(
                      onPressed: busy ? null : () => run(reset: true),
                      child: const Text('Passwort vergessen?'),
                    ),
                ] else
                  const Text(
                    'Die Online-Einrichtung fehlt. Lokale Hilfe und Funk sind zugänglich.',
                  ),
                const Divider(height: 40),
                const PreparednessLinks('guest'),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: busy ? null : widget.guest,
                  icon: const Icon(Icons.cell_tower),
                  label: const Text('Dorfmodus ohne Anmeldung'),
                ),
                const Text(
                  'Lokale Kontakte bleiben auf diesem Handy im Gastprofil.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

// Official Android light button asset from the Google Identity branding
// bundle. Show its original 20 dp mark inside the localized native button.
class _GoogleButton extends StatelessWidget {
  const _GoogleButton({required this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      foregroundColor: const Color(0xff1f1f1f),
      backgroundColor: Colors.white,
      side: const BorderSide(color: Color(0xff747775)),
      shape: const StadiumBorder(),
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      textStyle: const TextStyle(
        fontFamily: 'Google Sans',
        fontFamilyFallback: ['Roboto'],
        fontSize: 14,
        fontWeight: FontWeight.w500,
        height: 20 / 14,
      ),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ClipRect(
          child: Align(
            widthFactor: .5,
            heightFactor: .5,
            child: Image.asset(
              'assets/google-signin.png',
              width: 40,
              height: 40,
              excludeFromSemantics: true,
            ),
          ),
        ),
        const SizedBox(width: 10),
        const Flexible(
          child: Text('Mit Google fortfahren', textAlign: TextAlign.center),
        ),
      ],
    ),
  );
}

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String description,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Future<bool> deleteRemote(
  BuildContext context,
  User? user,
  Future<void> Function() eraseLocal,
) async {
  String password = '';
  final google = dorf && dorfServer.user?.google == true;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Konto endgültig löschen?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Deine Geräte, Freundschaften und die Daten dieses Profils auf diesem Handy werden gelöscht. Bereits zugestellte Nachrichten können bei Freunden verbleiben.',
            ),
            if (google) ...[
              const SizedBox(height: 14),
              const Text(
                'Bestätige die Löschung im nächsten Schritt mit deinem bisherigen Google-Konto. Dein Google-Konto bleibt bestehen.',
              ),
            ] else
              TextField(
                autofocus: true,
                onChanged: (v) => password = v,
                autocorrect: false,
                enableSuggestions: false,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Passwort bestätigen',
                ),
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
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Endgültig löschen'),
        ),
      ],
    ),
  );
  if (confirmed != true || (!google && password.isEmpty)) return false;
  if (dorf) {
    await dorfServer.deleteAccount(password, eraseLocal);
    return true;
  }
  await user!.reauthenticateWithCredential(
    EmailAuthProvider.credential(email: user.email!, password: password),
  );
  await callCloud({'action': 'deleteAccount'});
  await eraseLocal();
  await FirebaseAuth.instance.signOut();
  return true;
}
