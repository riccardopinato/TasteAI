import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../data/preferences/app_preferences_store.dart';
import '../../domain/anti_waste/anti_waste_engine.dart';
import '../../domain/local_ai/local_ai_models.dart';
import '../../domain/local_ai/local_intelligence_runtime.dart';
import '../../domain/recipe/recipe.dart';
import '../../domain/recipe/recipe_catalog.dart';
import '../../domain/search/local_recipe_nearest_neighbors.dart';
import '../../domain/search/unified_recipe_retrieval_service.dart';

class FavoriteRestoreConflict implements Exception {
  const FavoriteRestoreConflict();
}

class RecipeController extends ChangeNotifier {
  RecipeController({
    required AppPreferencesStore preferencesStore,
    Future<RecipeCatalog> Function()? catalogLoader,
    Random? random,
    UnifiedRecipeRetrievalService? retrievalService,
    LocalIntelligenceRuntime? localIntelligenceRuntime,
  })  : _preferencesStore = preferencesStore,
        _catalogLoader = catalogLoader ?? RecipeCatalog.loadAsset,
        _random = random ?? Random(),
        _retrievalService = retrievalService ??
            UnifiedRecipeRetrievalService(preferencesStore: preferencesStore),
        _localIntelligenceRuntime =
            localIntelligenceRuntime ?? LocalIntelligenceRuntime();

  final AppPreferencesStore _preferencesStore;
  final Future<RecipeCatalog> Function() _catalogLoader;
  final Random _random;
  final UnifiedRecipeRetrievalService _retrievalService;
  final LocalIntelligenceRuntime _localIntelligenceRuntime;

  bool _loading = true;
  bool _disposed = false;
  Future<void> _favoriteWriteTail = Future<void>.value();
  int _favoriteMutationGeneration = 0;
  bool _favoriteReadRequired = false;
  Object? _error;
  List<Recipe> _recipes = const <Recipe>[];
  Set<String> _favoriteIds = <String>{};
  Recipe? _inspiredRecipe;

  bool get loading => _loading;
  Object? get error => _error;
  List<Recipe> get recipes => _recipes;
  Set<String> get favoriteIds => Set<String>.unmodifiable(_favoriteIds);
  int get favoriteMutationGeneration => _favoriteMutationGeneration;
  Recipe? get inspiredRecipe => _inspiredRecipe;
  bool get searchReady => _retrievalService.ready;
  int get indexedTermCount => _retrievalService.indexedTermCount;
  LocalAiRuntimeStatus get localAiStatus => _localIntelligenceRuntime.status;
  LocalModelDescriptor get localAiDescriptor => _localIntelligenceRuntime.descriptor;
  bool get localAiAvailable => _localIntelligenceRuntime.available;

  List<Recipe> get favoriteRecipes {
    return _recipes
        .where((Recipe recipe) => _favoriteIds.contains(recipe.id))
        .toList(growable: false);
  }

  List<String> get categories {
    final List<String> values = _recipes
        .map((Recipe recipe) => recipe.category)
        .where((String value) => value.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    return values;
  }

  Future<void> initialize() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final List<Object> values = await Future.wait<Object>(<Future<Object>>[
        _catalogLoader(),
        _preferencesStore.loadFavoriteIds(),
      ]);
      final RecipeCatalog catalog = values[0] as RecipeCatalog;
      _recipes = catalog.readyRecipes;
      _favoriteIds = values[1] as Set<String>;
      _favoriteIds = _favoriteIds
          .where((String id) => _recipes.any((Recipe recipe) => recipe.id == id))
          .toSet();

      await _retrievalService.initialize(
        recipes: _recipes,
        catalogVersion: catalog.catalogVersion,
      );
      await _localIntelligenceRuntime.initialize();
    } catch (error) {
      _error = error;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _localIntelligenceRuntime.dispose();
    super.dispose();
  }

  bool isFavorite(String recipeId) => _favoriteIds.contains(recipeId);

  Future<void> replaceFavorites(
    Set<String> ids, {
    int? expectedGeneration,
    void Function()? beforeWrite,
  }) {
    if (expectedGeneration != null &&
        expectedGeneration != _favoriteMutationGeneration) {
      return Future<void>.error(const FavoriteRestoreConflict());
    }
    final Set<String> requested = Set<String>.of(ids);
    // _mutateFavorites counts this submission synchronously. A later local
    // edit invalidates an undispatched remote replacement.
    final int? admittedGeneration = expectedGeneration == null
        ? null
        : _favoriteMutationGeneration + 1;
    void guard() {
      beforeWrite?.call();
      if (admittedGeneration != null &&
          _favoriteMutationGeneration != admittedGeneration) {
        throw const FavoriteRestoreConflict();
      }
    }
    return _mutateFavorites(() {
      guard();
      final Set<String> validIds = _recipes
          .map((Recipe recipe) => recipe.id)
          .toSet();
      return requested.where(validIds.contains).toSet();
    }, beforeDispatch:
        beforeWrite == null && expectedGeneration == null ? null : guard);
  }

  Future<void> toggleFavorite(String recipeId) =>
      setFavorite(recipeId, !isFavorite(recipeId));

  Future<void> setFavorite(String recipeId, bool desired) {
    // Capture the rendered heart's intended membership before waiting for
    // earlier writes or recovery. A retry of that intent must not invert an
    // earlier write whose platform reply was lost.
    return _mutateFavorites(() {
      final Set<String> next = Set<String>.of(_favoriteIds);
      if (desired) {
        next.add(recipeId);
      } else {
        next.remove(recipeId);
      }
      return next;
    }, skipUnchanged: true);
  }

  Future<Set<String>> favoriteIdsForBackup() {
    // Insert a snapshot in submission order, after already-requested writes
    // and before later mutations. Never upload an unresolved cached state.
    return _enqueueFavoriteOperation(() async {
      await _recoverFavoritesIfRequired();
      return Set<String>.unmodifiable(_favoriteIds);
    });
  }

  Future<void> _recoverFavoritesIfRequired() async {
    if (!_favoriteReadRequired) return;
    // A platform exception may occur after a write has committed. If the
    // authoritative read fails, keep recovery required and do not proceed.
    _favoriteIds = Set<String>.unmodifiable(
      await _preferencesStore.loadFavoriteIds(),
    );
    _favoriteReadRequired = false;
    if (!_disposed) notifyListeners();
  }

  Future<T> _enqueueFavoriteOperation<T>(Future<T> Function() operation) {
    if (_disposed) {
      return Future<T>.error(StateError('RecipeController disposed'));
    }
    final Future<T> result = _favoriteWriteTail.then((_) => operation());
    // Preserve failure for the caller but keep later operations admissible.
    _favoriteWriteTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  Future<void> _mutateFavorites(
    Set<String> Function() nextIds, {
    bool skipUnchanged = false,
    void Function()? beforeDispatch,
  }) {
    if (_disposed) {
      return Future<void>.error(StateError('RecipeController disposed'));
    }
    // Count submissions, including queued writes and failed attempts.
    _favoriteMutationGeneration++;
    return _enqueueFavoriteOperation(() async {
      await _recoverFavoritesIfRequired();
      final Set<String> next = Set<String>.unmodifiable(nextIds());
      if (skipUnchanged && setEquals(next, _favoriteIds)) return;
      bool dispatched = false;
      try {
        if (beforeDispatch == null) {
          dispatched = true;
          await _preferencesStore.saveFavoriteIds(next);
        } else {
          final AppPreferencesStore store = _preferencesStore;
          if (store is! GuardedFavoritePreferencesStore) {
            throw StateError('Restore store has no guarded write capability');
          }
          await store.saveFavoriteIdsGuarded(next, () {
            beforeDispatch();
            dispatched = true;
          });
        }
      } catch (_) {
        // A rejected pre-dispatch guard made no write. Only a possibly
        // dispatched failure needs the existing authoritative-read recovery.
        if (dispatched) _favoriteReadRequired = true;
        rethrow;
      }
      // Publish only the confirmed local write, even if its account has
      // since changed: a dispatched write is not rolled back. Later local
      // edits are serialized after it. A user action submitted
      // before dispose still saves without notifying disposed listeners.
      _favoriteIds = next;
      if (!_disposed) notifyListeners();
    });
  }

  List<RecipeRetrievalHit> searchRecipes({
    String query = '',
    String languageCode = 'en',
    int? maxMinutes,
    String? category,
    String? difficulty,
    bool antiWasteOnly = false,
    Set<String> requiredDiets = const <String>{},
    Set<String> excludedAllergens = const <String>{},
    Set<String> requiredTechniques = const <String>{},
    int? limit,
  }) {
    return _retrievalService.searchSmart(
      text: query,
      languageCode: languageCode,
      maxMinutes: maxMinutes,
      category: category,
      difficulty: difficulty,
      antiWasteOnly: antiWasteOnly,
      requiredDiets: requiredDiets,
      excludedAllergens: excludedAllergens,
      requiredTechniques: requiredTechniques,
      limit: limit,
    );
  }

  /// Source-grounded P2 similarity, no persistent preference/model or writes.
  List<RelatedRecipeHit> relatedRecipes(
    Recipe reference, {
    bool includePremium = false,
    int limit = 3,
    Set<String> excludedAllergens = const {},
  }) =>
      LocalRecipeNearestNeighbors.nearest(
        reference: reference,
        available: _recipes,
        includePremium: includePremium,
        excludedAllergens: excludedAllergens,
        limit: limit,
      );

  List<AntiWasteSuggestion> antiWasteSuggestions({
    required String input,
    String languageCode = 'it',
    int limit = 8,
  }) {
    return AntiWasteEngine(retrievalService: _retrievalService).suggest(
      input: input,
      languageCode: languageCode,
      limit: limit,
    );
  }

  Recipe? inspire({
    String? category,
    String? difficulty,
    bool antiWasteOnly = false,
  }) {
    final List<RecipeRetrievalHit> hits = searchRecipes(
      category: category,
      difficulty: difficulty,
      antiWasteOnly: antiWasteOnly,
    );
    _inspiredRecipe = hits.isEmpty
        ? null
        : hits[_random.nextInt(hits.length)].recipe;
    notifyListeners();
    return _inspiredRecipe;
  }
}
