import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

final _trailingSlashPattern = RegExp(r'/+$');

class LocalLibrary extends ChangeNotifier {
  LocalLibrary._(
    this._preferences,
    this._favorites,
    this._history,
    this._followedCreators,
    this._searchHistory,
  );

  static const _favoritesKey = 'favorites_v1';
  static const _historyKey = 'history_v1';
  static const _followedCreatorsKey = 'followed_creators_v1';
  static const _searchHistoryKey = 'search_history_v1';
  static const _maxHistoryItems = 250;
  static const _maxFollowedCreators = 200;
  static const _maxSearchHistory = 20;

  final SharedPreferences _preferences;
  final Map<String, VideoSummary> _favorites;
  final Map<String, HistoryEntry> _history;
  final Map<String, CreatorSummary> _followedCreators;
  final List<String> _searchHistory;
  final _favoritesNotifier = ChangeNotifier();
  final _followedCreatorsNotifier = ChangeNotifier();
  final _searchHistoryNotifier = ChangeNotifier();
  List<HistoryEntry>? _sortedHistoryCache;
  List<VideoSummary>? _favoritesCache;
  List<CreatorSummary>? _followedCreatorsCache;
  List<String>? _searchHistoryCache;
  Future<void>? _pendingWrite;
  var _disposed = false;

  /// Notifies ONLY when favorites change (never on periodic watch-position saves).
  Listenable get favoritesListenable => _favoritesNotifier;

  /// Notifies ONLY when followed creators change.
  Listenable get followedCreatorsListenable => _followedCreatorsNotifier;

  /// Notifies ONLY when recent search history changes.
  Listenable get searchHistoryListenable => _searchHistoryNotifier;

  static String _creatorKey(String pageUrl) =>
      pageUrl.trim().replaceFirst(_trailingSlashPattern, '').toLowerCase();

  static Future<LocalLibrary> load() async {
    final preferences = await SharedPreferences.getInstance();
    final favorites = <String, VideoSummary>{};
    final history = <String, HistoryEntry>{};
    final followedCreators = <String, CreatorSummary>{};
    final searchHistory = <String>[];

    for (final item in await _storedItems(preferences, _favoritesKey)) {
      try {
        final video = VideoSummary.fromStoredJson(
          Map<String, dynamic>.from(item),
        );
        if (video.id.isNotEmpty) favorites[video.id] = video;
      } on Object {
        // A damaged record must not discard the other saved videos.
      }
    }

    for (final item in await _storedItems(preferences, _historyKey)) {
      try {
        final entry = HistoryEntry.fromJson(Map<String, dynamic>.from(item));
        if (entry.video.id.isNotEmpty) {
          history[entry.video.id] = entry.copyWith(
            positionSeconds: entry.positionSeconds < 0
                ? 0
                : entry.positionSeconds,
          );
        }
      } on Object {
        // Skip invalid entries individually, including incompatible field types.
      }
    }

    for (final item in await _storedItems(preferences, _followedCreatorsKey)) {
      try {
        final creator = CreatorSummary.fromStoredJson(
          Map<String, dynamic>.from(item),
        );
        final key = _creatorKey(creator.pageUrl);
        if (creator.canOpen && key.isNotEmpty) {
          followedCreators[key] = creator;
        }
      } on Object {
        // Skip malformed creator entries individually.
      }
    }
    while (followedCreators.length > _maxFollowedCreators) {
      followedCreators.remove(followedCreators.keys.first);
    }

    final seenQueries = <String>{};
    for (final raw in await _storedStrings(preferences, _searchHistoryKey)) {
      final query = raw.trim();
      if (query.isEmpty) continue;
      if (seenQueries.add(query.toLowerCase())) {
        searchHistory.add(query);
        if (searchHistory.length >= _maxSearchHistory) break;
      }
    }

    return LocalLibrary._(
      preferences,
      favorites,
      history,
      followedCreators,
      searchHistory,
    ).._trimHistory();
  }

  static Future<List<Map>> _storedItems(
    SharedPreferences preferences,
    String key,
  ) async {
    try {
      final raw = preferences.getString(key);
      if (raw == null) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.whereType<Map>().toList();
    } on Object {
      // Malformed JSON and non-string preference values are both recoverable.
    }
    await preferences.remove(key);
    return const [];
  }

  static Future<List<String>> _storedStrings(
    SharedPreferences preferences,
    String key,
  ) async {
    try {
      final raw = preferences.getString(key);
      if (raw == null) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.whereType<String>().toList();
    } on Object {
      // Malformed JSON and non-string preference values are both recoverable.
    }
    await preferences.remove(key);
    return const [];
  }

  bool get _inPersistentCallbacks {
    try {
      return SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks;
    } catch (_) {
      return false;
    }
  }

  void _notifyChanged({
    bool favoritesChanged = false,
    bool followedChanged = false,
    bool searchHistoryChanged = false,
  }) {
    if (_disposed) return;
    void fire() {
      if (_disposed) return;
      if (favoritesChanged) {
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        _favoritesNotifier.notifyListeners();
      }
      if (followedChanged) {
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        _followedCreatorsNotifier.notifyListeners();
      }
      if (searchHistoryChanged) {
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        _searchHistoryNotifier.notifyListeners();
      }
      notifyListeners();
    }

    if (_inPersistentCallbacks) {
      scheduleMicrotask(fire);
    } else {
      fire();
    }
  }

  Future<void> _persist(Future<void> Function() write) {
    final previous = _pendingWrite;
    final operation = previous == null
        ? write()
        : previous.then((_) => write());
    final tracked = operation.catchError((Object _) {});
    _pendingWrite = tracked;
    unawaited(
      tracked.whenComplete(() {
        if (identical(_pendingWrite, tracked)) _pendingWrite = null;
      }),
    );
    return operation;
  }

  @override
  void dispose() {
    _disposed = true;
    _favoritesNotifier.dispose();
    _followedCreatorsNotifier.dispose();
    _searchHistoryNotifier.dispose();
    super.dispose();
  }

  List<VideoSummary> get favorites => _favoritesCache ??= List.unmodifiable(
    _favorites.values.toList().reversed,
  );

  List<HistoryEntry> get history {
    final cached = _sortedHistoryCache;
    if (cached != null) return cached;
    final entries = _history.values.toList()
      ..sort((a, b) => b.openedAt.compareTo(a.openedAt));
    return _sortedHistoryCache = List.unmodifiable(entries);
  }

  List<CreatorSummary> get followedCreators => _followedCreatorsCache ??=
      List.unmodifiable(_followedCreators.values.toList().reversed);

  List<String> get searchHistory =>
      _searchHistoryCache ??= List.unmodifiable(_searchHistory);

  bool isFavorite(String videoId) => _favorites.containsKey(videoId);

  bool isFollowingCreator(String pageUrl) {
    final key = _creatorKey(pageUrl);
    return key.isNotEmpty && _followedCreators.containsKey(key);
  }

  int positionFor(String videoId) => _history[videoId]?.positionSeconds ?? 0;

  Future<void> toggleFavorite(VideoSummary video) async {
    if (_favorites.containsKey(video.id)) {
      _favorites.remove(video.id);
    } else {
      _favorites[video.id] = video;
    }
    _favoritesCache = null;
    _notifyChanged(favoritesChanged: true);
    await _saveFavorites();
  }

  Future<void> toggleFollowCreator(CreatorSummary creator) async {
    final key = _creatorKey(creator.pageUrl);
    if (!creator.canOpen || key.isEmpty) return;
    if (_followedCreators.containsKey(key)) {
      _followedCreators.remove(key);
    } else {
      _followedCreators[key] = creator;
      while (_followedCreators.length > _maxFollowedCreators) {
        _followedCreators.remove(_followedCreators.keys.first);
      }
    }
    _followedCreatorsCache = null;
    _notifyChanged(followedChanged: true);
    await _saveFollowedCreators();
  }

  Future<void> clearFollowedCreators() async {
    _followedCreators.clear();
    _followedCreatorsCache = null;
    _notifyChanged(followedChanged: true);
    await _persist(() async {
      await _preferences.remove(_followedCreatorsKey);
    });
  }

  Future<void> recordSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final lower = trimmed.toLowerCase();
    _searchHistory.removeWhere((item) => item.toLowerCase() == lower);
    _searchHistory.insert(0, trimmed);
    if (_searchHistory.length > _maxSearchHistory) {
      _searchHistory.removeRange(_maxSearchHistory, _searchHistory.length);
    }
    _searchHistoryCache = null;
    _notifyChanged(searchHistoryChanged: true);
    await _saveSearchHistory();
  }

  Future<void> removeSearch(String query) async {
    final lower = query.trim().toLowerCase();
    final before = _searchHistory.length;
    _searchHistory.removeWhere((item) => item.toLowerCase() == lower);
    if (_searchHistory.length == before) return;
    _searchHistoryCache = null;
    _notifyChanged(searchHistoryChanged: true);
    await _saveSearchHistory();
  }

  Future<void> clearSearchHistory() async {
    if (_searchHistory.isEmpty) return;
    _searchHistory.clear();
    _searchHistoryCache = null;
    _notifyChanged(searchHistoryChanged: true);
    await _persist(() async {
      await _preferences.remove(_searchHistoryKey);
    });
  }

  Future<void> recordOpened(VideoSummary video) async {
    final previous = _history[video.id];
    _history[video.id] = HistoryEntry(
      video: video,
      openedAt: DateTime.now(),
      positionSeconds: previous?.positionSeconds ?? 0,
    );
    _sortedHistoryCache = null;
    _trimHistory();
    _notifyChanged();
    await _saveHistory();
  }

  Future<void> savePosition(String videoId, int seconds) async {
    final previous = _history[videoId];
    if (previous == null ||
        seconds < 0 ||
        previous.positionSeconds == seconds) {
      return;
    }
    final updated = previous.copyWith(positionSeconds: seconds);
    _history[videoId] = updated;
    // Update the cached sorted list in place (recency order did not change).
    final cached = _sortedHistoryCache;
    if (cached != null) {
      final index = cached.indexWhere((entry) => entry.video.id == videoId);
      if (index >= 0) {
        final next = List<HistoryEntry>.of(cached);
        next[index] = updated;
        _sortedHistoryCache = List.unmodifiable(next);
      } else {
        _sortedHistoryCache = null;
      }
    }
    _notifyChanged();
    await _saveHistory();
  }

  Future<void> removeHistory(String videoId) async {
    _history.remove(videoId);
    _sortedHistoryCache = null;
    _notifyChanged();
    await _saveHistory();
  }

  Future<void> clearHistory() async {
    _history.clear();
    _sortedHistoryCache = null;
    _notifyChanged();
    await _persist(() async {
      await _preferences.remove(_historyKey);
    });
  }

  Future<void> clearFavorites() async {
    _favorites.clear();
    _favoritesCache = null;
    _notifyChanged(favoritesChanged: true);
    await _persist(() async {
      await _preferences.remove(_favoritesKey);
    });
  }

  void _trimHistory() {
    if (_history.length <= _maxHistoryItems) return;
    final oldest = history
        .skip(_maxHistoryItems)
        .map((entry) => entry.video.id)
        .toList();
    for (final id in oldest) {
      _history.remove(id);
    }
    _sortedHistoryCache = null;
  }

  Future<void> _saveFavorites() {
    final data = jsonEncode(
      _favorites.values.map((item) => item.toStoredJson()).toList(),
    );
    return _persist(() async {
      await _preferences.setString(_favoritesKey, data);
    });
  }

  Future<void> _saveHistory() {
    final data = jsonEncode(history.map((item) => item.toJson()).toList());
    return _persist(() async {
      await _preferences.setString(_historyKey, data);
    });
  }

  Future<void> _saveFollowedCreators() {
    final data = jsonEncode(
      _followedCreators.values.map((item) => item.toStoredJson()).toList(),
    );
    return _persist(() async {
      await _preferences.setString(_followedCreatorsKey, data);
    });
  }

  Future<void> _saveSearchHistory() {
    final data = jsonEncode(_searchHistory);
    return _persist(() async {
      await _preferences.setString(_searchHistoryKey, data);
    });
  }
}
