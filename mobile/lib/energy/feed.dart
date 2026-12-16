import 'dart:async';
import 'package:flutter/widgets.dart';

import 'data.dart';

/// One public snapshot for the whole application. The Dorfspy app keeps one
/// reference while it is running. An open page holds a separate reference.
/// A background transition always wins over either reference.
class EnergyFeed extends ChangeNotifier with WidgetsBindingObserver {
  EnergyFeed({EnergyRepository? repository, DateTime Function()? clock})
    : _repository = repository ?? PublicEnergy(),
      _clock = clock ?? DateTime.now;
  static final shared = EnergyFeed();

  final EnergyRepository _repository;
  final DateTime Function() _clock;
  Timer? _timer;
  Future<void>? _pending;
  int _readers = 0, _session = 0;

  EnergyReport? _report;
  DateTime? _savedAt;
  bool _cacheOnly = false, _storageError = false;
  String? _error;

  EnergyReport? get report => _report;
  DateTime? get savedAt => _savedAt;
  bool get cacheOnly => _cacheOnly;
  bool get storageError => _storageError;
  String? get error => _error;
  bool get busy => _pending != null;
  bool get outdated => _report?.outdated(_clock()) ?? true;

  void start() {
    final binding = WidgetsBinding.instance;
    if (_readers++ == 0) binding.addObserver(this);
    if (binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed) {
      _resume();
    }
  }

  void stop() {
    if (_readers == 0 || --_readers > 0) return;
    WidgetsBinding.instance.removeObserver(this);
    _pause();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resume();
    } else {
      _pause();
    }
  }

  void _resume() {
    if (_readers == 0) return;
    _timer ??= Timer.periodic(energyInterval, (_) => unawaited(refresh()));
    unawaited(refresh());
  }

  void _pause() {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    _session++;
    _pending = null;
    _repository.cancel();
  }

  Future<void> refresh() {
    if (_timer == null) return Future.value();
    final pending = _pending;
    if (pending != null) return pending;
    final session = _session;
    final task = _load(session).whenComplete(() {
      if (_session != session) return;
      _pending = null;
      notifyListeners();
    });
    _pending = task;
    notifyListeners();
    return task;
  }

  Future<void> _load(int session) async {
    if (_report == null) {
      try {
        final saved = await _repository.read();
        if (session != _session) return;
        if (saved != null) {
          _report = saved.report;
          _savedAt = saved.savedAt;
          _cacheOnly = true;
          notifyListeners();
        }
      } catch (_) {
        if (session != _session) return;
        _storageError = true;
      }
    }
    try {
      final result = await _repository.fetch();
      if (session != _session) return;
      final previous = _report;
      if (result.sources.isEmpty ||
          result.checkedAt == null ||
          (previous?.checkedAt != null &&
              result.checkedAt!.isBefore(previous!.checkedAt!))) {
        _report ??= result;
        _error = 'Der Dienst hat noch keinen neuen, geprüften Stand geliefert.';
        return;
      }
      final report = result.withFallback(previous);
      _error = null;
      _cacheOnly = false;
      _report = report;
      _savedAt = null;
      _storageError = false;
      notifyListeners();
      final saved = (report: report, savedAt: _clock());
      try {
        await _repository.save(saved);
        if (session == _session) _savedAt = saved.savedAt;
      } catch (_) {
        if (session == _session) _storageError = true;
      }
    } on FormatException {
      if (session == _session) {
        _error = 'Die Antwort ließ sich nicht auswerten.';
      }
    } catch (_) {
      if (session == _session) {
        _error = 'Abruf fehlgeschlagen. Prüfe deine Internetverbindung.';
      }
    }
  }

  @override
  void dispose() {
    if (_readers > 0) WidgetsBinding.instance.removeObserver(this);
    _readers = 0;
    _pause();
    super.dispose();
  }
}
