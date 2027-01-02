import 'package:flutter/material.dart';

import '../data/preferences/app_preferences_store.dart';

class SettingsRestoreConflict implements Exception {
  const SettingsRestoreConflict();
}

class SettingsBackupSnapshot {
  const SettingsBackupSnapshot(this.metricUnits, this.languageCode);

  final bool metricUnits;
  final String? languageCode;
}

class AppSettingsController extends ChangeNotifier {
  AppSettingsController(this._store);

  final AppPreferencesStore _store;

  bool _metricUnits = true;
  String? _languageCode;
  bool _metricReadRequired = true;
  bool _languageReadRequired = true;
  bool _writeFailed = false;
  bool _disposed = false;
  int _mutationGeneration = 0;
  Future<void> _writeTail = Future<void>.value();

  bool get metricUnits => _metricUnits;
  String? get languageCode => _languageCode;
  Locale? get locale => _languageCode == null ? null : Locale(_languageCode!);
  bool get readRequired => _metricReadRequired || _languageReadRequired;
  bool get writeFailed => _writeFailed;
  int get mutationGeneration => _mutationGeneration;

  void requireRestoreGeneration(int expected) {
    if (_mutationGeneration != expected) {
      throw const SettingsRestoreConflict();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<T> _enqueue<T>(Future<T> Function() operation) {
    if (_disposed) {
      return Future<T>.error(StateError('AppSettingsController disposed'));
    }
    final Future<T> result = _writeTail.then((_) => operation());
    _writeTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  Future<void> _recoverIfRequired() async {
    // Successful reads publish authoritative values individually. If a
    // read fails, leave that field unresolved and do not dispatch a write.
    if (_metricReadRequired) {
      _metricUnits = await _store.loadMetricUnits();
      _metricReadRequired = false;
      _notify();
    }
    if (_languageReadRequired) {
      _languageCode = await _store.loadLanguageCode();
      _languageReadRequired = false;
      _notify();
    }
  }

  Future<void> initialize() => _enqueue(() async {
    try {
      await _recoverIfRequired();
    } catch (_) {
      // The app initializes this controller without awaiting its result.
      // Keep the unresolved flag visible and allow a later explicit retry.
      _notify();
    }
  });

  Future<SettingsBackupSnapshot> snapshotForBackup() => _enqueue(() async {
    await _recoverIfRequired();
    return SettingsBackupSnapshot(_metricUnits, _languageCode);
  });

  Future<void> prepareRestore(int expectedGeneration, void Function() beforeWrite) =>
      _enqueue(() async {
        beforeWrite();
        requireRestoreGeneration(expectedGeneration);
        if (_store is! GuardedSettingsPreferencesStore) {
          throw StateError('Restore store has no guarded settings capability');
        }
        // Reject known unreadable local state before the favorites phase.
        await _recoverIfRequired();
        beforeWrite();
        requireRestoreGeneration(expectedGeneration);
      });

  Future<void> applyBackup({
    required bool metricUnits,
    required String? languageCode,
    int? expectedGeneration,
    void Function()? beforeWrite,
  }) {
    if (_disposed) {
      return Future<void>.error(StateError('AppSettingsController disposed'));
    }
    if ((expectedGeneration == null) != (beforeWrite == null)) {
      return Future<void>.error(ArgumentError(
        'Restore requires both generation and account authority',
      ));
    }
    if (expectedGeneration != null &&
        expectedGeneration != _mutationGeneration) {
      return Future<void>.error(const SettingsRestoreConflict());
    }
    // Reserve this submission; later local intents invalidate any
    // undispatched field even if the displayed value looked unchanged.
    final int admittedGeneration = ++_mutationGeneration;
    void guard() {
      beforeWrite?.call();
      requireRestoreGeneration(admittedGeneration);
    }

    return _enqueue(() async {
      guard();
      await _recoverIfRequired();
      guard();
      await _saveMetric(metricUnits, guard: guard);
      guard();
      await _saveLanguage(languageCode, guard: guard);
      guard();
    });
  }

  Future<void> setMetricUnits(bool value) {
    _mutationGeneration++;
    return _enqueue(() async {
      await _recoverIfRequired();
      if (_metricUnits != value) {
        await _saveMetric(value);
      } else {
        _writeFailed = false;
        _notify();
      }
    });
  }

  Future<void> setLanguageCode(String? value) {
    _mutationGeneration++;
    return _enqueue(() async {
      await _recoverIfRequired();
      if (_languageCode != value) {
        await _saveLanguage(value);
      } else {
        _writeFailed = false;
        _notify();
      }
    });
  }

  Future<void> _saveMetric(bool value, {void Function()? guard}) async {
    bool dispatched = false;
    try {
      if (guard == null) {
        dispatched = true;
        await _store.saveMetricUnits(value);
      } else {
        final AppPreferencesStore store = _store;
        if (store is! GuardedSettingsPreferencesStore) {
          throw StateError('Restore store has no guarded settings capability');
        }
        await store.saveMetricUnitsGuarded(value, () {
          guard();
          dispatched = true;
        });
      }
    } catch (_) {
      if (dispatched) {
        _metricReadRequired = true;
        await _recoverAfterWriteFailure();
      }
      rethrow;
    }
    // Do not suppress a confirmed local commit on session invalidation.
    // The settings actor serializes newer local edits after this commit.
    _metricUnits = value;
    _writeFailed = false;
    _notify();
  }

  Future<void> _saveLanguage(String? value, {void Function()? guard}) async {
    bool dispatched = false;
    try {
      if (guard == null) {
        dispatched = true;
        await _store.saveLanguageCode(value);
      } else {
        final AppPreferencesStore store = _store;
        if (store is! GuardedSettingsPreferencesStore) {
          throw StateError('Restore store has no guarded settings capability');
        }
        await store.saveLanguageCodeGuarded(value, () {
          guard();
          dispatched = true;
        });
      }
    } catch (_) {
      if (dispatched) {
        _languageReadRequired = true;
        await _recoverAfterWriteFailure();
      }
      rethrow;
    }
    _languageCode = value == null || value.isEmpty ? null : value;
    _writeFailed = false;
    _notify();
  }

  Future<void> _recoverAfterWriteFailure() async {
    _writeFailed = true;
    _notify();
    try {
      await _recoverIfRequired();
    } catch (_) {
      // The dispatched write may have committed; never restore the old
      // value or proceed with another write/backup from unresolved state.
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _mutationGeneration++;
    super.dispose();
  }
}
