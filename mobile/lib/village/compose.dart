part of 'village.dart';

void _compose(
  BuildContext c,
  VillageSession s,
  String kind, {
  String? target,
  MeshEvent? old,
  String? initial,
}) {
  _push(
    c,
    _Compose(
      session: s,
      kind: kind,
      target: target,
      old: old,
      initial: initial,
    ),
  );
}

class _Compose extends StatefulWidget {
  const _Compose({
    required this.session,
    required this.kind,
    this.target,
    this.old,
    this.initial,
  });
  final VillageSession session;
  final String kind;
  final String? target, initial;
  final MeshEvent? old;
  @override
  State<_Compose> createState() => _ComposeState();
}

class _ComposeState extends State<_Compose> {
  VillageSession get s => widget.session;
  MeshService get m => s.mesh;
  String get kind => widget.kind;
  bool busy = false;
  late bool urgent = kind == 'urgent';
  late final targets = <String>{?widget.target, ?widget.old?.recipient};
  final source = TextEditingController();
  late final text = TextEditingController(
    text: widget.old != null
        ? content(widget.old!)
        : widget.initial ??
              switch (kind) {
                'safe' => 'Mir geht’s gut.',
                'test' =>
                  'OFFLINE-TEST #${m.testsSent + 1} · Bitte kurz antworten. Keine echte Hilfsanfrage.',
                'role' =>
                  'Überblick behalten und offene Bitten zusammenfassen.',
                _ => '',
              },
  );
  late final String initialText;
  @override
  void initState() {
    super.initState();
    initialText = text.text;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) quickExitChecks[route] = _mayLeave;
  }

  Future<bool> _mayLeave() async {
    if (!mounted || busy) return false;
    if (text.text == initialText && source.text.trim().isEmpty) return true;
    return confirmAction(
      context,
      'Entwurf verwerfen?',
      'Beim Wechsel geht der ungesendete Text verloren.',
      'Verwerfen',
    );
  }

  @override
  void dispose() {
    text.dispose();
    source.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (targets.isEmpty || busy) return;
    if (text.text.trim().isEmpty ||
        kind == 'radio' && source.text.trim().isEmpty) {
      notice(
        context,
        'Bitte ergänze die Nachricht und ggf. Sender und Uhrzeit.',
      );
      return;
    }
    setState(() => busy = true);
    final old = widget.old;
    await _protect(context, () async {
      final body = kind == 'radio'
          ? 'Weitergesagt · ${source.text.trim()}\n${text.text.trim()}'
          : text.text.trim();
      await m.send(
        recipients: targets,
        kind: urgent ? 'urgent' : (kind == 'urgent' ? 'help' : kind),
        data: {'text': body},
        id: old?.id,
        version: (old?.version ?? 0) + 1,
        ttl: kind == 'test'
            ? const Duration(minutes: 30)
            : tasks.contains(kind) || kind == 'offer'
            ? const Duration(hours: 6)
            : kind == 'message'
            ? const Duration(days: 7)
            : const Duration(hours: 24),
      );
      if (!mounted) return;
      notice(
        context,
        'Verschlüsselt gespeichert · ${targets.length} Empfänger',
      );
      Navigator.pop(context);
      if (kind != 'test') unawaited(s.mail?.sync());
    });
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.old == null ? kinds[kind]! : 'Meldung aktualisieren'),
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: m,
        builder: (c, _) => ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
          children: [
            if (kind == 'help' || kind == 'urgent') ...[
              _box([
                const Text(
                  'Geht nur an ausgewählte Freunde',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                ),
                const Text(
                  'Keine Verbindung zur Leitstelle. Bei Brand oder medizinischem Notfall sofort 112 versuchen.',
                ),
                _emergency(context),
              ], color: const Color(0xffffefdf)),
              if (widget.old == null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: urgent,
                  onChanged: (v) => setState(() => urgent = v),
                  title: const Text('Als dringend kennzeichnen'),
                ),
              Wrap(
                spacing: 6,
                children: [
                  for (final sample in [
                    'Handyakku fast leer',
                    'Brauche Trinkwasser',
                    'Suche eine Decke',
                  ])
                    ActionChip(
                      label: Text(sample),
                      onPressed: () => text.text = sample,
                    ),
                ],
              ),
            ],
            if (kind == 'role') ...[
              const Text(
                'Eine freiwillige Aufgabe, ohne amtliche Befugnisse. Nur ausdrücklich verfügbare Personen anfragen.',
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final r in [
                    'Überblick',
                    'Nachrichten',
                    'Versorgung',
                    'Vertretung',
                  ])
                    ActionChip(
                      label: Text(r),
                      onPressed: () =>
                          text.text = 'Kannst du die Rolle „$r“ übernehmen?',
                    ),
                ],
              ),
            ],
            if (kind == 'radio')
              TextField(
                controller: source,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Sender und Uhrzeit',
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: text,
              minLines: 2,
              maxLines: 5,
              maxLength: 500,
              readOnly: kind == 'test',
              decoration: InputDecoration(
                labelText: kind == 'offer'
                    ? 'Was kannst du gerade anbieten?'
                    : 'Deine Nachricht',
                alignLabelWithHint: true,
              ),
            ),
            _title('Wer soll das bekommen?'),
            if (widget.old == null && tasks.contains(kind))
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: text,
                builder: (c, v, _) {
                  final volunteer = Coordination(m).volunteer(v.text);
                  if (volunteer == null) return const SizedBox.shrink();
                  return _box([
                    Text(
                      'Vorschlag · ${volunteer.peer.name}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(volunteer.why),
                    TextButton(
                      onPressed: busy || targets.contains(volunteer.peer.id)
                          ? null
                          : () =>
                                setState(() => targets.add(volunteer.peer.id)),
                      child: Text(
                        targets.contains(volunteer.peer.id)
                            ? 'Ausgewählt'
                            : 'Auswählen',
                      ),
                    ),
                  ], color: _mint);
                },
              ),
            if (m.peers.isEmpty)
              _box([
                const Text(
                  'Noch kein bestätigtes Handy. Du kannst einen Kontakt direkt vor Ort verbinden.',
                ),
                TextButton(
                  onPressed: () => _pair(context, s),
                  child: const Text('Handys verbinden'),
                ),
              ]),
            for (final p in m.peers.where(
              (p) => widget.old == null || p.id == widget.old?.recipient,
            ))
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: targets.contains(p.id),
                onChanged: widget.old != null || busy
                    ? null
                    : (v) => setState(() {
                        if (v == true) {
                          targets.add(p.id);
                        } else {
                          targets.remove(p.id);
                        }
                      }),
                title: Text(p.name),
                subtitle: Text('${_seen(p)} · ${p.fingerprint}', style: _small),
              ),
            Text(
              kind == 'test'
                  ? 'Nur über lokale Funkwege. Gültig für 30 Minuten.'
                  : tasks.contains(kind) || kind == 'offer'
                  ? 'Gültig für 6 Stunden. Eine Zusage kannst du im gewählten Kreis mit Vornamen bestätigen.'
                  : 'Gültig für ${kind == 'message' ? '7 Tage' : '24 Stunden'}. Jeder Empfänger erhält eine eigene verschlüsselte Kopie.',
              style: _small,
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: busy || targets.isEmpty ? null : send,
              icon: const Icon(Icons.send_outlined),
              label: Text(
                targets.isEmpty
                    ? 'Empfänger auswählen'
                    : 'An ${targets.length} senden',
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _withdraw(BuildContext c, MeshService m, MeshEvent e) async {
  if (!await confirmAction(
    c,
    'Meldung zurücknehmen?',
    'Die Rücknahme wartet bei Bedarf auf Verbindung. Bereits gelesene Inhalte können bekannt bleiben.',
    'Zurücknehmen',
  )) {
    return;
  }
  if (!c.mounted) return;
  await _protect(c, () async {
    await m.send(
      recipients: [e.recipient],
      kind: e.kind,
      data: {},
      id: e.id,
      version: e.version + 1,
      revoked: true,
    );
  });
}

Widget _eventTile(BuildContext c, VillageSession s, MeshEvent e) {
  final m = s.mesh, own = e.author == s.mesh.id;
  final expired = !DateTime.now().isBefore(e.expires);
  final title = own ? 'An ${nameFor(m, e.recipient)}' : nameFor(m, e.author);
  final actions = e.kind != 'reply' && e.kind != 'decision';
  return _box([
    Text(
      '$title  ·  ${kinds[e.kind] ?? 'Meldung'}',
      style: const TextStyle(fontWeight: FontWeight.w800),
    ),
    const SizedBox(height: 6),
    Text(
      content(e),
      style: TextStyle(
        fontSize: 16,
        color: expired || e.revoked ? _muted : null,
      ),
    ),
    const SizedBox(height: 6),
    Text(
      '${_time(e.created)}${expired ? ' · abgelaufen' : ''}${own ? ' · ${e.status}' : ''}',
      style: _small,
    ),
    Wrap(
      spacing: 4,
      children: [
        if (!own && !e.revoked)
          TextButton(
            onPressed: () => _compose(
              c,
              s,
              e.kind == 'test' ? 'test' : 'message',
              target: e.author,
              initial: e.kind == 'test'
                  ? 'OFFLINE-TEST · Antwort erhalten. Keine echte Hilfsanfrage.'
                  : null,
            ),
            child: const Text('Antworten'),
          ),
        if (own &&
            actions &&
            !e.revoked &&
            !expired &&
            e.kind != 'test' &&
            e.kind != 'location' &&
            e.kind != 'radio')
          TextButton(
            onPressed: () => _compose(c, s, e.kind, old: e),
            child: const Text('Aktualisieren'),
          ),
        if (own && actions && !e.revoked && !expired)
          TextButton(
            onPressed: () => _withdraw(c, m, e),
            child: const Text('Zurücknehmen'),
          ),
        if (own &&
            e.status != 'Zugestellt' &&
            e.kind != 'location' &&
            (!expired || actions))
          TextButton(
            onPressed: () => _protect(c, () => m.retry(e)),
            child: const Text('Erneut senden'),
          ),
      ],
    ),
  ]);
}

Widget _jobTile(BuildContext c, VillageSession s, Coordination board, Job job) {
  final m = s.mesh, e = job.root;
  final response = job.answer(m.id);
  String person(String id) => nameFor(m, id);
  final chosen = job.assigned;
  final stale = job.stale(board.now);
  final help = board.suggested == job;
  final disconnected = job.replies.keys
      .where((id) => job.yes.contains(id))
      .any((id) => !m.peers.any((p) => p.id == id && (p.direct || p.viaRelay)));
  return _box([
    Text(
      '${kinds[e.kind]} · ${person(e.author)}',
      style: TextStyle(
        color: e.kind == 'urgent' ? _rust : _forest,
        fontWeight: FontWeight.w800,
      ),
    ),
    const SizedBox(height: 6),
    Text(
      content(e),
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
    ),
    Text('${_time(e.created)} · bis ${_time(e.expires)}', style: _small),
    if (job.done)
      const Text('Erledigt', style: TextStyle(fontWeight: FontWeight.bold))
    else if (job.released)
      const Text(
        'Zusage abgegeben. Bitte Zuständigkeit neu klären.',
        style: TextStyle(color: _rust, fontWeight: FontWeight.bold),
      )
    else if (job.conflict)
      const Text(
        'Mehrere Zusagen. Bitte klären, wer übernimmt.',
        style: TextStyle(color: _rust, fontWeight: FontWeight.bold),
      )
    else if (chosen.isNotEmpty)
      Text(
        'Bestätigt für $chosen',
        style: const TextStyle(fontWeight: FontWeight.bold),
      )
    else if (job.busy)
      const Text('Zusage eingegangen · Abstimmung offen'),
    if (!job.done && (stale || disconnected && job.mine))
      const Text(
        'Aktueller Stand unklar. Vor weiterer Vergabe nachfragen.',
        style: TextStyle(color: _rust),
      ),
    if (job.mine) ...[
      if (e.kind == 'role' &&
          !job.done &&
          (stale || disconnected || job.released))
        TextButton(
          onPressed: () => _compose(
            c,
            s,
            'role',
            initial: 'Kannst du die Vertretung übernehmen?',
          ),
          child: const Text('Vertretung anfragen'),
        ),
      for (final copy in job.copies) ...[
        const Divider(),
        Text('${person(copy.recipient)} · ${copy.status}', style: _small),
        if (job.replies.containsKey(copy.recipient))
          Text(
            '${answers[job.answer(copy.recipient)]} · ${_time(job.replies[copy.recipient]!.created)}',
          ),
        Wrap(
          children: [
            if (job.yes.contains(copy.recipient) &&
                !job.done &&
                !job.selected(copy.recipient))
              TextButton(
                onPressed: () => _protect(c, () async {
                  if (await confirmAction(
                    c,
                    'Zusage bestätigen?',
                    '${person(copy.recipient)} wird dem ausgewählten Kreis als zuständig angezeigt.',
                    'Bestätigen',
                  )) {
                    await board.decide(job, copy.recipient);
                  }
                }),
                child: Text('${person(copy.recipient)} bestätigen'),
              ),
            TextButton(
              onPressed: () =>
                  _compose(c, s, 'message', target: copy.recipient),
              child: const Text('Nachfragen'),
            ),
            if (!job.done)
              TextButton(
                onPressed: () => _withdraw(c, m, copy),
                child: const Text('Zurücknehmen'),
              ),
            if (copy.status != 'Zugestellt')
              TextButton(
                onPressed: () => _protect(c, () => m.retry(copy)),
                child: const Text('Erneut senden'),
              ),
            if (!job.done && job.copies.length == 1)
              TextButton(
                onPressed: () => _compose(c, s, e.kind, old: copy),
                child: const Text('Aktualisieren'),
              ),
          ],
        ),
      ],
      if (!job.done)
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: () =>
                  _protect(c, () => board.decide(job, null, done: true)),
              child: const Text('Erledigt'),
            ),
            OutlinedButton(
              onPressed: () => _protect(c, () async {
                if (await confirmAction(
                  c,
                  'Neu anfragen?',
                  'Die bisherigen Empfänger erhalten eine neue Fassung. Frühere Zusagen müssen erneut bestätigt werden.',
                  'Neu anfragen',
                )) {
                  await m.send(
                    recipients: job.copies.map((p) => p.recipient),
                    kind: e.kind,
                    data: e.data,
                    id: e.id,
                    version: e.version + 1,
                    ttl: const Duration(hours: 6),
                  );
                }
              }),
              child: const Text('Erneut anbieten'),
            ),
          ],
        ),
    ] else if (!job.done) ...[
      if (help)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            board.suggestion(job, s.inventory()),
            style: const TextStyle(color: _forest, fontWeight: FontWeight.bold),
          ),
        ),
      if (response.isNotEmpty)
        Text(
          'Deine Antwort · ${answers[response]} · ${job.replies[m.id]!.status}',
        ),
      if (response != 'yes' && chosen.isEmpty && response != 'done')
        const Text(
          'Bei Zusage darf dein Rufname im gewählten Kreis erscheinen.',
          style: _small,
        ),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          if (response != 'yes' &&
              response != 'done' &&
              chosen.isEmpty &&
              !board.needsHelp)
            FilledButton(
              onPressed: () => _protect(c, () => board.respond(job, 'yes')),
              child: const Text('Übernehme ich'),
            ),
          if (response == 'yes' && (chosen.isEmpty || job.selected(m.id)))
            FilledButton(
              onPressed: () => _protect(c, () => board.respond(job, 'done')),
              child: const Text('Erledigt'),
            ),
          if (response != 'no' && response != 'done')
            TextButton(
              onPressed: () => _protect(
                c,
                () => board.respond(job, response == 'yes' ? 'release' : 'no'),
              ),
              child: Text(response == 'yes' ? 'Abgeben' : 'Geht gerade nicht'),
            ),
          TextButton(
            onPressed: () => _compose(c, s, 'message', target: e.author),
            child: const Text('Nachfragen'),
          ),
        ],
      ),
    ],
  ], color: e.kind == 'urgent' && !job.done ? const Color(0xffffefdf) : Colors.white);
}
