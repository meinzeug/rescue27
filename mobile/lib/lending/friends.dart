part of 'lending.dart';

Widget _qr(String value, String label) => Center(
  child: ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: QrImageView(
      data: value,
      backgroundColor: Colors.white,
      size: 230,
      padding: const EdgeInsets.all(26),
      semanticsLabel: label,
    ),
  ),
);

class _ReachField extends StatelessWidget {
  const _ReachField({
    required this.label,
    required this.value,
    required this.from,
    required this.onChange,
    this.enabled = true,
  });
  final String label;
  final int value, from;
  final bool enabled;
  final ValueChanged<int> onChange;
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
    key: ValueKey('$label/$value'),
    isExpanded: true,
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    items: [
      for (int i = from; i <= 4; i++)
        DropdownMenuItem(value: i, child: Text(_reach(i))),
    ],
    onChanged: !enabled
        ? null
        : (v) {
            if (v != null) onChange(v);
          },
  );
}

Future<void> _invite(BuildContext ctx, LendingController c) => showFriendInvite(
  ctx,
  create: () => c.online({'action': 'invite'}),
  demo: c.demo,
);

Future<void> showFriendInvite(
  BuildContext ctx, {
  required Future<Json> Function() create,
  required bool demo,
}) async {
  final info = await _protect(ctx, create);
  if (!ctx.mounted || info == null) return;
  final code = info['code'] as String;
  await showModalBottomSheet<void>(
    context: ctx,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => SingleChildScrollView(
      padding: _inset,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Freund einladen', style: _large),
          _gap,
          Text(
            demo
                ? 'Lokale Demo · Wechsle nach dem Kopieren zu einer anderen Person auf diesem Handy.'
                : 'Dein Freund scannt den QR-Code mit RESCUE27 oder gibt den Code unter „Freunde“ ein.',
            style: _body,
            textAlign: TextAlign.center,
          ),
          _gap,
          _qr(inviteTag(code), 'Einladung von ${info['name']}'),
          _gap,
          SelectableText(
            '${code.substring(0, 5)} ${code.substring(5)}',
            style: _strong.copyWith(fontSize: 24, letterSpacing: 2),
          ),
          const SizedBox(height: 6),
          Text(
            'Einmal gültig bis ${shortTime(info['expires'])} Uhr',
            style: _small,
          ),
          if (!demo) ...[
            _gap,
            const Text(
              'Teile den Code nur privat. Wähle die Person und sende die Einladung selbst.',
              style: _small,
              textAlign: TextAlign.center,
            ),
          ],
          _largeGap,
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 9,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  if (context.mounted) {
                    Navigator.pop(context);
                    _toast(ctx, 'Freundescode kopiert');
                  }
                },
                icon: const Icon(Icons.copy_rounded, size: 19),
                label: const Text('Kopieren'),
              ),
              if (!demo)
                for (final (channel, icon, label) in [
                  (FriendInviteChannel.email, Icons.mail_outline, 'E-Mail'),
                  (
                    FriendInviteChannel.whatsapp,
                    Icons.chat_outlined,
                    'WhatsApp',
                  ),
                  (
                    FriendInviteChannel.telegram,
                    Icons.send_outlined,
                    'Telegram',
                  ),
                ])
                  OutlinedButton.icon(
                    onPressed: () async {
                      var opened = false;
                      try {
                        opened = await launchUrl(
                          friendInviteUri(channel, code),
                          mode: channel == FriendInviteChannel.whatsapp
                              ? LaunchMode.externalNonBrowserApplication
                              : LaunchMode.externalApplication,
                        );
                      } catch (_) {
                        // Keep the code and the regular Android share sheet available.
                      }
                      if (!opened && context.mounted) {
                        _toast(
                          context,
                          '$label konnte nicht geöffnet werden. Nutze „Weitere Apps“ oder „Kopieren“.',
                        );
                      }
                    },
                    icon: Icon(icon, size: 19),
                    label: Text(label),
                  ),
              if (!demo)
                Builder(
                  builder: (origin) => FilledButton.icon(
                    onPressed: () => _protect(context, () {
                      final box = origin.findRenderObject() as RenderBox;
                      return SharePlus.instance.share(
                        ShareParams(
                          text: invitationText(code, demo: demo),
                          sharePositionOrigin:
                              box.localToGlobal(Offset.zero) & box.size,
                        ),
                      );
                    }),
                    icon: const Icon(Icons.ios_share_rounded, size: 19),
                    label: const Text('Weitere Apps'),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

Future<void> _accept(
  BuildContext ctx,
  LendingController c,
  String input,
) async {
  final code = parseInvite(input);
  if (code == null) {
    _toast(ctx, 'Bitte prüfe den zehnstelligen Freundescode.');
    return;
  }
  final result = await _protect(
    ctx,
    () => c.online({'action': 'preview', 'code': code}),
  );
  if (result == null || !ctx.mounted) return;
  if (!await _confirm(
        ctx,
        'Einladung von ${result['name']}',
        'Ihr werdet direkte Freunde und könnt eure freigegebenen Geräte sehen.',
        'Annehmen',
      ) ||
      !ctx.mounted) {
    return;
  }
  final accepted = await _protect(
    ctx,
    () => c.online({'action': 'accept', 'code': code}),
  );
  if (accepted != null && ctx.mounted) {
    _toast(ctx, 'Du bist jetzt mit ${accepted['name']} befreundet.');
  }
}

Future<void> _enterCode(BuildContext ctx, LendingController c) async {
  String value = '';
  final result = await showDialog<String>(
    context: ctx,
    builder: (context) => AlertDialog(
      title: const Text('Freundescode eingeben'),
      content: TextField(
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        onChanged: (v) => value = v,
        onSubmitted: (v) => Navigator.pop(context, v),
        decoration: const InputDecoration(
          hintText: '10 Zeichen',
          labelText: 'Einladungscode',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, value),
          child: const Text('Weiter'),
        ),
      ],
    ),
  );
  if (ctx.mounted && result != null) await _accept(ctx, c, result);
}

class _Friends extends StatelessWidget {
  const _Friends(this.c, this.scan, this.openVillage);
  final LendingController c;
  final VoidCallback scan, openVillage;
  @override
  Widget build(BuildContext context) {
    Future<void> update(Json data) =>
        _protect(context, () => c.online({'action': 'profile', ...data}));
    Future<void> alter(String action, Json f) async {
      final block = action == 'block';
      final label = block ? 'Blockieren' : 'Entfernen';
      if (action != 'unblock' &&
          !await _confirm(
            context,
            '${f['name']} ${label.toLowerCase()}?',
            block
                ? 'Ihr findet euch auch über andere Freunde nicht mehr. Die Rückgabe bleibt möglich.'
                : 'Die direkte Freundschaft endet für euch beide. Die Rückgabe bleibt möglich.',
            label,
          )) {
        return;
      }
      if (context.mounted) {
        await _protect(
          context,
          () => c.online({'action': action, 'uid': f['id']}),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Freunde', style: _large),
        _largeGap,
        FilledButton.icon(
          onPressed: c.busy ? null : () => _invite(context, c),
          icon: const Icon(Icons.person_add_alt_1_outlined),
          label: const Text('Freund einladen'),
        ),
        _gap,
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: () => _enterCode(context, c),
              icon: const Icon(Icons.keyboard_alt_outlined),
              label: const Text('Code eingeben'),
            ),
            OutlinedButton.icon(
              onPressed: scan,
              icon: const Icon(Icons.qr_code_scanner_rounded),
              label: const Text('Scannen'),
            ),
          ],
        ),
        _largeGap,
        _section('Direkte Freunde · ${c.friends.length}'),
        if (c.friends.isEmpty)
          _empty(
            Icons.people_alt_outlined,
            'Dein Freundeskreis',
            'Mit einer Einladung verbindet ihr euch direkt. Dein Adressbuch bleibt privat.',
          ),
        for (final f in c.friends)
          _Plate(
            padding: 4,
            ListTile(
              leading: CircleAvatar(
                backgroundColor: _mist,
                foregroundColor: _forest,
                child: Text(
                  f['name'].toString().characters.first.toUpperCase(),
                ),
              ),
              title: Text(f['name'], style: _strong),
              subtitle: Text(
                CallAccess.of(context)?.gateway == null
                    ? 'Geräte und Ausleihen öffnen'
                    : 'Geräte, Ausleihen und Anruf',
                style: _small,
              ),
              onTap: () => contactActions(
                context,
                id: f['id'],
                name: f['name'],
                local: false,
                details: (sheet) => ListenableBuilder(
                  listenable: c,
                  builder: (_, _) {
                    final devices = <String, Json>{
                      for (final d in [...c.results, ...c.loans])
                        if (d['ownerId'] == f['id'] ||
                            d['borrowerId'] == f['id'])
                          d['id']: d,
                    };
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Sichtbare Geräte · ${devices.length}',
                          style: _strong,
                        ),
                        const Text(
                          'Aus deinen aktuellen Suchergebnissen und Ausleihen.',
                          style: _small,
                        ),
                        for (final device in devices.values)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(device['name']),
                            subtitle: Text(
                              device['loaned'] == true
                                  ? 'Ausgeliehen'
                                  : 'Gerät ansehen',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () {
                              Navigator.pop(sheet);
                              Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => _Detail(c, device['id']),
                                ),
                              );
                            },
                          ),
                      ],
                    );
                  },
                ),
              ),
              trailing: PopupMenuButton<String>(
                tooltip: 'Freundschaft verwalten',
                onSelected: (action) => alter(action, f),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'removeFriend',
                    child: Text('Freund entfernen'),
                  ),
                  PopupMenuItem(value: 'block', child: Text('Blockieren')),
                ],
              ),
            ),
          ),
        _gap,
        _Plate(
          padding: 4,
          ExpansionTile(
            leading: const Icon(Icons.tune_rounded),
            title: const Text('Freundeskreis', style: _strong),
            subtitle: const Text(
              'Suche, Freigabe und Vermittlung',
              style: _small,
            ),
            childrenPadding: const EdgeInsets.all(14),
            children: [
              _ReachField(
                label: 'Suchweite',
                value: c.depth,
                from: 1,
                onChange: (v) => update({'depth': v}),
                enabled: !c.busy,
              ),
              _largeGap,
              _ReachField(
                label: 'Neue Geräte freigeben für',
                value: c.share,
                from: 0,
                onChange: (v) => update({'share': v}),
                enabled: !c.busy,
              ),
              _gap,
              const Text(
                'Bestehende Geräte behalten ihre eigene Freigabe.',
                style: _small,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: c.relay,
                onChanged: c.busy ? null : (v) => update({'relay': v}),
                title: const Text('Über mich finden', style: _strong),
              ),
              const Text(
                'Sind Ben und Carla mit dir befreundet, können sie sich mit deiner Zustimmung über dich finden. Dafür müssen ihre Suchweite und Freigabe passen. Deine Freundesliste bleibt privat.',
                style: _body,
              ),
              if (c.blocked.isNotEmpty) ...[
                _section('Blockiert'),
                for (final f in c.blocked)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(f['name']),
                    trailing: TextButton(
                      onPressed: () => alter('unblock', f),
                      child: const Text('Freigeben'),
                    ),
                  ),
              ],
            ],
          ),
        ),
        _Plate(
          tap: openVillage,
          color: _mist,
          const Row(
            children: [
              Icon(Icons.holiday_village_outlined, size: 31, color: _forest),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Mein Dorf', style: _strong),
                    Text(
                      'Freunde für gegenseitige Hilfe auswählen',
                      style: _small,
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_rounded, color: _forest),
            ],
          ),
        ),
      ],
    );
  }
}
