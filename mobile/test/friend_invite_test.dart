import 'package:app/lending/core.dart';
import 'package:app/lending/lending.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const code = 'ABCD234567';

  test('Freundescode wird nur im Einladungsentwurf übertragen', () {
    final mail = friendInviteUri(FriendInviteChannel.email, code);
    final whatsapp = friendInviteUri(FriendInviteChannel.whatsapp, code);
    final telegram = friendInviteUri(FriendInviteChannel.telegram, code);
    expect(mail.scheme, 'mailto');
    expect(mail.path, isEmpty);
    expect(mail.queryParameters['subject'], 'Einladung zu RESCUE27');
    expect(mail.queryParameters['body'], contains(code));
    expect(whatsapp.host, 'wa.me');
    expect(whatsapp.path, '/');
    expect(whatsapp.queryParameters['text'], contains(code));
    expect(telegram.scheme, 'tg');
    expect(telegram.host, 'msg_url');
    expect(telegram.queryParameters.values.join(' '), contains(code));
    expect(
      () => friendInviteUri(FriendInviteChannel.email, '$code&to=x'),
      throwsArgumentError,
    );
  });

  testWidgets('Einladungsansicht zeigt die drei Kanäle und den Kopierweg', (
    tester,
  ) async {
    var requests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFriendInvite(
                context,
                create: () async {
                  requests++;
                  return {
                    'code': code,
                    'name': 'Übungsname',
                    'expires': DateTime.now().millisecondsSinceEpoch + 600000,
                  };
                },
                demo: false,
              ),
              child: const Text('Einladung öffnen'),
            ),
          ),
        ),
      ),
    );
    expect(requests, 0);
    await tester.tap(find.text('Einladung öffnen'));
    await tester.pumpAndSettle();
    expect(requests, 1);
    for (final name in [
      'E-Mail',
      'WhatsApp',
      'Telegram',
      'Weitere Apps',
      'Kopieren',
    ]) {
      expect(find.text(name), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });
}
