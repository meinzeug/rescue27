part of 'desk.dart';

extension _Sections on _TeamDeskState {
  Future<T?> sheet<T>(
    String title,
    List<Widget> Function(BuildContext, StateSetter) body,
  ) => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => Listener(
        onPointerDown: (_) => _activity(),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            20 + MediaQuery.viewInsetsOf(c).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [_heading(title), ...body(c, update)],
          ),
        ),
      ),
    ),
  );

  Future<bool> confirm(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(message),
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
      ) ==
      true;

  Future<void> _textForm({
    required String title,
    required String label,
    required String hint,
    required String action,
    required int limit,
  }) async {
    var value = '';
    final result = await sheet<String>(
      title,
      (c, update) => [
        Text(hint, style: _small),
        const SizedBox(height: 16),
        TextField(
          maxLength: limit,
          minLines: limit > 100 ? 4 : 1,
          maxLines: limit > 100 ? 8 : 1,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: label,
            alignLabelWithHint: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (v) {
            _activity();
            update(() => value = v.trim());
          },
        ),
        FilledButton(
          onPressed: value.isEmpty ? null : () => Navigator.pop(c, value),
          child: const Text('Speichern'),
        ),
      ],
    );
    if (result != null) {
      await change(action, {action == 'teamNote' ? 'text' : 'name': result});
    }
  }

  List<Widget> _onboarding() => [
    _panel([
      const Align(
        alignment: Alignment.centerLeft,
        child: Icon(Icons.groups_outlined, size: 40, color: _forest),
      ),
      _heading('Privates Team starten'),
      const Text(
        'Plant Aufgaben, verteilt Zuständigkeiten und hinterlegt die nächste Schichtübergabe. Die Rollen geben euch keine amtlichen Befugnisse.',
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: busy
            ? null
            : () => _textForm(
                title: 'Team gründen',
                label: 'Teamname',
                hint:
                    'Du übernimmst die Leitung. Anschließend kannst du direkte Freunde einladen.',
                action: 'teamCreate',
                limit: 60,
              ),
        icon: const Icon(Icons.add),
        label: const Text('Team gründen'),
      ),
    ]),
    _heading('Einladungen'),
    if (repo.invites.isEmpty)
      const Text(
        'Noch keine Einladung. Die Leitung kann dich als direkten Freund einladen.',
        style: _small,
      ),
    for (final i in repo.invites)
      _panel([
        Text(i['name'], style: _strong),
        Text(
          '${i['ownerName']} lädt dich ein · Rolle ${i['role']}',
          style: _small,
        ),
        if (i['expires'] is int)
          Text('Gültig bis ${_time(i['expires'])}', style: _small),
        const SizedBox(height: 10),
        const Text(
          'Nach deinem Beitritt können die anderen Mitglieder deinen Namen und deine Rolle sehen. Orte teilst du nur selbst.',
          style: _small,
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: busy
                  ? null
                  : () => change('teamJoin', {'id': i['id']}),
              child: const Text('Beitreten'),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => change('teamJoin', {'id': i['id'], 'decline': true}),
              child: const Text('Ablehnen'),
            ),
          ],
        ),
      ]),
  ];

  List<Widget> _overview() {
    final due = repo.tasks.where((t) => t['status'] != 'Erledigt').toList()
      ..sort((a, b) => _order(a).compareTo(_order(b)));
    final positions = currentDeskPlaces(
      mesh,
      DateTime.now(),
    ).where((p) => !p.mine).length;
    final jobs = Coordination(mesh).jobs.where((j) => !j.done).length;
    final overdue = due.where((t) => _late(t)).length;
    final open = due.where((t) => t['status'] == 'Offen').length;
    Widget summary(String label, int n, int target) => Expanded(
      child: InkWell(
        onTap: () => go(target, status: target == 1 ? label : null),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '$n',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    color: Color(0xffc4e3d3),
                    size: 18,
                  ),
                ],
              ),
              Text(
                label,
                style: const TextStyle(color: Color(0xffdfede4), fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
    final lead = _panel([
      Text(
        repo.team!['name'],
        style: _strong.copyWith(color: Colors.white, fontSize: 23),
      ),
      const SizedBox(height: 6),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => go(4),
          style: TextButton.styleFrom(foregroundColor: const Color(0xffd0e7d8)),
          icon: const Icon(Icons.groups_outlined),
          label: Text('${repo.members.length} Mitglieder · ${repo.role}'),
        ),
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          summary('Offen', open, 1),
          summary('In Arbeit', due.length - open, 1),
          summary('Orte', positions, 2),
        ],
      ),
      if (overdue > 0) ...[
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.alarm),
          style: FilledButton.styleFrom(
            backgroundColor: _apricot,
            foregroundColor: _rust,
          ),
          label: Text('$overdue überfällig · Anzeigen'),
          onPressed: () => go(1, status: 'Überfällig'),
        ),
      ],
    ], color: _forest);
    final board = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('Als Nächstes'),
        if (due.isEmpty) _hint(Icons.task_alt, 'Alle Aufgaben sind erledigt.'),
        for (final t in due.take(3)) _task(t),
        OutlinedButton.icon(
          onPressed: () => go(1),
          icon: const Icon(Icons.checklist),
          label: const Text('Zum Aufgabenboard'),
        ),
      ],
    );
    final handover = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('Letzte Übergabe'),
        if (repo.notes.isEmpty)
          _panel([
            const Text(
              'Was sollte die nächste Schicht wissen?',
              style: _strong,
            ),
            TextButton(
              onPressed: () => go(3),
              child: const Text('Zum Journal'),
            ),
          ])
        else ...[
          _note(repo.notes.first),
          OutlinedButton.icon(
            onPressed: () => go(3),
            icon: const Icon(Icons.menu_book_outlined),
            label: const Text('Zum Journal'),
          ),
        ],
        _heading('Dorffunk'),
        _panel([
          Text('$jobs laufende Anfragen', style: _strong),
          const Text(
            'Deine persönlichen Funkkontakte und Anfragen bleiben vom Teamboard getrennt.',
            style: _small,
          ),
          TextButton.icon(
            onPressed: widget.openTasks,
            icon: const Icon(Icons.forum_outlined),
            label: const Text('Per Funk koordinieren'),
          ),
        ]),
      ],
    );
    return [
      lead,
      LayoutBuilder(
        builder: (context, b) => b.maxWidth < 650
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [board, handover],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: board),
                  const SizedBox(width: 20),
                  Expanded(child: handover),
                ],
              ),
      ),
      const Text(
        'Private Zusammenarbeit ohne amtliche Befugnisse.',
        style: _small,
      ),
    ];
  }

  int _order(JsonMap task) => task['due'] == 0 ? 253402300800000 : task['due'];
  bool _late(JsonMap t) =>
      t['status'] != 'Erledigt' && t['due'] > 0 && t['due'] < repo.access.now;
  Widget _task(JsonMap t) {
    final late = _late(t);
    return _panel([
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 6,
        children: [
          _badge(t['status'], attention: t['status'] == 'Offen'),
          if (repo.canEdit(t))
            IconButton(
              tooltip: repo.coordinates
                  ? 'Aufgabe bearbeiten'
                  : 'Status ändern',
              icon: const Icon(Icons.edit_outlined),
              onPressed: busy ? null : () => editTask(t),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(t['title'], style: _strong),
      const SizedBox(height: 6),
      Text('Zuständig · ${repo.person(t['uid'])}', style: _small),
      if (t['due'] > 0)
        Text(
          '${late ? 'Überfällig' : 'Frist'} · ${_time(t['due'])}',
          style: _small.copyWith(
            color: late ? _rust : _muted,
            fontWeight: late ? FontWeight.bold : null,
          ),
        ),
      if (t['note'] != '') ...[const SizedBox(height: 10), Text(t['note'])],
    ]);
  }

  List<Widget> _board() {
    final tasks =
        repo.tasks
            .where(
              (t) =>
                  (assignee == null || assignee == t['uid']) &&
                  switch (filter) {
                    null => true,
                    'Überfällig' => _late(t),
                    'Meine' => t['uid'] == repo.uid,
                    _ => filter == t['status'],
                  },
            )
            .toList()
          ..sort((a, b) {
            final done = (a['status'] == 'Erledigt' ? 1 : 0).compareTo(
              b['status'] == 'Erledigt' ? 1 : 0,
            );
            return done != 0 ? done : _order(a).compareTo(_order(b));
          });
    return [
      _heading('Aufgabenboard'),
      if (assignee != null)
        Align(
          alignment: Alignment.centerLeft,
          child: InputChip(
            label: Text('Für ${repo.person(assignee!)}'),
            deleteButtonTooltipMessage: 'Alle Zuständigen anzeigen',
            onDeleted: () => go(1, status: filter),
          ),
        ),
      if (repo.coordinates)
        FilledButton.icon(
          onPressed: busy ? null : () => editTask(null),
          icon: const Icon(Icons.add),
          label: const Text('Neue Aufgabe'),
        ),
      if (repo.role == 'Lage')
        const Text(
          'Du kannst den Status deiner eigenen Aufgaben ändern.',
          style: _small,
        ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 7,
        children: [
          for (final s in <String?>[null, 'Meine', ...teamStates, 'Überfällig'])
            ChoiceChip(
              label: Text(s ?? 'Alle'),
              selected: filter == s,
              showCheckmark: false,
              onSelected: (_) => _setFilter(s),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (tasks.isEmpty)
        _hint(Icons.checklist, 'Hier sind aktuell keine Aufgaben.'),
      for (final t in tasks) _task(t),
      TextButton.icon(
        onPressed: widget.openTasks,
        icon: const Icon(Icons.sensors),
        label: const Text('Per Dorffunk koordinieren'),
      ),
    ];
  }

  Future<void> editTask(JsonMap? old) async {
    final full = repo.coordinates;
    String title = old?['title'] ?? '',
        note = old?['note'] ?? '',
        status = old?['status'] ?? 'Offen',
        uid = old?['uid'] ?? '';
    int due = old?['due'] ?? 0;
    final people = repo.members;
    final result = await sheet<String>(
      old == null
          ? 'Neue Aufgabe'
          : full
          ? 'Aufgabe bearbeiten'
          : 'Status ändern',
      (c, update) => [
        if (full) ...[
          TextFormField(
            initialValue: title,
            maxLength: 100,
            decoration: const InputDecoration(
              labelText: 'Aufgabe',
              border: OutlineInputBorder(),
            ),
            onChanged: (s) {
              _activity();
              update(() => title = s);
            },
          ),
          DropdownButtonFormField<String>(
            initialValue: uid,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Zuständig',
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem(value: '', child: Text('Noch offen')),
              for (final m in people)
                DropdownMenuItem(
                  value: m['uid'] as String,
                  child: Text(m['name'], overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => update(() => uid = v ?? ''),
          ),
          const SizedBox(height: 14),
        ] else
          Text(title, style: _strong),
        Wrap(
          spacing: 6,
          children: [
            for (final s in teamStates)
              ChoiceChip(
                label: Text(s),
                selected: status == s,
                showCheckmark: false,
                onSelected: (_) => update(() => status = s),
              ),
          ],
        ),
        if (full) ...[
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.event_outlined),
                label: Text(due == 0 ? 'Frist hinzufügen' : _time(due)),
                onPressed: () async {
                  final initial = due == 0
                      ? DateTime.now().add(const Duration(hours: 1))
                      : DateTime.fromMillisecondsSinceEpoch(due);
                  final d = await showDatePicker(
                    context: c,
                    initialDate: initial,
                    firstDate: DateTime(1970),
                    lastDate: DateTime(9999, 12, 31),
                  );
                  if (!c.mounted || d == null) return;
                  final t = await showTimePicker(
                    context: c,
                    initialTime: TimeOfDay.fromDateTime(initial),
                  );
                  if (c.mounted && t != null) {
                    update(
                      () => due = DateTime(
                        d.year,
                        d.month,
                        d.day,
                        t.hour,
                        t.minute,
                      ).millisecondsSinceEpoch,
                    );
                  }
                },
              ),
              if (due != 0)
                IconButton(
                  onPressed: () => update(() => due = 0),
                  icon: const Icon(Icons.clear),
                  tooltip: 'Frist entfernen',
                ),
            ],
          ),
          TextFormField(
            initialValue: note,
            minLines: 2,
            maxLines: 5,
            maxLength: 500,
            onChanged: (s) {
              _activity();
              note = s;
            },
            decoration: const InputDecoration(
              labelText: 'Notiz',
              border: OutlineInputBorder(),
            ),
          ),
          if (!repo.exercise)
            const Text(
              'Teamtexte sind serverseitig lesbar. Keine Standortdaten oder Zugangscodes eintragen.',
              style: _small,
            ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: title.trim().isEmpty
              ? null
              : () => Navigator.pop(c, status),
          child: const Text('Speichern'),
        ),
        if (full && old != null)
          TextButton(
            onPressed: () => Navigator.pop(c, 'Entfernt'),
            child: const Text(
              'Aufgabe entfernen',
              style: TextStyle(color: _rust),
            ),
          ),
      ],
    );
    if (result == null || !mounted || !allowed) return;
    if (result == 'Entfernt' &&
        !await confirm('Aufgabe entfernen?', title, 'Entfernen')) {
      return;
    }
    await change('teamTask', {
      if (old != null) ...{'id': old['id'], 'version': old['version']},
      'status': result,
      if (full && result != 'Entfernt') ...{
        'title': title.trim(),
        'uid': uid,
        'note': note.trim(),
        'due': due,
      },
    });
  }

  Widget _note(JsonMap n) => _panel([
    Text('${n['name']} · ${_time(n['at'])}', style: _small),
    const SizedBox(height: 8),
    Text(n['text']),
  ]);
  List<Widget> _journal() => [
    _heading('Schichtübergabe'),
    const Text(
      'Halte den aktuellen Stand, offene Fragen und den nächsten Schritt fest. Das Journal zeigt die letzten 100 Einträge.',
      style: _small,
    ),
    const SizedBox(height: 12),
    if (repo.canWrite)
      FilledButton.icon(
        onPressed: busy
            ? null
            : () => _textForm(
                title: 'Übergabe festhalten',
                label: 'Eintrag',
                hint: repo.exercise
                    ? 'Dieser Eintrag bleibt in der lokalen Übung.'
                    : 'Für das gesamte Team und auf dem Server lesbar. Keine Standorte, Zugangscodes oder vertraulichen Angaben eintragen.',
                action: 'teamNote',
                limit: 1000,
              ),
        icon: const Icon(Icons.add),
        label: const Text('Neuer Eintrag'),
      ),
    const SizedBox(height: 16),
    if (repo.notes.isEmpty)
      _hint(Icons.menu_book_outlined, 'Das Journal ist noch leer.'),
    for (final n in repo.notes) _note(n),
  ];

  Future<void> _member([JsonMap? member]) async {
    final candidates = repo.candidates;
    if (member == null && candidates.isEmpty) {
      toast('Es gibt keine weiteren direkten Freunde, die du einladen kannst.');
      return;
    }
    String uid = member?['uid'] ?? candidates.first['uid'],
        role = member?['role'] ?? 'Lage';
    final answer = await sheet<String>(
      member == null ? 'Direkten Freund einladen' : 'Rolle bearbeiten',
      (c, update) => [
        if (member == null)
          DropdownButtonFormField<String>(
            initialValue: uid,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Freund',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final m in candidates)
                DropdownMenuItem(
                  value: m['uid'] as String,
                  child: Text(m['name'], overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (x) => update(() => uid = x!),
          )
        else
          Text(member['name'], style: _strong),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final r in teamRoles.skip(1))
              ChoiceChip(
                label: Text(r),
                selected: role == r,
                onSelected: (_) => update(() => role = r),
              ),
          ],
        ),
        Text(
          role == 'Lage'
              ? 'Liest den Teamstand, ergänzt das Journal und aktualisiert eigene Aufgaben.'
              : 'Erstellt Aufgaben, verteilt sie und führt das Journal.',
          style: _small,
        ),
        const SizedBox(height: 15),
        FilledButton(
          onPressed: () => Navigator.pop(c, role),
          child: Text(member == null ? 'Einladen' : 'Speichern'),
        ),
        if (member != null)
          TextButton(
            onPressed: () => Navigator.pop(c, 'remove'),
            child: const Text('Aus Team entfernen'),
          ),
      ],
    );
    if (answer == null || !mounted || !allowed) return;
    if (answer == 'remove' &&
        !await confirm(
          'Mitglied entfernen?',
          'Offene Zuordnungen werden aufgehoben. Der Offline-Lesezugriff kann bis zu 24 Stunden bestehen bleiben.',
          'Entfernen',
        )) {
      return;
    }
    await change(member == null ? 'teamInvite' : 'teamMember', {
      'uid': uid,
      'role': answer,
    });
  }

  List<Widget> _members() => [
    _heading('Team und Rollen'),
    _hint(
      Icons.groups_outlined,
      repo.exercise
          ? 'Die drei Übungsplätze bleiben erhalten. Mit weiteren fiktiven Personen kannst du Einladungen und Rollenwechsel üben.'
          : 'Nur die Leitung lädt direkte Freunde ein. Eine Einladung gilt 48 Stunden. Wenn die Freundschaft zur Leitung endet, endet die Mitgliedschaft.',
    ),
    if (repo.manages) ...[
      FilledButton.icon(
        onPressed: busy ? null : () => _member(),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Freund einladen'),
      ),
      const SizedBox(height: 12),
    ],
    for (final m in repo.members)
      _panel([
        Row(
          children: [
            const CircleAvatar(
              backgroundColor: _mint,
              child: Icon(Icons.person_outline, color: _forest),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "${m['name']}${m['uid'] == repo.uid ? ' · Du' : ''}",
                    style: _strong,
                  ),
                  Text(m['role'], style: _small),
                ],
              ),
            ),
            if (repo.manages &&
                m['role'] != 'Leitung' &&
                (!repo.exercise || !(m['uid'] as String).startsWith('seat-')))
              IconButton(
                onPressed: busy ? null : () => _member(m),
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Rolle bearbeiten',
              ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => go(1, member: m['uid']),
            icon: const Icon(Icons.checklist),
            label: Text(
              'Aufgaben anzeigen · ${repo.tasks.where((t) => t['uid'] == m['uid']).length}',
            ),
          ),
        ),
      ]),
    if (repo.pending.isNotEmpty && repo.manages) _heading('Offene Einladungen'),
    if (repo.manages)
      for (final p in repo.pending)
        _panel([
          Text("${p['name']} · ${p['role']}", style: _strong),
          if (repo.exercise)
            FilledButton.tonal(
              onPressed: busy
                  ? null
                  : () => change('simulateJoin', {'uid': p['uid']}),
              child: const Text('Beitritt simulieren'),
            ),
          TextButton(
            onPressed: busy
                ? null
                : () =>
                      change('teamMember', {'uid': p['uid'], 'role': 'remove'}),
            child: const Text('Einladung zurückziehen'),
          ),
        ]),
    if (!repo.exercise && repo.canWrite)
      TextButton.icon(
        icon: const Icon(Icons.logout, color: _rust),
        label: Text(
          repo.manages ? 'Team auflösen' : 'Team verlassen',
          style: const TextStyle(color: _rust),
        ),
        onPressed: busy
            ? null
            : () async {
                final lead = repo.manages;
                if (await confirm(
                  lead ? 'Team auflösen?' : 'Team verlassen?',
                  lead
                      ? 'Alle Mitglieder verlieren den Zugang. Aufgaben, Journal und Einladungen werden serverseitig gelöscht. Ein zuvor bestätigter Offline-Stand kann bis zu 24 Stunden lesbar bleiben.'
                      : 'Du verlierst den Zugang. Deine Aufgaben werden frei, frühere Journaleinträge bleiben erhalten.',
                  lead ? 'Auflösen' : 'Verlassen',
                )) {
                  await change('teamLeave', {});
                }
              },
      ),
    if (!repo.exercise && repo.manages)
      const Text(
        'Auch das Löschen deines Kontos löst das Team auf.',
        style: _small,
      ),
    const Text(
      'Private Teamrollen verleihen keine amtlichen Befugnisse.',
      style: _small,
    ),
  ];
}
