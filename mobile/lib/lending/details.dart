part of 'lending.dart';

Future<void> _act(
  BuildContext context,
  LendingController c,
  String action,
  Json row, {
  String? uid,
  String? name,
  String? message,
}) async {
  if (c.busy) return;
  await _protect(context, () async {
    await c.act(
      action,
      row,
      peer: uid,
      peerName: name,
      message: message?.trim(),
    );
    if (!context.mounted) return;
    _toast(
      context,
      c.pending(row['deviceId'] ?? row['id'])
          ? 'Noch nicht abgeglichen'
          : switch (action) {
              'request' => 'Anfrage verschickt',
              'return' => 'Wieder da',
              'withdraw' => 'Anfrage zurückgezogen',
              'approve' || 'assign' => 'Ausleihe eingetragen',
              'decline' => 'Anfrage abgelehnt',
              'report' => 'Verwechslung gemeldet',
              'resolve' => 'Ausleihe geklärt',
              _ => 'Gespeichert',
            },
    );
  });
}

Future<void> _edit(
  BuildContext context,
  LendingController c, [
  Json? item,
]) async {
  final saved = await Navigator.push<Json>(
    context,
    MaterialPageRoute(builder: (_) => _Editor(c, item)),
  );
  if (saved == null || !context.mounted) return;
  _toast(
    context,
    '${saved['name']} gespeichert',
    action: SnackBarAction(
      label: 'Etikett drucken',
      onPressed: () {
        if (context.mounted) _showLabels(context, c, [saved]);
      },
    ),
  );
}

class _Editor extends StatefulWidget {
  const _Editor(this.c, this.item);
  final LendingController c;
  final Json? item;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final fields = {
    for (final k in ['name', 'note', 'category', 'place'])
      k: TextEditingController(text: widget.item?[k] ?? ''),
  };
  late int share = widget.item?['share'] ?? widget.c.share;
  late Uint8List? bytes = widget.item == null
      ? null
      : widget.c.photo(widget.item!['id']);
  bool photoChanged = false, saving = false;
  String? error;
  String? operation;
  @override
  void dispose() {
    for (final f in fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    if (fields['name']!.text.trim().isEmpty) {
      setState(() => error = 'Bitte gib einen Gerätenamen ein.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final result = await widget.c.online({
        'action': 'save',
        'opId': operation ??= operationId(),
        if (widget.item != null) ...{
          'id': widget.item!['id'],
          'version': widget.item!['version'],
        },
        for (final e in fields.entries) e.key: e.value.text.trim(),
        'share': share,
        if (photoChanged) 'photo': bytes == null ? '' : base64Encode(bytes!),
      });
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (!connectionFailure(e)) operation = null;
      if (mounted) {
        setState(() {
          saving = false;
          error = describeFailure(e);
        });
      }
    }
  }

  Future<void> pick() async {
    await _protect(context, () async {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        requestFullMetadata: false,
      );
      if (file == null) return;
      final data = await compute(cleanDeviceImage, await file.readAsBytes());
      if (mounted) {
        setState(() {
          bytes = data;
          photoChanged = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.item != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Gerät bearbeiten' : 'Gerät eintragen'),
      ),
      body: ListView(
        padding: _inset,
        children: [
          TextField(
            autofocus: !editing,
            controller: fields['name'],
            textCapitalization: TextCapitalization.sentences,
            maxLength: 100,
            decoration: const InputDecoration(
              labelText: 'Gerätename',
              hintText: 'z. B. Akkuschrauber',
              counterText: '',
            ),
          ),
          _gap,
          if (error != null) ...[
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            _gap,
          ],
          FilledButton.icon(
            onPressed: saving ? null : save,
            icon: const Icon(Icons.check_rounded),
            label: Text(saving ? 'Wird gespeichert …' : 'Speichern'),
          ),
          _largeGap,
          _section('Wenn du magst'),
          if (bytes != null) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: _DeviceArt('', photo: bytes, size: 114),
            ),
            _gap,
          ],
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: saving ? null : pick,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(bytes == null ? 'Foto wählen' : 'Foto ändern'),
              ),
              if (bytes != null ||
                  widget.item?['hasPhoto'] == true && !photoChanged)
                TextButton(
                  onPressed: () => setState(() {
                    bytes = null;
                    photoChanged = true;
                  }),
                  child: const Text('Entfernen'),
                ),
            ],
          ),
          _gap,
          for (final (field, label, max) in [
            ('note', 'Kurze Notiz', 500),
            ('category', 'Kategorie', 60),
            ('place', 'Grober Ort, z. B. Werkstatt', 100),
          ]) ...[
            TextField(
              controller: fields[field],
              maxLines: field == 'note' ? 3 : 1,
              maxLength: max,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: label, counterText: ''),
            ),
            _gap,
          ],
          _ReachField(
            label: 'Wer darf es sehen?',
            value: share,
            from: 0,
            onChange: (v) => setState(() => share = v),
          ),
        ],
      ),
    );
  }
}

class _Detail extends StatefulWidget {
  const _Detail(this.c, this.id);
  final LendingController c;
  final String id;
  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  final message = TextEditingController();
  bool writing = false, checking = true;
  LendingController get c => widget.c;
  @override
  void initState() {
    super.initState();
    c.watch(widget.id).whenComplete(() {
      if (mounted) setState(() => checking = false);
    });
  }

  @override
  void dispose() {
    c.unwatch(widget.id);
    message.dispose();
    super.dispose();
  }

  Future<void> _assign(Json d) async {
    final friend = await showModalBottomSheet<Json>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: _inset,
        children: [
          const Text('Verliehen an …', style: _large),
          _gap,
          if (c.friends.isEmpty)
            const Text('Dafür brauchst du einen bestätigten direkten Freund.'),
          for (final f in c.friends)
            ListTile(
              leading: CircleAvatar(
                child: Text(
                  f['name'].toString().characters.first.toUpperCase(),
                ),
              ),
              title: Text(f['name']),
              onTap: () => Navigator.pop(ctx, f),
            ),
        ],
      ),
    );
    if (mounted && friend != null) {
      await _act(
        context,
        c,
        'assign',
        d,
        uid: friend['id'],
        name: friend['name'],
      );
    }
  }

  Future<void> _menu(String action, Json d) async {
    if (action == 'edit') {
      await _edit(context, c, d);
      return;
    }
    if (action == 'remove') {
      final body = d['loaned'] == true
          ? 'Der Eintrag unter „Ausleihen“ bleibt bis zur Rückgabe erhalten.'
          : 'Dein Gerät und sein Etikett werden entfernt.';
      if (!await _confirm(context, 'Gerät entfernen?', body, 'Entfernen') ||
          !mounted) {
        return;
      }
    }
    if (action == 'replaceCode' &&
        (!await _confirm(
              context,
              'Code ersetzen?',
              'Das bisherige Etikett wird ungültig. Drucke den neuen Code anschließend aus.',
              'Ersetzen',
            ) ||
            !mounted)) {
      return;
    }
    if (action == 'block' &&
        (!await _confirm(
              context,
              '${d['ownerName']} blockieren?',
              'Damit endet auch eine bestehende Freundschaft. Die Rückgabe bleibt möglich.',
              'Blockieren',
            ) ||
            !mounted)) {
      return;
    }
    if (!mounted) return;
    final result = await _protect(
      context,
      () => c.online({
        'action': action,
        if (action == 'block')
          'uid': d['ownerId']
        else ...{
          'id': widget.id,
          'version': d['version'],
        },
      }),
    );
    if (!mounted || result == null) return;
    if (action == 'replaceCode') {
      _toast(context, 'Code ersetzt. Bitte neu drucken.');
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final item = c.device(widget.id);
      final owner = item?['ownerId'] == c.uid;
      final restricted = item?['restricted'] == true;
      final mine = item?['borrowerId'] == c.uid;
      final enabled = !c.busy && !checking && !c.pending(widget.id);
      final conflicts = rows(item?['conflict']);
      return Scaffold(
        appBar: AppBar(
          title: const Text('Gerät'),
          actions: [
            if (item != null && !restricted)
              PopupMenuButton<String>(
                enabled: enabled,
                tooltip: 'Weitere Aktionen',
                onSelected: (value) => _menu(value, item),
                itemBuilder: (_) => [
                  if (owner) ...[
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Bearbeiten'),
                    ),
                    const PopupMenuItem(
                      value: 'replaceCode',
                      child: Text('Code ersetzen'),
                    ),
                    const PopupMenuItem(
                      value: 'remove',
                      child: Text('Entfernen'),
                    ),
                  ] else
                    const PopupMenuItem(
                      value: 'block',
                      child: Text('Person blockieren'),
                    ),
                ],
              ),
          ],
        ),
        body: item == null
            ? Center(
                child: Padding(
                  padding: _inset,
                  child: checking
                      ? const CircularProgressIndicator()
                      : const Text(
                          'Dieses Gerät ist für dich nicht verfügbar.',
                        ),
                ),
              )
            : ListView(
                padding: _inset,
                children: [
                  if (c.offline || c.pending(widget.id)) _SyncNotice(c),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _DeviceArt(
                      item['name'],
                      photo: c.photo(widget.id),
                      size: 148,
                    ),
                  ),
                  _largeGap,
                  Text(item['name'], style: _large),
                  _gap,
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _Status(item, c.uid),
                      Text(_ownerLabel(item, c), style: _body),
                    ],
                  ),
                  _gap,
                  Text('Nr. ${item['number']}', style: _small),
                  if (!restricted) ...[
                    if ((item['note'] ?? '') != '') ...[
                      _gap,
                      Text(item['note'], style: const TextStyle(fontSize: 16)),
                    ],
                    if ((item['place'] ?? '') != '' ||
                        (item['category'] ?? '') != '') ...[
                      _gap,
                      Text(
                        [item['category'], item['place']]
                            .whereType<String>()
                            .where((s) => s.isNotEmpty)
                            .join('  ·  '),
                        style: _body,
                      ),
                    ],
                  ],
                  _largeGap,
                  if (owner) ...[
                    if (conflicts.isNotEmpty)
                      _conflict(context, c, item)
                    else if (item['loaned'] == true) ...[
                      Text(
                        'Gerade bei ${item['borrowerName'] ?? 'einem Freund'}',
                        style: _strong,
                      ),
                      if (item['reported'] == true)
                        const Text(
                          'Verwechslung gemeldet. Bitte kläre den Eintrag.',
                          style: TextStyle(color: _burnt),
                        ),
                      _gap,
                      FilledButton.icon(
                        onPressed: enabled
                            ? () => _act(context, c, 'return', item)
                            : null,
                        icon: const Icon(Icons.check),
                        label: const Text('Wieder da'),
                      ),
                    ] else if (!restricted) ...[
                      for (final req in c.requests.where(
                        (r) => r['deviceId'] == widget.id,
                      ))
                        _RequestCard(req, c),
                      FilledButton.icon(
                        onPressed: enabled ? () => _assign(item) : null,
                        icon: const Icon(Icons.person_add_alt_1_outlined),
                        label: const Text('Verliehen an …'),
                      ),
                    ],
                    if (!restricted && item['code'] != null) ...[
                      _gap,
                      OutlinedButton.icon(
                        onPressed: () => _showLabels(context, c, [item]),
                        icon: const Icon(Icons.print_outlined),
                        label: const Text('Etikett drucken'),
                      ),
                      _gap,
                      ExpansionTile(
                        title: const Text('Gerätecode zeigen'),
                        children: [
                          _qr(
                            deviceTag(item['code']),
                            'Etikett für ${item['name']}',
                          ),
                          _gap,
                        ],
                      ),
                    ],
                  ] else if (mine) ...[
                    Text(
                      item['manual'] == true
                          ? 'Von ${item['ownerName']} eingetragen'
                          : 'Du hast das Gerät von ${item['ownerName']} geliehen.',
                      style: _strong,
                    ),
                    _gap,
                    Text(
                      '${item['ownerName']} vermerkt die Rückgabe.',
                      style: _body,
                    ),
                    if (item['manual'] == true)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: enabled && item['reported'] != true
                              ? () => _act(context, c, 'report', item)
                              : null,
                          child: Text(
                            item['reported'] == true
                                ? 'Irrtum gemeldet'
                                : 'Irrtum melden',
                          ),
                        ),
                      ),
                  ] else if (item['requested'] == true) ...[
                    const Text('Deine Anfrage ist offen.', style: _body),
                    _gap,
                    OutlinedButton(
                      onPressed: enabled
                          ? () => _act(context, c, 'withdraw', item)
                          : null,
                      child: const Text('Anfrage zurückziehen'),
                    ),
                  ] else if (item['loaned'] != true && !restricted) ...[
                    if (writing) ...[
                      TextField(
                        controller: message,
                        autofocus: true,
                        maxLength: 500,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Deine Nachricht',
                          hintText: 'Am Samstag?',
                        ),
                      ),
                      _gap,
                    ],
                    FilledButton.icon(
                      onPressed: enabled
                          ? () => _act(
                              context,
                              c,
                              'request',
                              item,
                              message: message.text,
                            )
                          : null,
                      icon: const Icon(Icons.arrow_forward_rounded),
                      label: const Text('Ausleihen?'),
                    ),
                    if (!writing)
                      TextButton.icon(
                        onPressed: () => setState(() => writing = true),
                        icon: const Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 19,
                        ),
                        label: const Text('Nachricht ergänzen'),
                      ),
                  ] else
                    const Text(
                      'Das Gerät ist derzeit verliehen.',
                      style: _body,
                    ),
                ],
              ),
      );
    },
  );
}

Widget _conflict(BuildContext context, LendingController c, Json d) => _Plate(
  color: _softOrange,
  Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Wer hat das Gerät?', style: _strong),
      _gap,
      const Text(
        'Es gab unterschiedliche Zusagen. Das Gerät bleibt vergeben, bis du die richtige Person auswählst.',
        style: _body,
      ),
      for (final peer in rows(d['conflict'])) ...[
        _gap,
        FilledButton.tonal(
          onPressed: c.busy
              ? null
              : () => _act(
                  context,
                  c,
                  'resolve',
                  d,
                  uid: peer['id'],
                  name: peer['name'],
                ),
          child: Text(peer['name']),
        ),
      ],
    ],
  ),
);

class _RequestCard extends StatelessWidget {
  const _RequestCard(this.r, this.c, {this.open});
  final VoidCallback? open;
  final Json r;
  final LendingController c;
  @override
  Widget build(BuildContext context) {
    final incoming = r['ownerId'] == c.uid;
    final disabled = c.busy || c.pending(r['deviceId']);
    final question = loanQuestion({'name': r['deviceName']});
    return _Plate(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            incoming ? '${r['name']} fragt' : 'Bei ${r['ownerName']} angefragt',
            style: _small,
          ),
          const SizedBox(height: 6),
          Text(incoming ? question : r['deviceName'], style: _strong),
          if (open != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: open,
                icon: const Icon(Icons.inventory_2_outlined, size: 18),
                label: const Text('Gerät ansehen'),
              ),
            ),
          if ((r['message'] ?? '') != '') ...[
            _gap,
            Text(r['message'], style: _body),
          ],
          if (incoming) ...[
            _gap,
            Text(
              'Mit deiner Zusage gilt ${normalize(r['deviceName']).contains('winkelschleifer') ? 'die Flex' : 'das Gerät'} als verliehen.',
              style: _small,
            ),
            _gap,
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton(
                  onPressed: disabled
                      ? null
                      : () => _act(
                          context,
                          c,
                          'approve',
                          r,
                          uid: r['uid'],
                          name: r['name'],
                        ),
                  child: const Text('Klar'),
                ),
                TextButton(
                  onPressed: disabled
                      ? null
                      : () => _act(
                          context,
                          c,
                          'decline',
                          r,
                          uid: r['uid'],
                          name: r['name'],
                        ),
                  child: const Text('Passt gerade nicht'),
                ),
              ],
            ),
          ] else ...[
            _gap,
            if (c.pending(r['deviceId']))
              const Text('Noch nicht abgeglichen', style: _body)
            else
              OutlinedButton(
                onPressed: disabled
                    ? null
                    : () => _act(context, c, 'withdraw', r),
                child: const Text('Zurückziehen'),
              ),
          ],
        ],
      ),
    );
  }
}
