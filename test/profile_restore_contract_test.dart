import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:taste_ai/app/app_settings_controller.dart';
import 'package:taste_ai/core/l10n/app_strings.dart';
import 'package:taste_ai/data/preferences/app_preferences_store.dart';
import 'package:taste_ai/data/premium/premium_controller.dart';
import 'package:taste_ai/data/sync/google_drive_backup_service.dart';
import 'package:taste_ai/data/sync/profile_sync_controller.dart';
import 'package:taste_ai/domain/account/google_account_controller.dart';
import 'package:taste_ai/domain/backup/taste_backup_payload.dart';
import 'package:taste_ai/domain/recipe/recipe.dart';
import 'package:taste_ai/domain/recipe/recipe_catalog.dart';
import 'package:taste_ai/features/recipes/profile_screen.dart';
import 'package:taste_ai/features/recipes/recipe_controller.dart';

import 'premium_controller_test.dart' show FakePremiumService;

class MemoryStore
    implements GuardedFavoritePreferencesStore, GuardedSettingsPreferencesStore {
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

  @override
  Future<void> saveFavoriteIdsGuarded(
    Set<String> ids, void Function() beforeWrite,
  ) {
    beforeWrite();
    return saveFavoriteIds(ids);
  }

  @override
  Future<void> saveMetricUnitsGuarded(
    bool value, void Function() beforeWrite,
  ) {
    beforeWrite();
    return saveMetricUnits(value);
  }

  @override
  Future<void> saveLanguageCodeGuarded(
    String? value, void Function() beforeWrite,
  ) {
    beforeWrite();
    return saveLanguageCode(value);
  }
}

class QueuedSettingsStore extends MemoryStore {
  QueuedSettingsStore({required this.holdLanguage});
  final bool holdLanguage;
  final Completer<void> queued = Completer<void>();
  final Completer<void> ready = Completer<void>();
  int metricDispatches = 0;
  int languageDispatches = 0;

  @override
  Future<void> saveMetricUnitsGuarded(
    bool value, void Function() beforeWrite,
  ) async {
    if (!holdLanguage) {
      queued.complete();
      await ready.future;
    }
    beforeWrite();
    metricDispatches++;
    await saveMetricUnits(value);
  }

  @override
  Future<void> saveLanguageCodeGuarded(
    String? value, void Function() beforeWrite,
  ) async {
    if (holdLanguage) {
      queued.complete();
      await ready.future;
    }
    beforeWrite();
    languageDispatches++;
    await saveLanguageCode(value);
  }
}

class DispatchedMetricStore extends MemoryStore {
  final Completer<void> dispatched = Completer<void>();
  final Completer<void> committed = Completer<void>();
  int guardedLanguageDispatches = 0;

  @override
  Future<void> saveMetricUnitsGuarded(
    bool value, void Function() beforeWrite,
  ) async {
    beforeWrite();
    dispatched.complete();
    await committed.future;
    await saveMetricUnits(value);
  }

  @override
  Future<void> saveLanguageCodeGuarded(
    String? value, void Function() beforeWrite,
  ) async {
    beforeWrite();
    guardedLanguageDispatches++;
    await saveLanguageCode(value);
  }
}

class UncertainMetricStore extends MemoryStore {
  bool failRead = false;
  bool loseReply = true;
  int languageWrites = 0;

  @override
  Future<bool> loadMetricUnits() async {
    if (failRead) throw StateError('metric read unavailable');
    return super.loadMetricUnits();
  }

  @override
  Future<void> saveMetricUnits(bool value) async {
    await super.saveMetricUnits(value);
    if (loseReply) {
      failRead = true;
      throw StateError('metric write reply lost');
    }
  }

  @override
  Future<void> saveLanguageCode(String? value) async {
    languageWrites++;
    await super.saveLanguageCode(value);
  }
}

class PendingLocalMetricStore extends MemoryStore {
  final Completer<void> started = Completer<void>();
  final Completer<void> ready = Completer<void>();
  int writes = 0;

  @override
  Future<void> saveMetricUnits(bool value) async {
    if (writes++ == 0) {
      started.complete();
      await ready.future;
    }
    await super.saveMetricUnits(value);
  }
}

class QueuedRestoreStore extends MemoryStore {
  final Completer<void> favoriteQueued = Completer<void>();
  final Completer<void> favoriteReady = Completer<void>();

  @override
  Future<void> saveFavoriteIdsGuarded(
    Set<String> ids, void Function() beforeWrite,
  ) async {
    favoriteQueued.complete();
    await favoriteReady.future;
    await super.saveFavoriteIdsGuarded(ids, beforeWrite);
  }
}

class DispatchedRestoreStore extends MemoryStore {
  final Completer<void> dispatched = Completer<void>();
  final Completer<void> committed = Completer<void>();

  @override
  Future<void> saveFavoriteIdsGuarded(
    Set<String> ids, void Function() beforeWrite,
  ) async {
    beforeWrite();
    dispatched.complete();
    await committed.future;
    await saveFavoriteIds(ids);
  }
}

class PendingFavoriteStore extends MemoryStore {
  final Completer<void> writeGate = Completer<void>();

  @override
  Future<void> saveFavoriteIds(Set<String> ids) async {
    await writeGate.future;
    await super.saveFavoriteIds(ids);
  }
}

class TestGoogleAccount extends GoogleAccountController {
  int generation = 1;
  bool active = true;

  @override
  bool get signedIn => active;

  @override
  int get driveSessionGeneration => generation;

  @override
  Future<Map<String, String>?> authorizeDriveHeaders() async =>
      active ? <String, String>{'authorization': 'Bearer synthetic'} : null;

  void changeSession({required bool signedIn}) {
    generation++;
    active = signedIn;
  }
}

class ProfileTestGoogleAccount extends TestGoogleAccount {
  @override
  GoogleAccountSnapshot? get account => active
      ? const GoogleAccountSnapshot(id: 'test', email: 'test@example.invalid')
      : null;

  @override
  void changeSession({required bool signedIn}) {
    super.changeSession(signedIn: signedIn);
    notifyListeners();
  }
}

class FakeGoogleUser implements GoogleSignInAccount {
  FakeGoogleUser([this.id = 'synthetic-user']);

  @override
  final String id;

  @override
  String get email => 'synthetic@example.invalid';

  @override
  String? get displayName => null;

  @override
  String? get photoUrl => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeGoogleSignIn implements GoogleSignIn {
  final StreamController<GoogleSignInAuthenticationEvent> events =
      StreamController<GoogleSignInAuthenticationEvent>.broadcast(sync: true);
  Completer<GoogleSignInAccount> authentication = Completer<GoogleSignInAccount>();

  @override
  Stream<GoogleSignInAuthenticationEvent> get authenticationEvents => events.stream;

  @override
  Future<void> initialize({String? clientId, String? serverClientId,
      String? nonce, String? hostedDomain}) async {}

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<GoogleSignInAccount?>? attemptLightweightAuthentication({
    bool reportAllExceptions = false,
  }) => Future<GoogleSignInAccount?>.value(null);

  @override
  Future<GoogleSignInAccount> authenticate({
    List<String> scopeHint = const <String>[],
  }) => authentication.future;

  @override
  Future<void> signOut() async {}

  Future<void> close() async {
    await events.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

class PendingRecoveryStore extends UncertainBackupStore {
  final Completer<void> readStarted = Completer<void>();
  final Completer<void> readGate = Completer<void>();
  bool gateReads = false;

  @override
  Future<Set<String>> loadFavoriteIds() async {
    if (gateReads) {
      readStarted.complete();
      await readGate.future;
    }
    return super.loadFavoriteIds();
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
  TestWidgetsFlutterBinding.ensureInitialized();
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
    final TestGoogleAccount account = TestGoogleAccount();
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
    final TestGoogleAccount account = TestGoogleAccount();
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
    final TestGoogleAccount account = TestGoogleAccount();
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

  test('backup admitted for A does not upload after account changes to B', () async {
    final PendingFavoriteStore store = PendingFavoriteStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[_recipe('A')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final TestGoogleAccount account = TestGoogleAccount();
    final RecordingBackupService drive = RecordingBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account,
      driveBackupService: drive,
      recipeController: controller,
      settingsController: settings,
    );
    addTearDown(() {
      sync.dispose();
      account.dispose();
      settings.dispose();
      controller.dispose();
    });
    await controller.initialize();
    await settings.initialize();
    final Future<void> write = controller.setFavorite('A', true);
    final Future<void> backup = sync.backupNow();
    account.changeSession(signedIn: true);
    store.writeGate.complete();
    await write;
    await backup;
    expect(drive.uploads, isEmpty);
    expect(sync.errorCode, 'drive_session_changed');
  });

  test('download admitted before sign-out cannot restore local settings or favorites', () async {
    final MemoryStore store = MemoryStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[_recipe('A')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final TestGoogleAccount account = TestGoogleAccount();
    final DelayedBackupService drive = DelayedBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account,
      driveBackupService: drive,
      recipeController: controller,
      settingsController: settings,
    );
    addTearDown(() {
      sync.dispose();
      account.dispose();
      settings.dispose();
      controller.dispose();
    });
    await controller.initialize();
    await settings.initialize();
    final Future<void> restore = sync.restoreLatest();
    account.changeSession(signedIn: false);
    drive.download.complete(TasteBackupPayload(
      favoriteRecipeIds: <String>{'A'},
      metricUnits: false,
      languageCode: 'fr',
      createdAtUtc: DateTime.utc(2026, 12, 31),
    ));
    await restore;
    expect(sync.errorCode, 'drive_session_changed');
    expect(store.favorites, isEmpty);
    expect(store.metric, isTrue);
    expect(store.language, isNull);
  });

  test('signout invalidates same account and ignores unsolicited stale sign-in', () async {
    final FakeGoogleSignIn sdk = FakeGoogleSignIn();
    final GoogleAccountController account = GoogleAccountController(
      signIn: sdk, clientId: 'synthetic',
    );
    addTearDown(() async {
      account.dispose();
      await sdk.close();
    });
    await account.initialize();
    final FakeGoogleUser user = FakeGoogleUser();
    sdk.events.add(GoogleSignInAuthenticationEventSignIn(user: user));
    final int oldSession = account.driveSessionGeneration;
    expect(account.isDriveSessionCurrent(oldSession), isTrue);
    final Future<bool> oldAuth = account.signInInteractively();
    await account.signOut();
    sdk.events.add(GoogleSignInAuthenticationEventSignIn(user: user));
    sdk.authentication.completeError(StateError('stale auth failure'));
    expect(await oldAuth, isFalse);
    expect(account.status, GoogleAccountStatus.guest);
    expect(account.signedIn, isFalse);
    sdk.authentication = Completer<GoogleSignInAccount>();
    final Future<bool> newAuth = account.signInInteractively();
    sdk.events.add(GoogleSignInAuthenticationEventSignIn(user: user));
    expect(account.signedIn, isFalse);
    sdk.authentication.complete(user);
    expect(await newAuth, isTrue);
    expect(account.isDriveSessionCurrent(oldSession), isFalse);
    final int reconnectSession = account.driveSessionGeneration;
    expect(account.isDriveSessionCurrent(reconnectSession), isTrue);
    sdk.events.add(GoogleSignInAuthenticationEventSignIn(user: FakeGoogleUser()));
    expect(account.isDriveSessionCurrent(reconnectSession), isTrue);
    final FakeGoogleUser otherUser = FakeGoogleUser('synthetic-other');
    sdk.events.add(GoogleSignInAuthenticationEventSignIn(user: otherUser));
    expect(account.isDriveSessionCurrent(reconnectSession), isFalse);
    expect(account.status, GoogleAccountStatus.guest);
    expect(account.signedIn, isFalse);
    sdk.events.add(GoogleSignInAuthenticationEventSignIn(user: otherUser));
    expect(account.signedIn, isFalse);
    sdk.authentication = Completer<GoogleSignInAccount>();
    final Future<bool> otherAuth = account.signInInteractively();
    sdk.authentication.complete(otherUser);
    expect(await otherAuth, isTrue);
    expect(account.account?.id, otherUser.id);
    expect(account.isDriveSessionCurrent(reconnectSession), isFalse);
    expect(account.isDriveSessionCurrent(account.driveSessionGeneration), isTrue);
  });

  test('Drive upload suppresses PATCH/POST after delayed list changes session', () async {
    final TestGoogleAccount account = TestGoogleAccount();
    final Completer<http.Response> listing = Completer<http.Response>();
    final Completer<void> listed = Completer<void>();
    final List<String> methods = <String>[];
    final GoogleDriveBackupService drive = GoogleDriveBackupService(
      accountController: account,
      client: MockClient((http.Request request) async {
        methods.add(request.method);
        listed.complete();
        return listing.future;
      }),
    );
    addTearDown(() { drive.dispose(); account.dispose(); });
    final Future<void> upload = drive.upload(TasteBackupPayload(
      favoriteRecipeIds: <String>{'A'}, metricUnits: true, languageCode: null,
      createdAtUtc: DateTime.utc(2026, 12, 31),
    ));
    final Future<void> assertion = expectLater(upload, throwsA(
      isA<DriveBackupException>().having((e) => e.code, 'code', 'drive_session_changed'),
    ));
    await listed.future;
    account.changeSession(signedIn: true);
    listing.complete(http.Response('{"files":[{"id":"synthetic"}]}', 200));
    await assertion;
    expect(methods, <String>['GET']);
  });

  test('Drive download rejects payload if signout occurs during media GET', () async {
    final TestGoogleAccount account = TestGoogleAccount();
    final Completer<http.Response> media = Completer<http.Response>();
    final Completer<void> requested = Completer<void>();
    final GoogleDriveBackupService drive = GoogleDriveBackupService(
      accountController: account,
      client: MockClient((http.Request request) async {
        if (request.url.queryParameters['alt'] != 'media') {
          return http.Response('{"files":[{"id":"synthetic"}]}', 200);
        }
        requested.complete();
        return media.future;
      }),
    );
    addTearDown(() { drive.dispose(); account.dispose(); });
    final Future<TasteBackupPayload?> download = drive.downloadLatest();
    final Future<void> assertion = expectLater(download, throwsA(
      isA<DriveBackupException>().having((e) => e.code, 'code', 'drive_session_changed'),
    ));
    await requested.future;
    account.changeSession(signedIn: false);
    media.complete(http.Response(TasteBackupPayload(
      favoriteRecipeIds: <String>{'A'}, metricUnits: true, languageCode: null,
      createdAtUtc: DateTime.utc(2026, 12, 31),
    ).encode(), 200));
    await assertion;
  });

  test('restore fences queued recovery before saving stale account data', () async {
    final PendingRecoveryStore store = PendingRecoveryStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2, catalogVersion: 2,
        recipes: <Recipe>[_recipe('A'), _recipe('B')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final TestGoogleAccount account = TestGoogleAccount();
    final DelayedBackupService drive = DelayedBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account, driveBackupService: drive,
      recipeController: controller, settingsController: settings,
    );
    addTearDown(() { sync.dispose(); drive.dispose(); account.dispose();
      settings.dispose(); controller.dispose(); });
    await controller.initialize();
    await settings.initialize();
    await expectLater(controller.setFavorite('A', true), throwsStateError);
    store.gateReads = true;
    final Future<void> restore = sync.restoreLatest();
    drive.download.complete(TasteBackupPayload(
      favoriteRecipeIds: <String>{'B'}, metricUnits: false,
      languageCode: 'fr', createdAtUtc: DateTime.utc(2026, 12, 31),
    ));
    await store.readStarted.future;
    account.changeSession(signedIn: false);
    store.readGate.complete();
    await restore;
    expect(sync.errorCode, 'drive_session_changed');
    expect(store.favorites, <String>{'A'});
    expect(store.metric, isTrue);
    expect(store.language, isNull);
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
  test('real preferences store rejects undispatched guarded favorite write', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'tasteai.favorite_ids.v1': <String>['A'],
    });
    final SharedPreferencesAppPreferencesStore store =
        SharedPreferencesAppPreferencesStore();
    bool authorized = true;
    void guard() {
      if (!authorized) throw const DriveBackupException('drive_session_changed');
    }
    final Future<void> favorite =
        store.saveFavoriteIdsGuarded(<String>{'B'}, guard);
    final Future<void> check =
        expectLater(favorite, throwsA(isA<DriveBackupException>()));
    // The global serialized store schedules actual writes asynchronously.
    authorized = false;
    await check;
    expect(await store.loadFavoriteIds(), <String>{'A'});

    authorized = true;
    await store.saveFavoriteIdsGuarded(<String>{'B'}, guard);
    expect(await store.loadFavoriteIds(), <String>{'B'});
  });

  for (final bool changeAccount in <bool>[true, false]) {
    test('queued restore rejects ${changeAccount ? "account switch" : "local edit"} before dispatch', () async {
      final QueuedRestoreStore store = QueuedRestoreStore()
        ..favorites = <String>{'A'};
      final RecipeController controller = RecipeController(
        preferencesStore: store,
        catalogLoader: () async => RecipeCatalog(
          schemaVersion: 2, catalogVersion: 2,
          recipes: <Recipe>[_recipe('A'), _recipe('B')],
        ),
      );
      final AppSettingsController settings = AppSettingsController(store);
      final TestGoogleAccount account = TestGoogleAccount();
      final DelayedBackupService drive = DelayedBackupService();
      final ProfileSyncController sync = ProfileSyncController(
        accountController: account, driveBackupService: drive,
        recipeController: controller, settingsController: settings,
      );
      addTearDown(() { sync.dispose(); drive.dispose(); account.dispose();
        settings.dispose(); controller.dispose(); });
      await controller.initialize();
      await settings.initialize();
      final Future<void> restore = sync.restoreLatest();
      drive.download.complete(TasteBackupPayload(
        favoriteRecipeIds: <String>{'B'}, metricUnits: false,
        languageCode: 'fr', createdAtUtc: DateTime.utc(2026, 12, 31),
      ));
      await store.favoriteQueued.future;
      if (changeAccount) account.changeSession(signedIn: true);
      final Future<void> edit = controller.setFavorite('B', true);
      store.favoriteReady.complete();
      await restore;
      await edit;
      expect(sync.errorCode, changeAccount
          ? 'drive_session_changed'
          : 'favorites_changed_during_restore');
      expect(store.favorites, <String>{'A', 'B'});
      expect(controller.favoriteIds, <String>{'A', 'B'});
      expect(store.metric, isTrue);
      expect(store.language, isNull);
    });
  }

  test('already dispatched restore commits locally; later local edit wins and settings do not start', () async {
    final DispatchedRestoreStore store = DispatchedRestoreStore()
      ..favorites = <String>{'A'};
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2, catalogVersion: 2,
        recipes: <Recipe>[_recipe('A'), _recipe('B')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final TestGoogleAccount account = TestGoogleAccount();
    final DelayedBackupService drive = DelayedBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account, driveBackupService: drive,
      recipeController: controller, settingsController: settings,
    );
    addTearDown(() { sync.dispose(); drive.dispose(); account.dispose();
      settings.dispose(); controller.dispose(); });
    await controller.initialize();
    await settings.initialize();
    final Future<void> restore = sync.restoreLatest();
    drive.download.complete(TasteBackupPayload(
      favoriteRecipeIds: <String>{'B'}, metricUnits: false,
      languageCode: 'fr', createdAtUtc: DateTime.utc(2026, 12, 31),
    ));
    await store.dispatched.future;
    account.changeSession(signedIn: false);
    final Future<void> edit = controller.setFavorite('A', true);
    store.committed.complete();
    await restore;
    await edit;
    // A write already dispatched before invalidation is not rolled back.
    // The actor publishes its confirmed result, then applies the newer edit.
    expect(sync.errorCode, 'drive_session_changed');
    expect(store.favorites, <String>{'A', 'B'});
    expect(controller.favoriteIds, <String>{'A', 'B'});
    expect(store.metric, isTrue);
    expect(store.language, isNull);
  });

  test('real preferences store rejects stale queued settings and accepts later valid writes', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'tasteai.metric_units.v1': true,
      'tasteai.language_code.v1': 'it',
    });
    final SharedPreferencesAppPreferencesStore store =
        SharedPreferencesAppPreferencesStore();
    bool authorized = true;
    void guard() {
      if (!authorized) throw const DriveBackupException('drive_session_changed');
    }
    final Future<void> metric = store.saveMetricUnitsGuarded(false, guard);
    final Future<void> language = store.saveLanguageCodeGuarded('fr', guard);
    final Future<List<void>> checks = Future.wait<void>(<Future<void>>[
      expectLater(metric, throwsA(isA<DriveBackupException>())),
      expectLater(language, throwsA(isA<DriveBackupException>())),
    ]);
    authorized = false;
    await checks;
    expect(await store.loadMetricUnits(), isTrue);
    expect(await store.loadLanguageCode(), 'it');

    authorized = true;
    await store.saveMetricUnitsGuarded(false, guard);
    await store.saveLanguageCodeGuarded(null, guard);
    expect(await store.loadMetricUnits(), isFalse);
    expect(await store.loadLanguageCode(), isNull);
  });

  for (final bool holdLanguage in <bool>[false, true]) {
    test('queued settings reject session change with holdLanguage=$holdLanguage', () async {
      final QueuedSettingsStore store = QueuedSettingsStore(holdLanguage: holdLanguage)
        ..favorites = <String>{'A'};
      final RecipeController controller = RecipeController(
        preferencesStore: store,
        catalogLoader: () async => RecipeCatalog(
          schemaVersion: 2, catalogVersion: 2,
          recipes: <Recipe>[_recipe('A'), _recipe('B')],
        ),
      );
      final AppSettingsController settings = AppSettingsController(store);
      final TestGoogleAccount account = TestGoogleAccount();
      final DelayedBackupService drive = DelayedBackupService();
      final ProfileSyncController sync = ProfileSyncController(
        accountController: account, driveBackupService: drive,
        recipeController: controller, settingsController: settings,
      );
      addTearDown(() { sync.dispose(); drive.dispose(); account.dispose();
        settings.dispose(); controller.dispose(); });
      await controller.initialize();
      await settings.initialize();
      final Future<void> restore = sync.restoreLatest();
      drive.download.complete(TasteBackupPayload(
        favoriteRecipeIds: <String>{'B'}, metricUnits: false,
        languageCode: 'fr', createdAtUtc: DateTime.utc(2026, 12, 31),
      ));
      await store.queued.future;
      // First case is logout, second is another admitted account.
      account.changeSession(signedIn: holdLanguage);
      final Future<void> edit = settings.setLanguageCode('it');
      store.ready.complete();
      await restore;
      await edit;
      expect(sync.errorCode, 'drive_session_changed');
      expect(sync.restoreMayBePartial, isTrue);
      expect(store.favorites, <String>{'B'});
      expect(controller.favoriteIds, <String>{'B'});
      expect(store.metricDispatches, holdLanguage ? 1 : 0);
      expect(store.metric, holdLanguage ? isFalse : isTrue);
      expect(settings.metricUnits, store.metric);
      expect(store.languageDispatches, 0);
      expect(store.language, 'it');
      expect(settings.languageCode, 'it');
    });
  }

  test('settings edit during download blocks stale favorite and settings restore', () async {
    final MemoryStore store = MemoryStore()..favorites = <String>{'A'};
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2, catalogVersion: 2,
        recipes: <Recipe>[_recipe('A'), _recipe('B')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final TestGoogleAccount account = TestGoogleAccount();
    final DelayedBackupService drive = DelayedBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account, driveBackupService: drive,
      recipeController: controller, settingsController: settings,
    );
    addTearDown(() { sync.dispose(); drive.dispose(); account.dispose();
      settings.dispose(); controller.dispose(); });
    await controller.initialize();
    await settings.initialize();
    final Future<void> restore = sync.restoreLatest();
    await settings.setLanguageCode('it');
    drive.download.complete(TasteBackupPayload(
      favoriteRecipeIds: <String>{'B'}, metricUnits: false,
      languageCode: 'fr', createdAtUtc: DateTime.utc(2026, 12, 31),
    ));
    await restore;
    expect(sync.errorCode, 'settings_changed_during_restore');
    expect(sync.restoreMayBePartial, isFalse);
    expect(store.favorites, <String>{'A'});
    expect(controller.favoriteIds, <String>{'A'});
    expect(store.metric, isTrue);
    expect(settings.metricUnits, isTrue);
    expect(store.language, 'it');
    expect(settings.languageCode, 'it');
  });

  test('same-session local edit interrupts queued second setting without rollback', () async {
    final QueuedSettingsStore store = QueuedSettingsStore(holdLanguage: true);
    final AppSettingsController settings = AppSettingsController(store);
    addTearDown(settings.dispose);
    await settings.initialize();
    final Future<void> restore = settings.applyBackup(
      metricUnits: false, languageCode: 'fr',
      expectedGeneration: settings.mutationGeneration, beforeWrite: () {},
    );
    final Future<void> conflict = expectLater(
      restore, throwsA(isA<SettingsRestoreConflict>()),
    );
    await store.queued.future;
    final Future<void> local = settings.setLanguageCode('it');
    store.ready.complete();
    await conflict;
    await local;
    expect(store.metric, isFalse);
    expect(settings.metricUnits, isFalse);
    expect(store.languageDispatches, 0);
    expect(store.language, 'it');
    expect(settings.languageCode, 'it');
  });

  test('already dispatched metric commits visibly, logout prevents language', () async {
    final DispatchedMetricStore store = DispatchedMetricStore();
    final AppSettingsController settings = AppSettingsController(store);
    final TestGoogleAccount account = TestGoogleAccount();
    addTearDown(() { settings.dispose(); account.dispose(); });
    await settings.initialize();
    final int session = account.driveSessionGeneration;
    final Future<void> restore = settings.applyBackup(
      metricUnits: false, languageCode: 'fr',
      expectedGeneration: settings.mutationGeneration,
      beforeWrite: () {
        if (!account.isDriveSessionCurrent(session)) {
          throw const DriveBackupException('drive_session_changed');
        }
      },
    );
    final Future<void> interrupted =
        expectLater(restore, throwsA(isA<DriveBackupException>()));
    await store.dispatched.future;
    account.changeSession(signedIn: false);
    store.committed.complete();
    await interrupted;
    expect(store.metric, isFalse);
    expect(settings.metricUnits, isFalse);
    expect(store.guardedLanguageDispatches, 0);
    expect(store.language, isNull);
    expect(settings.languageCode, isNull);
  });

  test('ambiguous setting write keeps last confirmed state and blocks until authoritative recovery', () async {
    final UncertainMetricStore store = UncertainMetricStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2, catalogVersion: 2,
        recipes: <Recipe>[_recipe('A')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final TestGoogleAccount account = TestGoogleAccount();
    final RecordingBackupService drive = RecordingBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account, driveBackupService: drive,
      recipeController: controller, settingsController: settings,
    );
    addTearDown(() { sync.dispose(); drive.dispose(); account.dispose();
      settings.dispose(); controller.dispose(); });
    await controller.initialize();
    await settings.initialize();
    final Future<void> restore = sync.restoreLatest();
    drive.download.complete(TasteBackupPayload(
      favoriteRecipeIds: <String>{'A'}, metricUnits: false,
      languageCode: 'fr', createdAtUtc: DateTime.utc(2026, 12, 31),
    ));
    await restore;
    expect(sync.errorCode, 'restore_failed');
    expect(sync.restoreMayBePartial, isTrue);
    expect(store.metric, isFalse);
    expect(settings.metricUnits, isTrue);
    expect(settings.readRequired, isTrue);
    expect(settings.writeFailed, isTrue);
    expect(store.languageWrites, 0);
    await expectLater(settings.setLanguageCode('it'), throwsStateError);
    expect(store.languageWrites, 0);
    await sync.backupNow();
    expect(drive.uploads, isEmpty);
    expect(sync.errorCode, 'backup_failed');

    store.failRead = false;
    store.loseReply = false;
    await settings.setLanguageCode('it');
    expect(settings.readRequired, isFalse);
    expect(settings.writeFailed, isFalse);
    expect(settings.metricUnits, isFalse);
    expect(settings.languageCode, 'it');
    expect(store.language, 'it');
    expect(store.languageWrites, 1);
    await sync.backupNow();
    expect(drive.uploads.single.metricUnits, isFalse);
    expect(drive.uploads.single.languageCode, 'it');
  });

  for (final bool changeAccount in <bool>[false, true]) {
    test('backup snapshot orders local intents and gates session: changeAccount=$changeAccount', () async {
      final PendingLocalMetricStore store = PendingLocalMetricStore();
      final RecipeController controller = RecipeController(
        preferencesStore: store,
        catalogLoader: () async => RecipeCatalog(
          schemaVersion: 2, catalogVersion: 2,
          recipes: <Recipe>[_recipe('A')],
        ),
      );
      final AppSettingsController settings = AppSettingsController(store);
      final TestGoogleAccount account = TestGoogleAccount();
      final RecordingBackupService drive = RecordingBackupService();
      final ProfileSyncController sync = ProfileSyncController(
        accountController: account, driveBackupService: drive,
        recipeController: controller, settingsController: settings,
      );
      addTearDown(() { sync.dispose(); drive.dispose(); account.dispose();
        settings.dispose(); controller.dispose(); });
      await controller.initialize();
      await settings.initialize();
      final Future<void> first = settings.setMetricUnits(false);
      await store.started.future;
      expect(settings.metricUnits, isTrue); // confirmed, not optimistic
      final Future<void> backup = sync.backupNow();
      // This looks like a no-op against the current UI, but must be an
      // explicit later intent after the pending false write commits.
      final Future<void> second = settings.setMetricUnits(true);
      if (changeAccount) account.changeSession(signedIn: true);
      store.ready.complete();
      await first;
      await backup;
      await second;
      expect(store.writes, 2);
      expect(store.metric, isTrue);
      expect(settings.metricUnits, isTrue);
      if (changeAccount) {
        expect(drive.uploads, isEmpty);
        expect(sync.errorCode, 'drive_session_changed');
      } else {
        expect(drive.uploads.single.metricUnits, isFalse);
        expect(sync.status, ProfileSyncStatus.success);
      }
    });
  }

  test('unreadable local settings before restore leave favorites untouched', () async {
    final UncertainMetricStore store = UncertainMetricStore()
      ..favorites = <String>{'A'}
      ..failRead = true;
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2, catalogVersion: 2,
        recipes: <Recipe>[_recipe('A'), _recipe('B')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final TestGoogleAccount account = TestGoogleAccount();
    final DelayedBackupService drive = DelayedBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account, driveBackupService: drive,
      recipeController: controller, settingsController: settings,
    );
    addTearDown(() { sync.dispose(); drive.dispose(); account.dispose();
      settings.dispose(); controller.dispose(); });
    await controller.initialize();
    await settings.initialize();
    expect(settings.readRequired, isTrue);
    final Future<void> restore = sync.restoreLatest();
    drive.download.complete(TasteBackupPayload(
      favoriteRecipeIds: <String>{'B'}, metricUnits: false,
      languageCode: 'fr', createdAtUtc: DateTime.utc(2026, 12, 31),
    ));
    await restore;
    expect(sync.errorCode, 'restore_failed');
    expect(sync.restoreMayBePartial, isFalse);
    expect(store.favorites, <String>{'A'});
    expect(controller.favoriteIds, <String>{'A'});
    expect(store.metric, isTrue);
    expect(store.languageWrites, 0);
  });

  testWidgets('partial restore warning remains once after logout', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final DispatchedMetricStore store = DispatchedMetricStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2, catalogVersion: 2,
        recipes: <Recipe>[_recipe('A')],
      ),
    );
    final AppSettingsController settings = AppSettingsController(store);
    final ProfileTestGoogleAccount account = ProfileTestGoogleAccount();
    final DelayedBackupService drive = DelayedBackupService();
    final ProfileSyncController sync = ProfileSyncController(
      accountController: account, driveBackupService: drive,
      recipeController: controller, settingsController: settings,
    );
    final PremiumController premium =
        PremiumController(service: FakePremiumService(isConfigured: false));
    addTearDown(() { sync.dispose(); drive.dispose(); account.dispose();
      settings.dispose(); controller.dispose(); premium.dispose(); });
    await controller.initialize();
    await settings.initialize();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [AppStrings.delegate],
      home: Scaffold(body: ProfileScreen(
        settings: settings, recipeCount: 1, syncController: sync,
        premiumController: premium, onOpenPremium: () {},
      )),
    ));
    final String warning =
        const AppStrings(Locale('en')).restoreMayBePartial;
    expect(find.text(warning), findsNothing);
    final Future<void> restore = sync.restoreLatest();
    drive.download.complete(TasteBackupPayload(
      favoriteRecipeIds: <String>{'A'}, metricUnits: false,
      languageCode: 'fr', createdAtUtc: DateTime.utc(2026, 12, 31),
    ));
    await store.dispatched.future;
    account.changeSession(signedIn: false);
    store.committed.complete();
    await restore;
    await tester.pumpAndSettle();
    expect(account.account, isNull);
    expect(sync.status, ProfileSyncStatus.error);
    expect(sync.restoreMayBePartial, isTrue);
    expect(find.text(warning), findsOneWidget);
    account.changeSession(signedIn: true);
    await tester.pumpAndSettle();
    expect(find.text(warning), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

}
