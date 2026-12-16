import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'cloud.dart';

String authMessage(Object e) {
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
  bool create = false, busy = false;
  String? note;
  @override
  void dispose() {
    mail.dispose();
    pass.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> run({bool reset = false}) async {
    if (busy) return;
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
      note = null;
    });
    try {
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
                  if (create)
                    TextField(
                      controller: name,
                      maxLength: 50,
                      decoration: const InputDecoration(
                        labelText: 'Vorname oder Spitzname',
                      ),
                    ),
                  TextField(
                    controller: mail,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(labelText: 'E-Mail'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pass,
                    obscureText: true,
                    onSubmitted: (_) => run(),
                    decoration: const InputDecoration(labelText: 'Passwort'),
                  ),
                  if (note != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(note!),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : run,
                    child: Text(create ? 'Konto erstellen' : 'Anmelden'),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            create = !create;
                            note = null;
                          }),
                    child: Text(
                      create ? 'Zur Anmeldung' : 'Neues Konto erstellen',
                    ),
                  ),
                  if (!create)
                    TextButton(
                      onPressed: busy ? null : () => run(reset: true),
                      child: const Text('Passwort vergessen?'),
                    ),
                ] else
                  const Text(
                    'Die Online-Einrichtung fehlt. Lokale Hilfe und Funk sind zugänglich.',
                  ),
                const Divider(height: 40),
                OutlinedButton.icon(
                  onPressed: widget.guest,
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

Future<bool> deleteRemote(BuildContext context, User user) async {
  String password = '';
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
            TextField(
              autofocus: true,
              onChanged: (v) => password = v,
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
  if (confirmed != true || password.isEmpty) return false;
  await user.reauthenticateWithCredential(
    EmailAuthProvider.credential(email: user.email!, password: password),
  );
  await callCloud({'action': 'deleteAccount'});
  return true;
}
