import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:taste_ai/data/preferences/app_preferences_store.dart';
import 'package:taste_ai/domain/recipe/recipe.dart';
import 'package:taste_ai/domain/recipe/recipe_catalog.dart';
import 'package:taste_ai/features/recipes/recipe_controller.dart';

class FakePreferencesStore implements AppPreferencesStore {
  Set<String> favorites = <String>{};
  bool metric = true;
  String? language;
  String? searchIndex;

  @override
  Future<Set<String>> loadFavoriteIds() async => Set<String>.from(favorites);

  @override
  Future<bool> loadMetricUnits() async => metric;

  @override
  Future<String?> loadLanguageCode() async => language;

  @override
  Future<String?> loadRecipeSearchIndex() async => searchIndex;

  @override
  Future<void> saveFavoriteIds(Set<String> ids) async =>
      favorites = Set<String>.from(ids);

  @override
  Future<void> saveLanguageCode(String? languageCode) async =>
      language = languageCode;

  @override
  Future<void> saveMetricUnits(bool metricUnits) async => metric = metricUnits;

  @override
  Future<void> saveRecipeSearchIndex(String encodedIndex) async =>
      searchIndex = encodedIndex;
}

class UnavailableSearchCacheStore extends FakePreferencesStore {
  UnavailableSearchCacheStore({required this.failRead});

  final bool failRead;
  int saveAttempts = 0;

  @override
  Future<String?> loadRecipeSearchIndex() async {
    if (failRead) throw StateError('search cache unreadable');
    return super.loadRecipeSearchIndex();
  }

  @override
  Future<void> saveRecipeSearchIndex(String encodedIndex) async {
    saveAttempts++;
    throw StateError('optional search cache write rejected');
  }
}

class DelayedFavoritesStore extends FakePreferencesStore {
  final List<Set<String>> writes = <Set<String>>[];
  final List<Completer<void>> gates = <Completer<void>>[];

  @override
  Future<void> saveFavoriteIds(Set<String> ids) async {
    final Set<String> snapshot = Set<String>.of(ids);
    writes.add(snapshot);
    final Completer<void> gate = Completer<void>();
    gates.add(gate);
    await gate.future;
    favorites = snapshot;
  }
}

class UncertainFavoritesStore extends FakePreferencesStore {
  int writes = 0;
  bool failReads = false;

  @override
  Future<Set<String>> loadFavoriteIds() async {
    if (failReads) throw StateError('read unavailable');
    return super.loadFavoriteIds();
  }

  @override
  Future<void> saveFavoriteIds(Set<String> ids) async {
    writes++;
    favorites = Set<String>.of(ids);
    if (writes == 1) {
      // Simulate a platform write that did commit but its reply failed.
      throw StateError('write result uncertain');
    }
  }
}

Recipe _recipe(
  String id, {
  String category = 'first_course',
  bool antiWaste = false,
  List<String> ingredients = const <String>[],
}) {
  return Recipe(
    id: id,
    slug: id,
    localized: <String, LocalizedRecipeText>{
      'it': LocalizedRecipeText(
        title: id,
        instructions: const <String>['Test'],
      ),
    },
    ingredients: ingredients
        .map(
          (String value) => RecipeIngredient(
            ingredientId: value.toLowerCase(),
            localizedNames: <String, String>{'it': value, 'en': value},
            metric: IngredientAmount(raw: value),
            imperial: IngredientAmount(raw: value),
          ),
        )
        .toList(growable: false),
    category: category,
    times: const RecipeTimes(
      prepMinutes: 10,
      cookMinutes: 10,
      restMinutes: 0,
    ),
    difficulty: 'easy',
    servings: 2,
    antiWaste: AntiWasteInfo(enabled: antiWaste),
    premiumTier: 'free',
  );
}

void main() {
  test('favorites survive controller persistence contract', () async {
    final FakePreferencesStore store = FakePreferencesStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[_recipe('one')],
      ),
      random: Random(1),
    );

    await controller.initialize();
    await controller.toggleFavorite('one');

    expect(controller.isFavorite('one'), isTrue);
    expect(store.favorites, <String>{'one'});
    expect(store.searchIndex, isNotNull);
  });

  test('favorite writes serialize and failed writes stay unconfirmed', () async {
    final DelayedFavoritesStore store = DelayedFavoritesStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[_recipe('one'), _recipe('two')],
      ),
    );
    addTearDown(controller.dispose);
    await controller.initialize();

    final Future<void> first = controller.toggleFavorite('one');
    final Future<void> second = controller.toggleFavorite('two');
    final Future<void> secondFailure = expectLater(second, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    expect(store.writes, <Set<String>>[<String>{'one'}]);
    expect(controller.favoriteIds, isEmpty);

    store.gates[0].complete();
    await first;
    await Future<void>.delayed(Duration.zero);
    expect(controller.favoriteIds, <String>{'one'});
    expect(store.writes, <Set<String>>[
      <String>{'one'},
      <String>{'one', 'two'},
    ]);
    store.gates[1].completeError(StateError('write rejected'));
    await secondFailure;
    expect(controller.favoriteIds, <String>{'one'});
    expect(store.favorites, <String>{'one'});

    // A failed operation does not poison the write queue.
    final Future<void> third = controller.toggleFavorite('one');
    await Future<void>.delayed(Duration.zero);
    expect(store.writes.last, isEmpty);
    store.gates[2].complete();
    await third;
    expect(controller.favoriteIds, isEmpty);
    expect(store.favorites, isEmpty);
  });

  test('uncertain favorite write requires fresh read before another write', () async {
    final UncertainFavoritesStore store = UncertainFavoritesStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[_recipe('one'), _recipe('two')],
      ),
    );
    addTearDown(controller.dispose);
    await controller.initialize();

    await expectLater(controller.toggleFavorite('one'), throwsStateError);
    expect(store.favorites, <String>{'one'});
    expect(controller.favoriteIds, isEmpty);

    store.failReads = true;
    await expectLater(controller.toggleFavorite('two'), throwsStateError);
    expect(store.writes, 1);
    expect(store.favorites, <String>{'one'});
    expect(controller.favoriteIds, isEmpty);

    store.failReads = false;
    await controller.toggleFavorite('two');
    expect(store.writes, 2);
    expect(store.favorites, <String>{'one', 'two'});
    expect(controller.favoriteIds, <String>{'one', 'two'});
  });

  for (final bool initiallyFavorite in <bool>[false, true]) {
    test('same favorite intent survives lost write reply ($initiallyFavorite)', () async {
      final UncertainFavoritesStore store = UncertainFavoritesStore();
      store.favorites = <String>{'other', if (initiallyFavorite) 'one'};
      final RecipeController controller = RecipeController(
        preferencesStore: store,
        catalogLoader: () async => RecipeCatalog(
          schemaVersion: 2,
          catalogVersion: 2,
          recipes: <Recipe>[_recipe('one'), _recipe('other')],
        ),
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      final bool desired = !initiallyFavorite;
      final Set<String> expected = <String>{'other', if (desired) 'one'};
      await expectLater(
        controller.setFavorite('one', desired),
        throwsStateError,
      );
      expect(controller.isFavorite('one'), initiallyFavorite);
      expect(store.favorites, expected);

      // The visible heart still expresses the same intent. Recovery already
      // satisfies it, so do not invert it or perform a redundant write.
      await controller.setFavorite('one', desired);
      expect(controller.favoriteIds, expected);
      expect(store.favorites, expected);
      expect(store.writes, 1);
    });
  }

  test('rapid taps on the same unchanged heart express one membership intent', () async {
    final DelayedFavoritesStore store = DelayedFavoritesStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[_recipe('one')],
      ),
    );
    addTearDown(controller.dispose);
    await controller.initialize();

    final Future<void> first = controller.toggleFavorite('one');
    final Future<void> duplicate = controller.toggleFavorite('one');
    await Future<void>.delayed(Duration.zero);
    expect(store.writes, <Set<String>>[<String>{'one'}]);
    store.gates[0].complete();
    await first;
    await duplicate;
    expect(controller.isFavorite('one'), isTrue);
    expect(store.writes, hasLength(1));

    // After confirmation, the next tap is a genuine remove intent.
    final Future<void> remove = controller.toggleFavorite('one');
    await Future<void>.delayed(Duration.zero);
    expect(store.writes.last, isEmpty);
    store.gates[1].complete();
    await remove;
    expect(controller.favoriteIds, isEmpty);
    expect(store.favorites, isEmpty);
  });

  test('inspire uses unified retrieval filters', () async {
    final FakePreferencesStore store = FakePreferencesStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[
          _recipe('normal'),
          _recipe('eco', antiWaste: true),
        ],
      ),
      random: Random(1),
    );

    await controller.initialize();
    final Recipe? result = controller.inspire(antiWasteOnly: true);

    expect(result?.id, 'eco');
  });

  for (final bool failRead in <bool>[true, false]) {
    test('local catalog and search survive optional cache failure ($failRead)', () async {
      final UnavailableSearchCacheStore store =
          UnavailableSearchCacheStore(failRead: failRead)
            ..favorites = <String>{'zucchine'}
            ..searchIndex = failRead ? 'unread prior cache' : null;
      final RecipeController controller = RecipeController(
        preferencesStore: store,
        catalogLoader: () async => RecipeCatalog(
          schemaVersion: 2,
          catalogVersion: 2,
          recipes: <Recipe>[
            _recipe('zucchine', ingredients: <String>['Pasta', 'Zucchine']),
            _recipe('pomodoro', ingredients: <String>['Pasta', 'Pomodoro']),
          ],
        ),
      );
      addTearDown(controller.dispose);

      await controller.initialize();

      expect(controller.loading, isFalse);
      expect(controller.error, isNull);
      expect(controller.searchReady, isTrue);
      expect(controller.recipes.map((recipe) => recipe.id),
          <String>['zucchine', 'pomodoro']);
      expect(controller.favoriteIds, <String>{'zucchine'});
      expect(controller.searchRecipes(
        query: 'pasta zucch',
        languageCode: 'it',
      ).map((hit) => hit.recipe.id), <String>['zucchine']);
      expect(store.saveAttempts, failRead ? 0 : 1);
      expect(store.searchIndex, failRead ? 'unread prior cache' : null);
    });
  }

  test('controller search uses the unified full-text index', () async {
    final FakePreferencesStore store = FakePreferencesStore();
    final RecipeController controller = RecipeController(
      preferencesStore: store,
      catalogLoader: () async => RecipeCatalog(
        schemaVersion: 2,
        catalogVersion: 2,
        recipes: <Recipe>[
          _recipe('zucchine', ingredients: <String>['Pasta', 'Zucchine']),
          _recipe('pomodoro', ingredients: <String>['Pasta', 'Pomodoro']),
        ],
      ),
    );

    await controller.initialize();
    final results = controller.searchRecipes(
      query: 'pasta zucch',
      languageCode: 'it',
    );

    expect(results.map((hit) => hit.recipe.id), <String>['zucchine']);
  });
}
