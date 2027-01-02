import 'package:flutter_test/flutter_test.dart';
import 'package:taste_ai/domain/search/full_text_recipe_index.dart';
import 'package:taste_ai/data/preferences/app_preferences_store.dart';
import 'package:taste_ai/domain/recipe/recipe.dart';
import 'package:taste_ai/domain/search/unified_recipe_retrieval_service.dart';

class MemoryStore implements AppPreferencesStore {
  String? index;

  @override
  Future<Set<String>> loadFavoriteIds() async => <String>{};
  @override
  Future<bool> loadMetricUnits() async => true;
  @override
  Future<String?> loadLanguageCode() async => null;
  @override
  Future<String?> loadRecipeSearchIndex() async => index;
  @override
  Future<void> saveFavoriteIds(Set<String> ids) async {}
  @override
  Future<void> saveLanguageCode(String? languageCode) async {}
  @override
  Future<void> saveMetricUnits(bool metricUnits) async {}
  @override
  Future<void> saveRecipeSearchIndex(String encodedIndex) async {
    index = encodedIndex;
  }
}

Recipe _recipe(
  int index, {
  String alias = 'originalflavor',
  String summary = '',
  String chefTips = '',
  String instruction = 'Cook it.',
  String? ingredientName,
  String category = 'main_course',
  String difficulty = 'easy',
  List<String> subcategories = const <String>[],
  List<String> diets = const <String>[],
  List<String> allergens = const <String>[],
}) {
  final String uniqueIngredient = 'ingredient' + index.toString();
  return Recipe(
    id: 'R_' + index.toString(),
    slug: 'recipe-' + index.toString(),
    localized: <String, LocalizedRecipeText>{
      'en': LocalizedRecipeText(
        title: 'Recipe ' + index.toString(),
        summary: summary,
        chefTips: chefTips,
        instructions: <String>[instruction],
      ),
    },
    ingredients: <RecipeIngredient>[
      RecipeIngredient(
        ingredientId: uniqueIngredient,
        localizedNames: <String, String>{
          'en': ingredientName ?? uniqueIngredient,
        },
        metric: IngredientAmount(raw: uniqueIngredient),
        imperial: IngredientAmount(raw: uniqueIngredient),
      ),
    ],
    searchAliases: <String>[alias],
    category: category,
    subcategories: subcategories,
    diets: diets,
    allergens: allergens,
    times: const RecipeTimes(
      prepMinutes: 5,
      cookMinutes: 10,
      restMinutes: 0,
    ),
    difficulty: difficulty,
    servings: 2,
    antiWaste: const AntiWasteInfo(enabled: false),
    premiumTier: 'free',
  );
}

void main() {
  test('changed alias invalidates a same-version persistent index', () async {
    final store = MemoryStore();
    final first = UnifiedRecipeRetrievalService(preferencesStore: store);
    await first.initialize(recipes: [_recipe(1)], catalogVersion: 13);
    expect(
      first.search(const RecipeRetrievalQuery(text: 'originalflavor')).single.recipe.id,
      'R_1',
    );
    final second = UnifiedRecipeRetrievalService(preferencesStore: store);
    await second.initialize(
      recipes: [_recipe(1, alias: 'updatedflavor')],
      catalogVersion: 13,
    );
    expect(
      second.search(const RecipeRetrievalQuery(text: 'updatedflavor')).single.recipe.id,
      'R_1',
    );
    expect(second.search(const RecipeRetrievalQuery(text: 'originalflavor')), isEmpty);
  });

  test('legacy unprefixed cache cannot match a v2 signature', () async {
    final MemoryStore store = MemoryStore();
    final List<Recipe> recipes = <Recipe>[_recipe(1, alias: 'currentflavor')];
    final String signature = recipeIndexSignature(recipes, 13);
    expect(signature, startsWith('v2:'));
    // Even an old-format cache with an identical hash suffix must rebuild.
    store.index = FullTextRecipeIndex.build(
      <Recipe>[_recipe(1, alias: 'legacyflavor')],
    ).encodeSnapshot(signature.substring(3));
    final UnifiedRecipeRetrievalService service =
        UnifiedRecipeRetrievalService(preferencesStore: store);
    await service.initialize(recipes: recipes, catalogVersion: 13);
    expect(service.search(const RecipeRetrievalQuery(text: 'legacyflavor')),
        isEmpty);
    expect(service.search(const RecipeRetrievalQuery(text: 'currentflavor'))
        .single.recipe.id, 'R_1');
    expect(store.index, contains(signature));
  });

  test('every omitted text and classification field invalidates cached postings',
      () async {
    final List<({
      Recipe baseline,
      Recipe changed,
      String before,
      String after
    })> cases = [
      (
        baseline: _recipe(1, summary: 'oldsummary'),
        changed: _recipe(1, summary: 'newsummary'),
        before: 'oldsummary',
        after: 'newsummary',
      ),
      (
        baseline: _recipe(1, chefTips: 'oldtips'),
        changed: _recipe(1, chefTips: 'newtips'),
        before: 'oldtips',
        after: 'newtips',
      ),
      (
        baseline: _recipe(1),
        changed: _recipe(1, instruction: 'newinstruction'),
        before: 'cook',
        after: 'newinstruction',
      ),
      (
        baseline: _recipe(1, ingredientName: 'oldingredientname'),
        changed: _recipe(1, ingredientName: 'newingredientname'),
        before: 'oldingredientname',
        after: 'newingredientname',
      ),
      (
        baseline: _recipe(1),
        changed: _recipe(1, category: 'newcategory'),
        before: 'main_course',
        after: 'newcategory',
      ),
      (
        baseline: _recipe(1),
        changed: _recipe(1, difficulty: 'newdifficulty'),
        before: 'easy',
        after: 'newdifficulty',
      ),
      (
        baseline: _recipe(1, subcategories: <String>['oldsubcategory']),
        changed: _recipe(1, subcategories: <String>['newsubcategory']),
        before: 'oldsubcategory',
        after: 'newsubcategory',
      ),
      (
        baseline: _recipe(1, diets: <String>['olddiet']),
        changed: _recipe(1, diets: <String>['newdiet']),
        before: 'olddiet',
        after: 'newdiet',
      ),
      (
        baseline: _recipe(1, allergens: <String>['oldallergen']),
        changed: _recipe(1, allergens: <String>['newallergen']),
        before: 'oldallergen',
        after: 'newallergen',
      ),
    ];
    for (final item in cases) {
      final MemoryStore store = MemoryStore();
      final UnifiedRecipeRetrievalService first =
          UnifiedRecipeRetrievalService(preferencesStore: store);
      await first.initialize(recipes: <Recipe>[item.baseline], catalogVersion: 13);
      expect(first.search(RecipeRetrievalQuery(text: item.before)).single.recipe.id,
          'R_1');
      expect(first.search(RecipeRetrievalQuery(text: item.after)), isEmpty);

      final UnifiedRecipeRetrievalService second =
          UnifiedRecipeRetrievalService(preferencesStore: store);
      await second.initialize(
        recipes: <Recipe>[item.changed], catalogVersion: 13,
      );
      expect(second.search(RecipeRetrievalQuery(text: item.after))
          .single.recipe.id, 'R_1');
      expect(second.search(RecipeRetrievalQuery(text: item.before)), isEmpty);
    }
  });

  test('same-version catalog reorder invalidates capped prefix traversal',
      () async {
    final MemoryStore store = MemoryStore();
    final List<Recipe> recipes = List<Recipe>.generate(
      161,
      (int index) => _recipe(index, alias: 'prefixflavor${index}'),
    );
    const RecipeRetrievalQuery query =
        RecipeRetrievalQuery(text: 'prefixflavor');
    final UnifiedRecipeRetrievalService first =
        UnifiedRecipeRetrievalService(preferencesStore: store);
    await first.initialize(recipes: recipes, catalogVersion: 13);
    Set<String> ids(UnifiedRecipeRetrievalService service) =>
        service.search(query).map((hit) => hit.recipe.id).toSet();
    expect(ids(first), hasLength(160));
    expect(ids(first), contains('R_0'));
    expect(ids(first), isNot(contains('R_160')));

    final List<Recipe> reordered = recipes.reversed.toList();
    final UnifiedRecipeRetrievalService second =
        UnifiedRecipeRetrievalService(preferencesStore: store);
    await second.initialize(recipes: reordered, catalogVersion: 13);
    expect(ids(second), hasLength(160));
    expect(ids(second), contains('R_160'));
    expect(ids(second), isNot(contains('R_0')));
  });

  test('unified retrieval remains correct with a 1500 recipe catalog', () async {
    final UnifiedRecipeRetrievalService service =
        UnifiedRecipeRetrievalService(
      preferencesStore: MemoryStore(),
    );
    final List<Recipe> recipes =
        List<Recipe>.generate(1500, _recipe);

    await service.initialize(
      recipes: recipes,
      catalogVersion: 13,
    );

    final List<RecipeRetrievalHit> hits = service.searchSmart(
      text: 'ingredient1499',
      languageCode: 'en',
      limit: 5,
    );

    expect(hits, isNotEmpty);
    expect(hits.first.recipe.id, 'R_1499');
    expect(service.indexedTermCount, greaterThan(1500));
  });
}
