part of 'mesh.dart';

/// Both transports share newline JSON and negotiated binary records. Discovery
/// reveals only a random service name and ephemeral challenges. Public device
/// IDs and the signed envelopes stay inside an authenticated, encrypted link.
class _Radio {
  _Radio(this.mesh);
  final MeshService mesh;
  static const channel = MethodChannel('org.rescue27.app/radio');
  final links = <String, _Link>{};
  final dialing = <String>{};
  ServerSocket? listener;
  Timer? timer;
  bool active = false, bluetooth = false, charging = false, wifiAware = false;
  bool backgroundActive = false, _suspended = false, _bleOnly = false;
  String backgroundStatus = 'Hintergrundbetrieb aus.';
  int battery = -1;
  int _lastEnergy = 0, _lastPing = 0;
  String status = 'Funk ist aus';
  bool get reserveReached =>
      battery >= 0 && battery <= mesh.reserve && !charging;
  bool get low =>
      !charging && battery >= 0 && battery <= max(30, mesh.reserve + 8);
  int get batch => reserveReached
      ? 0
      : low
      ? 2
      : charging && mesh.boost
      ? 20
      : 8;
  int get gap => reserveReached
      ? 180
      : low
      ? 45
      : charging && mesh.boost
      ? 5
      : 15;
  String get discovery => 'r27-${_random(8)}';
  String _alias = '';
  String? _updating;
  // A single platform channel belongs to exactly one profile. Serialize
  // requests from app resume, explicit user actions and account switches.
  static Future<void> _changes = Future.value();
  static _Radio? _owner;
  Future<void> _serial(Future<void> Function() action) {
    final result = _changes.then((_) => action());
    _changes = result.catchError((Object error) {
      status = 'Funkfreigaben prüfen';
      changed();
    });
    return result;
  }

  void changed() {
    if (!mesh._closed) mesh._changed();
  }

  void _backgroundState(bool enabled, String text) {
    backgroundActive = enabled;
    backgroundStatus = text;
    changed();
  }

  Future<bool> setBackground(bool enabled) async {
    if (!active || mesh._closed || reserveReached || _suspended) {
      _backgroundState(
        false,
        reserveReached
            ? 'Akkureserve erreicht. Hintergrundbetrieb aus.'
            : 'Öffne die App und aktiviere zuerst den lokalen Funk.',
      );
      return false;
    }
    final session = _alias;
    try {
      final result = await channel.invokeMapMethod<String, dynamic>(
        'background',
        {'enabled': enabled},
      );
      if (active && _alias == session && !reserveReached) {
        _backgroundState(
          result?['active'] == true,
          result?['text'] as String? ?? 'Keine Bestätigung vom Gerät.',
        );
      }
    } on PlatformException {
      if (active && _alias == session) {
        _backgroundState(backgroundActive, 'Gerätefreigaben prüfen.');
      }
    } on MissingPluginException {
      if (active && _alias == session) {
        _backgroundState(false, 'Hintergrundbetrieb nicht verfügbar.');
      }
    }
    return backgroundActive;
  }

  Future<void> start(bool ble) => _serial(() => _start(ble));
  Future<void> _start(bool ble) async {
    if (mesh._closed) return;
    if (active && bluetooth == ble && listener != null) {
      return;
    }
    if (_owner != null) await _owner!._stop();
    if (mesh._closed) return;
    _owner = this;
    active = true;
    bluetooth = ble;
    status = 'Suche bestätigte Kontakte …';
    _alias = discovery;
    channel.setMethodCallHandler(_native);
    try {
      listener = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
      listener!.listen(
        (s) => _socket(s, 'in:${_random(6)}'),
        onError: (_) {
          status = 'WLAN nicht verfügbar';
          changed();
        },
      );
    } on SocketException {
      status = 'WLAN nicht verfügbar';
    }
    await adjust(initial: true);
    if (!active) return;
    timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_tick()),
    );
    changed();
  }

  Future<void> adjust({bool initial = false}) async {
    if (!active || _suspended || _updating == _alias) return;
    final session = _alias;
    _updating = session;
    try {
      final power = await channel.invokeMapMethod<String, dynamic>('power');
      if (!active || session != _alias || mesh._closed || _suspended) return;
      battery = power?['battery'] ?? -1;
      charging = power?['charging'] == true;
      wifiAware = power?['aware'] == true;
      _lastEnergy = mesh._now;
      await channel.invokeMethod('start', {
        'port': listener?.port ?? 0,
        'alias': _alias,
        'ble': bluetooth && !reserveReached,
        'gap': gap,
        'paused': reserveReached,
        'prompt': initial && bluetooth,
      });
      if (reserveReached) {
        backgroundActive = false;
        backgroundStatus = 'Akkureserve erreicht. Hintergrundbetrieb aus.';
        for (final l in links.values.toList()) {
          l.close();
        }
        status = 'Akkureserve erreicht · Funk pausiert';
      } else if (!bluetooth) {
        status = 'WLAN-Suche aktiv · Bluetooth aus';
      }
    } on PlatformException {
      status = 'Funkfreigaben prüfen';
    } on MissingPluginException {
      status = 'Lokale Funkbrücke fehlt';
    } finally {
      if (_updating == session) _updating = null;
      changed();
    }
  }

  Future<void> _native(MethodCall call) async {
    if (!active || mesh._closed) return;
    final a = Map<String, dynamic>.from(call.arguments as Map);
    final key = 'ble:${a['id'] ?? ''}';
    switch (call.method) {
      case 'backgroundState':
        _backgroundState(a['active'] == true && !reserveReached, a['text']);
      case 'serviceTick':
        if (backgroundActive) await _tick();
      case 'visibility':
        final paused = _suspended || _bleOnly;
        _suspended = a['suspended'] == true;
        _bleOnly = a['bleOnly'] == true;
        if (_suspended || _bleOnly) {
          for (final l in links.values.toList()) {
            final native = l.key.startsWith('ble:');
            if (_suspended || !native) l.close(native: native);
          }
          status = _suspended ? 'Funk pausiert · App öffnen' : 'Bluetooth LE';
          changed();
        } else if (paused) {
          status = 'Funk wird fortgesetzt …';
          await adjust();
        }
      case 'found':
        if (_suspended || _bleOnly || reserveReached || a['name'] == _alias) {
          return;
        }
        final name = 'out:${a['host']}:${a['port']}';
        if (links.containsKey(name) || !dialing.add(name)) return;
        try {
          final addr = InternetAddress.tryParse(a['host'] as String);
          if (addr == null ||
              addr.isLoopback ||
              addr.isMulticast ||
              addr.type != InternetAddressType.IPv4) {
            return;
          }
          final s = await Socket.connect(
            addr,
            a['port'],
            timeout: const Duration(seconds: 5),
          );
          _socket(s, name);
        } on SocketException {
          /* Isolated WLAN: BLE may still connect. */
        } finally {
          dialing.remove(name);
        }
      case 'open':
        if (_suspended || !bluetooth || reserveReached) return;
        links[key]?.close(native: true);
        _link(
          key,
          (bytes) =>
              channel.invokeMethod('write', {'id': a['id'], 'bytes': bytes}),
          () => unawaited(channel.invokeMethod('close', {'id': a['id']})),
        );
      case 'chunk':
        links[key]?.feed(a['bytes'] as Uint8List);
      case 'closed':
        links[key]?.close(native: true);
      case 'status':
        status = a['text'] as String;
        changed();
    }
  }

  void _socket(Socket s, String key) {
    if (!active ||
        _suspended ||
        _bleOnly ||
        reserveReached ||
        links.length >= 20) {
      s.destroy();
      return;
    }
    s.setOption(SocketOption.tcpNoDelay, true);
    final link = _link(key, (bytes) async {
      s.add(bytes);
      await s.flush();
    }, s.destroy);
    s.listen(
      link.feed,
      onDone: link.close,
      onError: (_) => link.close(),
      cancelOnError: true,
    );
  }

  _Link _link(
    String key,
    Future<void> Function(Uint8List) write,
    VoidCallback close, {
    bool loopback = false,
  }) {
    final l = _Link(this, key, write, close, loopback);
    if (links.length >= 20) {
      l.close();
      return l;
    }
    links[key] = l;
    l.start();
    return l;
  }

  _LiveLink? liveLink(String peer) {
    if (mesh._closed || reserveReached || _suspended) return null;
    _LiveLink? best;
    for (final l in links.values) {
      if (l.peer != peer || !l.live.ready) continue;
      if (best == null || l.live.rank < best.rank) best = l.live;
    }
    return best;
  }

  void disconnect(String peer) {
    for (final l in links.values.where((l) => l.peer == peer).toList()) {
      l.close();
    }
  }

  Future<void> _tick() async {
    if (!active || mesh._closed || _suspended) return;
    if (mesh._sweep()) await mesh._commit();
    final now = mesh._now;
    if (now - _lastEnergy >= 60000) await adjust();
    if (now - _lastPing >= gap * 1000) {
      _lastPing = now;
      for (final l in links.values.toList()) {
        if (now - l.last > (l.peer == null ? 30000 : 75000)) {
          l.close();
          continue;
        }
        if (l.peer != null) {
          l.write({
            'ping': now,
            if (!l.anonymous) 'live': 1,
            'relay': mesh.relay,
            'bridge': mesh.relay && mesh.bridgeLookup != null,
          });
        }
      }
      pump();
      changed();
    }
  }

  void pump({String? retry}) {
    if (reserveReached) return;
    for (final l in links.values.toList()) {
      if (l.peer != null) l.pump(retry: retry);
    }
  }

  Future<void> stop() => _serial(_stop);
  Future<void> _stop() async {
    if (!active) {
      // Also close injected test transports when their service is disposed.
      for (final l in links.values.toList()) {
        l.close();
      }
      return;
    }
    active = false;
    backgroundActive = false;
    backgroundStatus = 'Hintergrundbetrieb aus.';
    _suspended = false;
    _bleOnly = false;
    if (identical(_owner, this)) _owner = null;
    bluetooth = false;
    timer?.cancel();
    for (final l in links.values.toList()) {
      l.close();
    }
    mesh._direct.clear();
    mesh._indirect.clear();
    await listener?.close();
    listener = null;
    try {
      await channel.invokeMethod('stop');
    } on PlatformException {
      /* The platform already disconnected. */
    } on MissingPluginException {
      /* Test without native radios. */
    }
    channel.setMethodCallHandler(null);
    status = 'Funk ist aus';
    changed();
  }
}

class _Link {
  _Link(this.radio, this.key, this.send, this.disconnect, this.loopback)
    : last = radio.mesh._now;
  final _Radio radio;
  MeshService get mesh => radio.mesh;
  final String key;
  final bool loopback;
  final Future<void> Function(Uint8List bytes) send;
  final VoidCallback disconnect;
  final String challenge = _random();
  late final _courier = _Courier(this);
  late final live = _LiveLink(this);
  bool confirmed = false, anonymous = false;
  String? peer, remote;
  nacl.SecretBox? _session;
  final _buffer = BytesBuilder(copy: true);
  final Map<String, int> sent = {};
  final Set<String> inTransit = {};
  bool closed = false, acceptsRelay = false;
  int last;
  int _rx = 0, _tx = 0, _pending = 0, _incoming = 0;
  Future<void> _read = Future.value(), _out = Future.value();
  // Let the central finish enabling notifications before the peripheral
  // replies. Otherwise some stacks drop the first notification during setup.
  void start() {
    if (!key.startsWith('ble:p:')) _raw(_courier.hello());
  }

  void close({bool native = false}) {
    if (closed) return;
    closed = true;
    live.close();
    if (identical(radio.links[key], this)) radio.links.remove(key);
    if (!native) disconnect();
    if (peer != null) {
      if (!radio.links.values.any((l) => l.peer == peer)) {
        mesh._direct.remove(peer);
      }
      // A call may have fallen back to BLE without losing the contact.
      radio.changed();
    }
  }

  // At a record boundary 0x00 selects a two-byte big-endian length and
  // encrypted binary bytes. JSON records still end with a single newline.
  // Never scan the contents of a binary frame for record separators.
  int _headerLeft = 0, _binaryLeft = 0;
  void feed(Uint8List bytes) {
    var offset = 0;
    while (!closed && offset < bytes.length) {
      if (_headerLeft > 0) {
        _binaryLeft = (_binaryLeft << 8) | bytes[offset++];
        if (--_headerLeft == 0 &&
            (_binaryLeft < _liveOverhead || _binaryLeft > live.maxRecord)) {
          close();
        }
      } else if (_binaryLeft > 0) {
        final n = min(_binaryLeft, bytes.length - offset);
        _buffer.add(Uint8List.sublistView(bytes, offset, offset + n));
        offset += n;
        _binaryLeft -= n;
        if (_binaryLeft == 0) _dispatch(true);
      } else if (_buffer.isEmpty && bytes[offset] == 0) {
        _headerLeft = 2;
        offset++;
      } else {
        final newline = bytes.indexOf(10, offset);
        final end = newline < 0 ? bytes.length : newline;
        if (_buffer.length + end - offset > 20000) {
          close();
          return;
        }
        _buffer.add(Uint8List.sublistView(bytes, offset, end));
        if (newline < 0) return;
        offset = end + 1;
        _dispatch(false);
      }
    }
  }

  void _dispatch(bool binary) {
    if (_buffer.isEmpty || _incoming >= 40) {
      close();
      return;
    }
    final frame = _buffer.takeBytes();
    _incoming++;
    _read = _read.then((_) async {
      try {
        if (closed || mesh._closed) return;
        if (binary) {
          live.read(frame);
        } else {
          await _frame(frame);
        }
      } catch (_) {
        close();
      } finally {
        _incoming--;
      }
    });
  }

  void _raw(MeshMap payload) {
    if (closed) return;
    if (_pending >= 40) {
      close();
      return;
    }
    _pending++;
    final data = Uint8List.fromList([..._enc(payload), 10]);
    _out = _out.then((_) async {
      try {
        if (!closed) await send(data);
      } catch (_) {
        close();
      } finally {
        _pending--;
      }
    });
  }

  Uint8List _mac(String who, List<String> fields) => Uint8List.fromList(
    Hmac(sha256, mesh._box(who).sharedKey).convert(_enc(fields)).bytes,
  );
  String _proof(String who, String a, String b) => _b(
    _mac(who, [
      const bool.fromEnvironment('DEMO')
          ? 'rescue27-exercise-1'
          : 'rescue27-auth-1',
      a,
      b,
    ]).sublist(0, 16),
  );

  Future<void> _frame(Uint8List frame) async {
    final raw = _parse(frame);
    if (remote == null) {
      final their = raw['h'] as String;
      _check(their.length == 22 && their != challenge);
      remote = their;
      _courier.inspect(raw);
      if (key.startsWith('ble:p:')) _raw(_courier.hello());
      final codes =
          mesh._contacts.map((c) => _proof(c['id'], challenge, their)).toList()
            ..shuffle(Random.secure());
      _raw({'p': codes});
      return;
    }
    if (peer == null) {
      final proofs = (raw['p'] as List).cast<String>();
      _check(proofs.length <= 128);
      final match = mesh._contacts
          .where((c) => proofs.contains(_proof(c['id'], remote!, challenge)))
          .firstOrNull;
      final nonces = [challenge, remote!]..sort();
      if (match == null) {
        _check(_courier.enabled);
        anonymous = true;
        peer = '@$remote';
        _session = _courier.start(nonces);
      } else {
        peer = match['id'];
        _session = nacl.SecretBox(_mac(peer!, ['rescue27-link-1', ...nonces]));
        _touch();
        await mesh._commit();
      }
      write({
        'ping': mesh._now,
        if (!anonymous) 'live': 1,
        'relay': mesh.relay,
        'bridge': mesh.relay && mesh.bridgeLookup != null,
      });
      pump();
      return;
    }
    final unpack = _parse(
      _session!.decrypt(nacl.EncryptedMessage.fromList(_u(raw['s']))),
    );
    _check(unpack['i'] == _rx++ && unpack['sender'] == remote);
    final first = !confirmed;
    confirmed = true;
    _touch();
    final value = unpack['value'] as MeshMap;
    // A queued message can precede the capability ping if completing the
    // pairing transaction or committing a concurrent message took longer.
    final negotiate =
        !anonymous &&
        !live.negotiated &&
        value['ping'] != null &&
        value['live'] == 1;
    if (negotiate) live.authenticate();
    if (first || negotiate) radio.changed();
    if (value['ping'] != null) {
      acceptsRelay = value['relay'] == true;
      if (value['bridge'] == true && _courier.enabled) _courier.checkMail();
      pump();
    }
    if (value.keys.any(
      const {
        'offers',
        'request',
        'parcel',
        'custody',
        'mailbox',
        'incoming',
      }.contains,
    )) {
      await _courier.process(value);
      return;
    }
    if (anonymous) return;
    if (value['packet'] != null) {
      final packet = value['packet'] as MeshMap;
      final via = (value['via'] as List).cast<String>();
      _check(via.isNotEmpty && via.last == peer);
      if (await mesh._receive(packet, via: via)) {
        write({'accepted': packet['id']});
      } else {
        // Release this route's slot without treating a rejection as a hop.
        write({'declined': packet['id']});
      }
    } else if (value['declined'] != null) {
      if (inTransit.remove(value['declined'])) radio.pump();
    } else if (value['accepted'] != null) {
      final pid = value['accepted'] as String;
      if (inTransit.remove(pid)) {
        await mesh.markSent(pid);
        final q = mesh._queue.where((r) => r['id'] == pid).firstOrNull;
        if (q != null) {
          final handed =
              q.putIfAbsent('handed', () => <String, dynamic>{}) as MeshMap;
          handed[peer!] = mesh._now;
          await mesh._save();
        }
        if (q != null &&
            q['to'] == peer &&
            (q['from'] != mesh.id ||
                !mesh._events.any((r) => r['packet'] == pid))) {
          mesh._queue.remove(q);
          await mesh._save();
        }
        pump();
      }
    }
  }

  void _touch() {
    last = mesh._now;
    if (anonymous) return;
    mesh._direct[peer!] = last;
    mesh._contact(peer!)!['last'] = last;
  }

  void write(MeshMap payload) {
    if (_session == null || closed) return;
    final box = _session!.encrypt(
      _enc({'sender': challenge, 'i': _tx++, 'value': payload}),
    );
    _raw({'s': _b(box)});
  }

  void pump({String? retry}) {
    if (peer == null || closed || radio.reserveReached) return;
    _courier.pump();
    if (anonymous) return;
    final now = mesh._now;
    sent.removeWhere((k, t) => now - t > 120000);
    inTransit.removeWhere((k) => !sent.containsKey(k));
    final ready =
        mesh._queue.where((p) {
          if (p['expires'] <= now ||
              p['from'] == peer ||
              (p['via'] as List).contains(peer)) {
            return false;
          }
          // One active transport per neighbour. Prefer TCP, then Wi-Fi Aware,
          // then BLE. The persisted hand-off prevents duplicate forwarding
          // when a device reconnects over a different radio or restarts.
          int rank(_Link l) => l.key.startsWith('ble:a:')
              ? 1
              : l.key.startsWith('ble:')
              ? 2
              : 0;
          final best = radio.links.values
              .where((l) => l.peer == peer)
              .reduce((a, b) => rank(a) <= rank(b) ? a : b);
          if (!identical(best, this)) return false;
          final handed = (p['handed'] as MeshMap?) ?? const {};
          if (retry != null && p['id'] != retry) return false;
          if (retry == null &&
              radio.links.values.any(
                (l) =>
                    l.peer == peer &&
                    l.inTransit.contains(p['id']) &&
                    (l.sent[p['id']] ?? 0) > now - 120000,
              )) {
            return false;
          }
          if (retry == null &&
              (sent.containsKey(p['id']) ||
                  (handed[peer] ?? 0) > now - 120000)) {
            return false;
          }
          if (p['to'] == peer) return true;
          if (mesh.networkEnabled) return false;
          if (!acceptsRelay || (!mesh.relay && p['from'] != mesh.id)) {
            return false;
          }
          // Fido-style addressed handoffs. Limit each envelope to two
          // consenting couriers in total, independently of contact count.
          final couriers = <String>{
            ...handed.keys.cast<String>().where((s) => s != p['to']),
            for (final l in radio.links.values)
              if (l.peer != null &&
                  l.inTransit.contains(p['id']) &&
                  l.peer != p['to'])
                l.peer!,
          };
          if (!couriers.contains(peer) && couriers.length >= 2) return false;
          if (mesh._direct.containsKey(p['to'])) return false;
          return (p['via'] as List).length < _hopLimit - 1;
        }).toList()..sort((a, b) {
          final direct = (a['to'] == peer ? 0 : 1).compareTo(
            b['to'] == peer ? 0 : 1,
          );
          if (direct != 0) return direct;
          final priority = (a['priority'] as int).compareTo(b['priority']);
          return priority != 0
              ? priority
              : (a['held'] as int).compareTo(b['held']);
        });
    for (final p in ready.take(max(0, radio.batch - inTransit.length))) {
      sent[p['id']] = now;
      inTransit.add(p['id']);
      write({
        'packet': mesh._publicPacket(p),
        'via': [...p['via'] as List, mesh.id],
      });
    }
  }
}

/// Test adapter runs the actual framing, mutual challenge, signatures, queue,
/// receipts and retransmission protocol on independent TCP loopback endpoints.
/// It does not enable discovery, use the platform radios or add any contacts.
@visibleForTesting
Future<Future<void> Function()> connectMeshLoopback(
  MeshService a,
  MeshService b, {
  int? simulatedBlePayload,
  bool simulatedAware = false,
  Duration writeDelay = Duration.zero,
  Uint8List Function(Uint8List)? interceptLeft,
}) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final incoming = server.first;
  final left = await Socket.connect(InternetAddress.loopbackIPv4, server.port);
  final right = await incoming;
  await server.close();
  final key = _random();
  final leftId = simulatedAware
      ? 'ble:a:$key'
      : simulatedBlePayload == null
      ? key
      : 'ble:c:$key';
  final rightId = simulatedAware
      ? 'ble:a:$key'
      : simulatedBlePayload == null
      ? key
      : 'ble:p:$key';
  void attach(MeshService m, Socket s, String linkId) {
    final link = m._radio._link(
      linkId,
      (bytes) async {
        if (writeDelay > Duration.zero) await Future<void>.delayed(writeDelay);
        s.add(
          identical(m, a) && interceptLeft != null
              ? interceptLeft(bytes)
              : bytes,
        );
        await s.flush();
      },
      s.destroy,
      loopback: true,
    );
    s.listen(
      (bytes) {
        final part = max(1, simulatedBlePayload ?? bytes.length);
        for (int i = 0; i < bytes.length; i += part) {
          link.feed(bytes.sublist(i, min(i + part, bytes.length)));
        }
      },
      onDone: link.close,
      onError: (_) => link.close(),
    );
  }

  attach(a, left, leftId);
  attach(b, right, rightId);
  return () async {
    a._radio.links[leftId]?.close();
    b._radio.links[rightId]?.close();
    await Future<void>.delayed(const Duration(milliseconds: 10));
  };
}
