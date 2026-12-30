import 'package:shared_preferences/shared_preferences.dart';

abstract interface class AppPreferencesStore {
  Future<Set<String>> loadFavoriteIds();
  Future<void> saveFavoriteIds(Set<String> ids);
  Future<bool> loadMetricUnits();
  Future<void> saveMetricUnits(bool metricUnits);
  Future<String?> loadLanguageCode();
  Future<void> saveLanguageCode(String? languageCode);
  Future<String?> loadRecipeSearchIndex();
  Future<void> saveRecipeSearchIndex(String encodedIndex);
}

class SharedPreferencesAppPreferencesStore implements AppPreferencesStore {
  static const String _favoritesKey = 'tasteai.favorite_ids.v1';
  static const String _metricKey = 'tasteai.metric_units.v1';
  static const String _languageKey = 'tasteai.language_code.v1';
  static const String _searchIndexKey = 'tasteai.recipe_search_index.v1';

  // Legacy SharedPreferences uses one shared cache; serialize store access
  // across instances so a recovery reload cannot replace pending settings or
  // search-index cache updates from this store.
  static Future<void> _operationTail = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() operation) {
    final Future<T> result = _operationTail.then((_) => operation());
    _operationTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  @override
  Future<Set<String>> loadFavoriteIds() => _serialized(() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    // Refresh from authoritative storage; never use a cache left optimistic
    // by a previous rejected write.
    await prefs.reload();
    return (prefs.getStringList(_favoritesKey) ?? const <String>[]).toSet();
  });

  @override
  Future<bool> loadMetricUnits() => _serialized(() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_metricKey) ?? true;
  });

  @override
  Future<String?> loadLanguageCode() => _serialized(() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getString(_languageKey);
  });

  @override
  Future<String?> loadRecipeSearchIndex() => _serialized(() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return prefs.getString(_searchIndexKey);
  });

  @override
  Future<void> saveFavoriteIds(Set<String> ids) {
    final List<String> sorted = ids.toList()..sort();
    return _serialized(() async {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (!await prefs.setStringList(_favoritesKey, sorted)) {
        throw StateError('Unable to persist favorite IDs');
      }
    });
  }

  @override
  Future<void> saveMetricUnits(bool metricUnits) => _serialized(() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_metricKey, metricUnits);
  });

  @override
  Future<void> saveLanguageCode(String? languageCode) => _serialized(() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (languageCode == null || languageCode.isEmpty) {
      await prefs.remove(_languageKey);
      return;
    }
    await prefs.setString(_languageKey, languageCode);
  });

  @override
  Future<void> saveRecipeSearchIndex(String encodedIndex) =>
      _serialized(() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_searchIndexKey, encodedIndex);
  });
}
