import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:taste_ai/app/app_settings_controller.dart';
import 'package:taste_ai/data/preferences/app_preferences_store.dart';
import 'package:taste_ai/data/sync/google_drive_backup_service.dart';
import 'package:taste_ai/data/sync/profile_sync_controller.dart';
import 'package:taste_ai/domain/account/google_account_controller.dart';
import 'package:taste_ai/domain/backup/taste_backup_payload.dart';
import 'package:taste_ai/domain/recipe/recipe.dart';
import 'package:taste_ai/domain/recipe/recipe_catalog.dart';
import 'package:taste_ai/features/recipes/recipe_controller.dart';

class MemoryStore implements AppPreferencesStore {
  Set<String> favorites = <String>{};
  bool metric = true;
  String? language;
  String? index;

  @override
  Future<Set<String>> loadFavoriteIds() async =>
      Set<String>.from(favorites);
  @override
  Future<bool> loadMetricUnits() async => metric;
  @override
  Future<String?> loadLanguageCode() async => language;
  @override
  Future<String?> loadRecipeSearchIndex() async => index;
  @override
  Future<void> saveFavoriteIds(Set<String> ids) async =>
      favorites = Set<String>.from(ids);
  @override
  Future<void> saveLanguageCode(String? languageCode) async =>
      language = languageCode;
  @override
  Future<void> saveMetricUnits(bool metricUnits) async =>
      metric = metricUnits;
  @override
  Future<void> saveRecipeSearchIndex(String encodedIndex) async =>
      index = encodedIndex;
}

class PendingFavoriteStore extends MemoryStore {
  final Completer<void> writeGate = Completer<void>();

  @override
  Future<void> saveFavoriteIds(Set<String> ids) async {
    await writeGate.future;
    await super.saveFavoriteIds(ids);
  }
}

class DelayedBackupService implements GoogleDriveBackupService {
  final Completer<TasteBackupPayload?> download = Completer<TasteBackupPayload?>();

  @override
  Future<TasteBackupPayload?> downloadLatest() => download.future;

  @override
  Future<void> upload(TasteBackupPayload payload) async {
    throw UnsupportedError('No upload in restore fixture');
  }

  @override
  void dispose() {}
}

class RecordingBackupService extends DelayedBackupService {
  final List<TasteBackupPayload> uploads = <TasteBackupPayload>[];

  @override
  Future<void> upload(TasteBackupPayload payload) async => uploads.add(payload);
}

class UncertainBackupStore extends MemoryStore {
  bool failReads = false;

  @override
  Future<Set<String>> loadFavoriteIds() async {
    if (failReads) throw StateError('read unavailable');
    return super.loadFavoriteIds();
  }

  @override
  Future<void> saveFavoriteIds(Set<String> ids) async {
    await super.saveFavoriteIds(ids);
    throw StateError('write reply lost');
  }
}

Recipe _recipe(String id) => Recipe(
      id: id,
      slug: id,
      localized: <String, LocalizedRecipeText>{
        'it': LocalizedRecipeText(
          title: id,
          instructions: const <String>['Test'],
        ),
      },
      ingredients: const <RecipeIngredient>[],
      category: 'first_course',
      times: const RecipeTimes(
        prepMinutes: 1,
        cookMinutes: 1,
        restMinutes: 0,
      ),
      difficulty: 'easy',
      servings: 2,
      antiWaste: const AntiWasteInfo(enabled: false),
      premiumTier: 'free',
    );

void main() {
  test('restored favorites are filtered against the local catalog', () async {
    final MemoryStore store = MemoryStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[_recipe('A'), _recipe('B')],
      ),
    );
    await controller.initialize();

    await controller.replaceFavorites(<String>{'A', 'MISSING'});

    expect(controller.favoriteIds, <String>{'A'});
    expect(store.favorites, <String>{'A'});
    controller.dispose();
  });

  test('restore rejects favorites submitted during download before settings writes', () async {
    final PendingFavoriteStore store = PendingFavoriteStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[_recipe('A'), _recipe('B')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final GoogleAccountController account = GoogleAccountController();
    final DelayedBackupService drive = DelayedBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account,
      driveBackupService: drive,
      recipeController: controller,
      settingsController: settings,
    );
    addTearDown(() {
      sync.dispose();
      drive.dispose();
      account.dispose();
      settings.dispose();
      controller.dispose();
    });
    await controller.initialize();
    await settings.initialize();

    final Future<void> restore = sync.restoreLatest();
    final Future<void> localWrite = controller.toggleFavorite('B');
    // The local write is submitted but intentionally has not committed.
    drive.download.complete(TasteBackupPayload(
      favoriteRecipeIds: <String>{'A'},
      metricUnits: false,
      languageCode: 'fr',
      createdAtUtc: DateTime.utc(2026, 12, 30),
    ));
    try {
      // Flush the completed download without waiting for the local write.
      // A stale admission must fail now rather than queue behind that write.
      await Future<void>.delayed(Duration.zero);
      expect(sync.status, ProfileSyncStatus.error);
      expect(sync.errorCode, 'favorites_changed_during_restore');
      expect(settings.metricUnits, isTrue);
      expect(settings.languageCode, isNull);
      expect(store.metric, isTrue);
      expect(store.language, isNull);
    } finally {
      store.writeGate.complete();
      await localWrite;
      await restore;
    }
    expect(controller.favoriteIds, <String>{'B'});
    expect(store.favorites, <String>{'B'});
  });

  test('backup waits for earlier favorite write and excludes later submissions', () async {
    final PendingFavoriteStore store = PendingFavoriteStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[_recipe('A'), _recipe('B')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final GoogleAccountController account = GoogleAccountController();
    final RecordingBackupService drive = RecordingBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account,
      driveBackupService: drive,
      recipeController: controller,
      settingsController: settings,
    );
    addTearDown(() {
      sync.dispose();
      drive.dispose();
      account.dispose();
      settings.dispose();
      controller.dispose();
    });
    await controller.initialize();
    await settings.initialize();

    final Future<void> earlier = controller.setFavorite('A', true);
    final Future<void> backup = sync.backupNow();
    final Future<void> later = controller.setFavorite('B', true);
    try {
      await Future<void>.delayed(Duration.zero);
      expect(drive.uploads, isEmpty);
    } finally {
      store.writeGate.complete();
      await earlier;
      await backup;
      await later;
    }
    expect(sync.status, ProfileSyncStatus.success);
    expect(drive.uploads.single.favoriteRecipeIds, <String>{'A'});
    expect(controller.favoriteIds, <String>{'A', 'B'});
    expect(store.favorites, <String>{'A', 'B'});
  });

  test('backup does not upload when uncertain favorites cannot be read', () async {
    final UncertainBackupStore store = UncertainBackupStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[_recipe('A')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final GoogleAccountController account = GoogleAccountController();
    final RecordingBackupService drive = RecordingBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account,
      driveBackupService: drive,
      recipeController: controller,
      settingsController: settings,
    );
    addTearDown(() {
      sync.dispose();
      drive.dispose();
      account.dispose();
      settings.dispose();
      controller.dispose();
    });
    await controller.initialize();
    await settings.initialize();

    await expectLater(controller.setFavorite('A', true), throwsStateError);
    expect(store.favorites, <String>{'A'});
    store.failReads = true;
    await sync.backupNow();
    expect(sync.status, ProfileSyncStatus.error);
    expect(drive.uploads, isEmpty);

    store.failReads = false;
    await sync.backupNow();
    expect(sync.status, ProfileSyncStatus.success);
    expect(drive.uploads.single.favoriteRecipeIds, <String>{'A'});
  });

  test('settings backup application persists for reload', () async {
    final MemoryStore store = MemoryStore();
    final AppSettingsController settings =
        AppSettingsController(store);
    await settings.initialize();

    await settings.applyBackup(
      metricUnits: false,
      languageCode: 'fr',
    );

    expect(settings.metricUnits, isFalse);
    expect(settings.languageCode, 'fr');
    expect(store.metric, isFalse);
    expect(store.language, 'fr');
    settings.dispose();
  });
}
