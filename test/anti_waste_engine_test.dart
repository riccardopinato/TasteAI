import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taste_ai/app/app_settings_controller.dart';
import 'package:taste_ai/core/l10n/app_strings.dart';
import 'package:taste_ai/data/preferences/app_preferences_store.dart';
import 'package:taste_ai/domain/anti_waste/anti_waste_engine.dart';
import 'package:taste_ai/domain/recipe/recipe.dart';
import 'package:taste_ai/domain/search/unified_recipe_retrieval_service.dart';
import 'package:taste_ai/features/recipes/anti_waste_screen.dart';
import 'package:taste_ai/features/recipes/recipe_controller.dart';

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
  Future<void> saveRecipeSearchIndex(String encodedIndex) async => index = encodedIndex;
}

Recipe _recipe({
  required String id,
  required String title,
  required List<String> ingredients,
  required bool antiWaste,
  List<String> scraps = const <String>[],
}) {
  return Recipe(
    id: id,
    slug: id,
    localized: <String, LocalizedRecipeText>{
      'it': LocalizedRecipeText(title: title, instructions: const <String>['Test']),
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
    category: 'first_course',
    times: const RecipeTimes(prepMinutes: 10, cookMinutes: 10, restMinutes: 0),
    difficulty: 'easy',
    servings: 2,
    antiWaste: AntiWasteInfo(enabled: antiWaste, usesScraps: scraps),
    premiumTier: 'free',
  );
}

class _ScreenController extends RecipeController {
  _ScreenController(MemoryStore store) : super(preferencesStore: store);

  @override
  List<AntiWasteSuggestion> antiWasteSuggestions({
    required String input,
    String languageCode = 'it',
    int limit = 8,
  }) {
    if (input != 'pane') return const <AntiWasteSuggestion>[];
    return <AntiWasteSuggestion>[
      AntiWasteSuggestion(
        recipe: _recipe(
          id: 'bread',
          title: 'Pane di recupero',
          ingredients: <String>['Pane'],
          antiWaste: true,
        ),
        score: 1000,
        coverage: 1,
        matchedTerms: <String>[languageCode == 'it' ? 'pane' : 'bread'],
        additionalIngredients: const <String>[],
        scrapMatches: 0,
      ),
    ];
  }
}

Widget _screenApp(
  _ScreenController controller,
  AppSettingsController settings,
  Locale locale,
) {
  return MaterialApp(
    locale: locale,
    supportedLocales: AppStrings.supportedLocales,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppStrings.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(
      body: AntiWasteScreen(
        controller: controller,
        settings: settings,
        onOpenRecipe: (_) {},
      ),
    ),
  );
}

void main() {
  testWidgets('pantry edits invalidate all previous analysis evidence', (
    WidgetTester tester,
  ) async {
    final MemoryStore store = MemoryStore();
    final _ScreenController controller = _ScreenController(store);
    final AppSettingsController settings = AppSettingsController(store);
    addTearDown(controller.dispose);
    addTearDown(settings.dispose);

    await tester.pumpWidget(_screenApp(controller, settings, const Locale('en')));
    await tester.pumpAndSettle();
    final Finder input = find.byType(TextField);
    final Finder analyze = find.text('Find zero-waste recipes');

    await tester.enterText(input, 'pane');
    await tester.ensureVisible(analyze);
    await tester.pumpAndSettle();
    expect(analyze.hitTestable(), findsOneWidget);
    await tester.tap(analyze);
    await tester.pumpAndSettle();
    expect(find.text('1 grounded suggestions'), findsOneWidget);
    expect(find.text('Matched: bread'), findsOneWidget);

    await tester.enterText(input, 'ananas');
    await tester.pumpAndSettle();
    expect(find.text('1 grounded suggestions'), findsNothing);
    expect(find.text('Matched: bread'), findsNothing);
    expect(find.text('Pane di recupero'), findsNothing);

    await tester.ensureVisible(analyze);
    await tester.pumpAndSettle();
    expect(analyze.hitTestable(), findsOneWidget);
    await tester.tap(analyze);
    await tester.pumpAndSettle();
    final String noMatch = const AppStrings(Locale('en')).antiWasteNoMatch;
    expect(find.text(noMatch), findsOneWidget);

    await tester.enterText(input, 'pane');
    await tester.pumpAndSettle();
    expect(find.text(noMatch), findsNothing);
    await tester.ensureVisible(analyze);
    await tester.pumpAndSettle();
    expect(analyze.hitTestable(), findsOneWidget);
    await tester.tap(analyze);
    await tester.pumpAndSettle();
    expect(find.text('Matched: bread'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('changing locale retains pantry input but clears old evidence', (
    WidgetTester tester,
  ) async {
    final MemoryStore store = MemoryStore();
    final _ScreenController controller = _ScreenController(store);
    final AppSettingsController settings = AppSettingsController(store);
    addTearDown(controller.dispose);
    addTearDown(settings.dispose);

    await tester.pumpWidget(_screenApp(controller, settings, const Locale('en')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'pane');
    final Finder analyzeEn = find.text('Find zero-waste recipes');
    await tester.ensureVisible(analyzeEn);
    await tester.pumpAndSettle();
    expect(analyzeEn.hitTestable(), findsOneWidget);
    await tester.tap(analyzeEn);
    await tester.pumpAndSettle();
    expect(find.text('Matched: bread'), findsOneWidget);

    await tester.pumpWidget(_screenApp(controller, settings, const Locale('it')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'pane',
    );
    expect(find.text('Corrispondenze: bread'), findsNothing);

    final Finder analyzeIt = find.text('Trova ricette anti-spreco');
    await tester.ensureVisible(analyzeIt);
    await tester.pumpAndSettle();
    expect(analyzeIt.hitTestable(), findsOneWidget);
    await tester.tap(analyzeIt);
    await tester.pumpAndSettle();
    expect(find.text('Corrispondenze: pane'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('ranks grounded anti-waste recipes by ingredient coverage', () async {
    final MemoryStore store = MemoryStore();
    final UnifiedRecipeRetrievalService retrieval =
        UnifiedRecipeRetrievalService(preferencesStore: store);
    await retrieval.initialize(
      catalogVersion: 2,
      recipes: <Recipe>[
        _recipe(
          id: 'both',
          title: 'Pappa di recupero',
          ingredients: <String>['Pane', 'Pomodoro', 'Olio'],
          antiWaste: true,
          scraps: <String>['Pane raffermo'],
        ),
        _recipe(
          id: 'bread',
          title: 'Crostini di recupero',
          ingredients: <String>['Pane', 'Olio'],
          antiWaste: true,
          scraps: <String>['Pane raffermo'],
        ),
        _recipe(
          id: 'not-eco',
          title: 'Pane e pomodoro',
          ingredients: <String>['Pane', 'Pomodoro'],
          antiWaste: false,
        ),
      ],
    );

    final AntiWasteEngine engine = AntiWasteEngine(retrievalService: retrieval);
    final List<AntiWasteSuggestion> results = engine.suggest(
      input: 'pane raffermo, pomodoro',
      languageCode: 'it',
    );

    expect(results, isNotEmpty);
    expect(results.first.recipe.id, 'both');
    expect(results.first.coverage, greaterThan(results[1].coverage));
    expect(results.every((AntiWasteSuggestion item) => item.recipe.antiWaste.enabled), isTrue);
  });

  test('returns no invented fallback when catalog has no grounded match', () async {
    final MemoryStore store = MemoryStore();
    final UnifiedRecipeRetrievalService retrieval =
        UnifiedRecipeRetrievalService(preferencesStore: store);
    await retrieval.initialize(
      catalogVersion: 2,
      recipes: <Recipe>[
        _recipe(
          id: 'bread',
          title: 'Pane di recupero',
          ingredients: <String>['Pane'],
          antiWaste: true,
        ),
      ],
    );

    final AntiWasteEngine engine = AntiWasteEngine(retrievalService: retrieval);
    final List<AntiWasteSuggestion> results = engine.suggest(
      input: 'ananas',
      languageCode: 'it',
    );

    expect(results, isEmpty);
  });
}
