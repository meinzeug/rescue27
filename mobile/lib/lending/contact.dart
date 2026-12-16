import 'dart:async';
import 'package:flutter/material.dart';
import '../calls/view.dart';

/// Open only a contact selected by the user. Local QR identities and online
/// friend identities are separate, even when their display names match.
Future<void> contactActions(
  BuildContext context, {
  required String id,
  required String name,
  required bool local,
  required Widget Function(BuildContext) details,
}) async {
  final phone = CallAccess.of(context);
  if (!local && phone?.gateway != null) unawaited(phone!.loadFriends());
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(name, style: Theme.of(sheet).textTheme.titleLarge),
              ),
              IconButton(
                tooltip: 'Schließen',
                onPressed: () => Navigator.pop(sheet),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Text(local ? 'Bestätigter Funkkontakt' : 'Direkte Freundschaft'),
          if (phone != null && (local || phone.gateway != null))
            ListenableBuilder(
              listenable: phone,
              builder: (_, _) {
                final person = (local ? phone.peers : phone.friends)
                    .where((p) => p.id == id)
                    .firstOrNull;
                if (!local && phone.loading) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: LinearProgressIndicator(),
                  );
                }
                final route = person == null ? null : phone.transport(person);
                if (person == null || route == null) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          local
                              ? 'Zum Telefonieren braucht ihr eine direkte Verbindung. Eine Nachricht kannst du auch offline schreiben.'
                              : 'Diese Person ist gerade nicht für einen Anruf erreichbar.',
                        ),
                        if (!local)
                          TextButton.icon(
                            onPressed: phone.loadFriends,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Erneut prüfen'),
                          ),
                      ],
                    ),
                  );
                }
                void dial(bool video) {
                  if (phone.busy ||
                      phone.transport(person) == null ||
                      (video && !phone.withVideo(person))) {
                    return;
                  }
                  Navigator.pop(sheet);
                  phone.dial(person, video: video);
                }

                return Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Über $route · Nur live, kein Notruf'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: phone.busy ? null : () => dial(false),
                            icon: const Icon(Icons.call_outlined),
                            label: const Text('Anrufen'),
                          ),
                          if (phone.withVideo(person))
                            OutlinedButton.icon(
                              onPressed: phone.busy ? null : () => dial(true),
                              icon: const Icon(Icons.videocam_outlined),
                              label: const Text('Videoanruf'),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          const Divider(height: 24),
          details(sheet),
        ],
      ),
    ),
  );
}
