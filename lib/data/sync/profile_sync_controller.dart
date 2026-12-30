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

  GoogleAccountController get accountController => _accountController;
  ProfileSyncStatus get status => _status;
  String get errorCode => _errorCode;

  Future<void> backupNow() async {
    final Future<Set<String>> favorites = _recipeController.favoriteIdsForBackup();
    final bool metricUnits = _settingsController.metricUnits;
    final String? languageCode = _settingsController.languageCode;
    final DateTime requestedAt = DateTime.now().toUtc();
    _status = ProfileSyncStatus.uploading;
    _errorCode = '';
    notifyListeners();
    try {
      final TasteBackupPayload payload = TasteBackupPayload(
        favoriteRecipeIds: await favorites,
        metricUnits: metricUnits,
        languageCode: languageCode,
        createdAtUtc: requestedAt,
      );
      await _driveBackupService.upload(payload);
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
    final int favoriteGeneration = _recipeController.favoriteMutationGeneration;
    _status = ProfileSyncStatus.restoring;
    _errorCode = '';
    notifyListeners();
    try {
      final TasteBackupPayload? payload =
          await _driveBackupService.downloadLatest();
      if (payload == null) {
        _status = ProfileSyncStatus.empty;
        notifyListeners();
        return;
      }
      await _recipeController.replaceFavorites(
        payload.favoriteRecipeIds,
        expectedGeneration: favoriteGeneration,
      );
      await _settingsController.applyBackup(
        metricUnits: payload.metricUnits,
        languageCode: payload.languageCode,
      );
      _status = ProfileSyncStatus.success;
    } on FavoriteRestoreConflict {
      _status = ProfileSyncStatus.error;
      _errorCode = 'favorites_changed_during_restore';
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
