import 'package:flutter/foundation.dart';

import '../../app/app_settings_controller.dart';
import '../../domain/account/google_account_controller.dart';
import '../../domain/backup/taste_backup_payload.dart';
import '../../features/recipes/recipe_controller.dart';
import 'google_drive_backup_service.dart';

enum ProfileSyncStatus {
  idle,
  uploading,
  restoring,
  success,
  empty,
  error,
}

class ProfileSyncController extends ChangeNotifier {
  ProfileSyncController({
    required GoogleAccountController accountController,
    required GoogleDriveBackupService driveBackupService,
    required RecipeController recipeController,
    required AppSettingsController settingsController,
  })  : _accountController = accountController,
        _driveBackupService = driveBackupService,
        _recipeController = recipeController,
        _settingsController = settingsController;

  final GoogleAccountController _accountController;
  final GoogleDriveBackupService _driveBackupService;
  final RecipeController _recipeController;
  final AppSettingsController _settingsController;

  ProfileSyncStatus _status = ProfileSyncStatus.idle;
  String _errorCode = '';
  bool _restoreMayBePartial = false;

  GoogleAccountController get accountController => _accountController;
  ProfileSyncStatus get status => _status;
  String get errorCode => _errorCode;
  bool get restoreMayBePartial => _restoreMayBePartial;

  void _requireSession(int session) {
    if (!_accountController.isDriveSessionCurrent(session)) {
      throw const DriveBackupException('drive_session_changed');
    }
  }

  bool get _busy => _status == ProfileSyncStatus.uploading ||
      _status == ProfileSyncStatus.restoring;

  Future<void> backupNow() async {
    if (_busy) return;
    final int session = _accountController.driveSessionGeneration;
    if (!_accountController.isDriveSessionCurrent(session)) return;
    final Future<List<Object>> snapshots = Future.wait<Object>(<Future<Object>>[
      _recipeController.favoriteIdsForBackup(),
      _settingsController.snapshotForBackup(),
    ]);
    final DateTime requestedAt = DateTime.now().toUtc();
    _status = ProfileSyncStatus.uploading;
    _errorCode = '';
    _restoreMayBePartial = false;
    notifyListeners();
    try {
      final List<Object> snapshot = await snapshots;
      final SettingsBackupSnapshot settings = snapshot[1] as SettingsBackupSnapshot;
      final TasteBackupPayload payload = TasteBackupPayload(
        favoriteRecipeIds: snapshot[0] as Set<String>,
        metricUnits: settings.metricUnits,
        languageCode: settings.languageCode,
        createdAtUtc: requestedAt,
      );
      _requireSession(session);
      await _driveBackupService.upload(payload);
      _requireSession(session);
      _status = ProfileSyncStatus.success;
    } on DriveBackupException catch (error) {
      _status = ProfileSyncStatus.error;
      _errorCode = error.code;
    } catch (_) {
      _status = ProfileSyncStatus.error;
      _errorCode = 'backup_failed';
    }
    notifyListeners();
  }

  Future<void> restoreLatest() async {
    if (_busy) return;
    final int session = _accountController.driveSessionGeneration;
    if (!_accountController.isDriveSessionCurrent(session)) return;
    final int favoriteGeneration = _recipeController.favoriteMutationGeneration;
    final int settingsGeneration = _settingsController.mutationGeneration;
    void requireRestoreAuthority() {
      _requireSession(session);
      _settingsController.requireRestoreGeneration(settingsGeneration);
    }
    _status = ProfileSyncStatus.restoring;
    _errorCode = '';
    _restoreMayBePartial = false;
    notifyListeners();
    try {
      final TasteBackupPayload? payload =
          await _driveBackupService.downloadLatest();
      _requireSession(session);
      if (payload == null) {
        _status = ProfileSyncStatus.empty;
        notifyListeners();
        return;
      }
      requireRestoreAuthority();
      await _settingsController.prepareRestore(
        settingsGeneration, () => _requireSession(session),
      );
      requireRestoreAuthority();
      // From this point an already-dispatched local write may commit even
      // if later authority or persistence checks fail. No pair rollback.
      _restoreMayBePartial = true;
      await _recipeController.replaceFavorites(
        payload.favoriteRecipeIds,
        expectedGeneration: favoriteGeneration,
        beforeWrite: requireRestoreAuthority,
      );
      requireRestoreAuthority();
      await _settingsController.applyBackup(
        metricUnits: payload.metricUnits,
        languageCode: payload.languageCode,
        expectedGeneration: settingsGeneration,
        beforeWrite: () => _requireSession(session),
      );
      _requireSession(session);
      _restoreMayBePartial = false;
      _status = ProfileSyncStatus.success;
    } on FavoriteRestoreConflict {
      _status = ProfileSyncStatus.error;
      _errorCode = 'favorites_changed_during_restore';
    } on SettingsRestoreConflict {
      _status = ProfileSyncStatus.error;
      _errorCode = 'settings_changed_during_restore';
    } on DriveBackupException catch (error) {
      _status = ProfileSyncStatus.error;
      _errorCode = error.code;
    } catch (_) {
      _status = ProfileSyncStatus.error;
      _errorCode = 'restore_failed';
    }
    notifyListeners();
  }
}
