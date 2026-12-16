import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

typedef _Json = Map<String, dynamic>;

const energyInterval = Duration(minutes: 2);
const _limit = 2 * 1024 * 1024;

Uri? _link(Object? value) {
  if (value is! String || value.length > 4096) return null;
  final uri = Uri.tryParse(value);
  return uri != null &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri
      : null;
}

DateTime? _time(Object? value) =>
    value is int && value > 0 && value <= 8640000000000000
    ? DateTime.fromMillisecondsSinceEpoch(value)
    : null;

String _text(Object? value) => value is String ? value.trim() : '';

enum EnergyKind {
  power('Strom'),
  storage('Gasspeicher'),
  gas('Gas'),
  news('Meldungen');

  const EnergyKind(this.title);
  final String title;
}

class EnergyRow {
  EnergyRow._(this._data);
  final _Json _data;
  String get code => _text(_data['code']);
  String get country => _text(_data['country']);
  String get title => _text(_data['title']);
  String get detail => _text(_data['detail']);
  Uri? get url => _link(_data['url']);
  String? get date {
    final raw = _text(_data['date']);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(raw)) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null || !parsed.toIso8601String().startsWith(raw)) {
      return null;
    }
    return raw.split('-').reversed.join('.');
  }

  int? get count => switch (_data['count']) {
    final int n when n >= 0 => n,
    _ => null,
  };
  num? get percent => switch (_data['percent']) {
    final num n when n.isFinite && n >= 0 => n,
    _ => null,
  };
  bool matches(String query) {
    final needle = query.trim().toLowerCase();
    return needle.isEmpty ||
        code.toLowerCase() == needle ||
        country.toLowerCase().contains(needle) ||
        title.toLowerCase().contains(needle) ||
        detail.toLowerCase().contains(needle);
  }
}

class EnergySource {
  EnergySource._(this._data, this.kind, this.rows);

  final _Json _data;
  final EnergyKind kind;
  final List<EnergyRow> rows;
  String get id => _text(_data['id']);
  String get name => _text(_data['name']);
  String get coverage => _text(_data['coverage']);
  Uri? get url => _link(_data['url']);
  DateTime? get lastSuccess => _time(_data['lastSuccess']);
  bool get stale => _data['stale'] != false || lastSuccess == null;

  static EnergySource? _parse(_Json obj) {
    final kind = EnergyKind.values
        .where((k) => k.name == obj['kind'])
        .firstOrNull;
    if (kind == null ||
        _text(obj['id']).isEmpty ||
        _text(obj['name']).isEmpty ||
        obj['rows'] is! List) {
      return null;
    }
    final rows = (obj['rows'] as List)
        .whereType<_Json>()
        .map(EnergyRow._)
        .where((r) => r.country.isNotEmpty || r.title.isNotEmpty)
        .toList(growable: false);
    return EnergySource._(obj, kind, rows);
  }
}

/// Public, device-wide information. No account, location or search history is
/// included in the file or in the network request.
class EnergyReport {
  EnergyReport._(this.checkedAt, this.sources);

  final DateTime? checkedAt;
  final List<EnergySource> sources;
  bool outdated(DateTime now) =>
      checkedAt == null ||
      now.difference(checkedAt!).abs() > const Duration(minutes: 5);

  factory EnergyReport.parse(Object? payload) {
    if (payload is! _Json ||
        payload['sources'] is! List ||
        payload['checkedAt'] is! int) {
      throw const FormatException('Ungültiger Energiestand');
    }
    final raw = payload['sources'] as List;
    final sources = raw
        .whereType<_Json>()
        .map(EnergySource._parse)
        .whereType<EnergySource>()
        .toList(growable: false);
    if (sources.isEmpty && raw.isNotEmpty) {
      throw const FormatException('Ungültige Quellen');
    }
    return EnergyReport._(_time(payload['checkedAt']), sources);
  }

  // After a service restart an upstream feed may be empty. Preserve an older
  // reading only for the same failed feed and retain its actual success time.
  EnergyReport withFallback(EnergyReport? previous) {
    if (previous == null) return this;
    final old = {for (final s in previous.sources) s.id: s};
    final combined = <EnergySource>[];
    for (final s in sources) {
      final last = old[s.id];
      if (s.stale &&
          s.rows.isEmpty &&
          last != null &&
          last.kind == s.kind &&
          last.rows.isNotEmpty) {
        combined.add(
          EnergySource._(
            {
              ...s._data,
              'stale': true,
              'rows': last._data['rows'],
              'lastSuccess': last._data['lastSuccess'],
            },
            s.kind,
            last.rows,
          ),
        );
      } else {
        combined.add(s);
      }
    }
    return EnergyReport._(checkedAt, combined);
  }

  Map<String, dynamic> toJson() => {
    'checkedAt': checkedAt?.millisecondsSinceEpoch ?? 0,
    'sources': [for (final s in sources) s._data],
  };
}

typedef SavedEnergy = ({EnergyReport report, DateTime savedAt});

abstract interface class EnergyRepository {
  Future<SavedEnergy?> read();
  Future<void> save(SavedEnergy value);
  Future<EnergyReport> fetch();
  void cancel();
}

class PublicEnergy implements EnergyRepository {
  PublicEnergy({Future<Directory> Function()? directory})
    : _directory = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _directory;
  HttpClient? _active;
  static final _uri = Uri.https('rescue.dorfspy.de', '/api/energy');

  Future<File> _file() async =>
      File('${(await _directory()).path}/energy-public-v1.json');

  @override
  Future<SavedEnergy?> read() async {
    final file = await _file();
    if (!await file.exists()) return null;
    if (await file.length() > _limit) throw const FormatException();
    final data = jsonDecode(await file.readAsString());
    if (data is! _Json) throw const FormatException();
    final time = _time(data['savedAt']);
    if (time == null) throw const FormatException();
    return (report: EnergyReport.parse(data['report']), savedAt: time);
  }

  @override
  Future<void> save(SavedEnergy value) async {
    final file = await _file();
    final bytes = utf8.encode(
      jsonEncode({
        'savedAt': value.savedAt.millisecondsSinceEpoch,
        'report': value.report.toJson(),
      }),
    );
    if (bytes.length > _limit) throw const FormatException();
    final draft = File('${file.path}.tmp');
    await draft.writeAsBytes(bytes, flush: true);
    await draft.rename(file.path);
  }

  @override
  Future<EnergyReport> fetch() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    _active = client;
    Future<EnergyReport> load() async {
      final request = await client.getUrl(_uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close();
      if (response.statusCode != 200) {
        throw const HttpException('Energiedienst');
      }
      final buffer = BytesBuilder(copy: false);
      await for (final bytes in response) {
        if (buffer.length + bytes.length > _limit) {
          throw const FormatException();
        }
        buffer.add(bytes);
      }
      return EnergyReport.parse(jsonDecode(utf8.decode(buffer.takeBytes())));
    }

    try {
      return await load().timeout(const Duration(seconds: 15));
    } finally {
      if (_active == client) _active = null;
      client.close(force: true);
    }
  }

  @override
  void cancel() {
    _active?.close(force: true);
    _active = null;
  }
}
