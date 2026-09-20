import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class LocalLibrary extends ChangeNotifier {
  LocalLibrary._(this._preferences, this._favorites, this._history);

  static const _favoritesKey = 'favorites_v1';
  static const _historyKey = 'history_v1';
  static const _maxHistoryItems = 250;

  final SharedPreferences _preferences;
  final Map<String, VideoSummary> _favorites;
  final Map<String, HistoryEntry> _history;

  static Future<LocalLibrary> load() async {
    final preferences = await SharedPreferences.getInstance();
    final favorites = <String, VideoSummary>{};
    final history = <String, HistoryEntry>{};

    try {
      final raw = preferences.getString(_favoritesKey);
      final decoded = raw == null ? null : jsonDecode(raw);
      if (decoded is List) {
        for (final item in decoded.whereType<Map>()) {
          final video = VideoSummary.fromStoredJson(
            Map<String, dynamic>.from(item),
          );
          if (video.id.isNotEmpty) favorites[video.id] = video;
        }
      }
    } on FormatException {
      await preferences.remove(_favoritesKey);
    }

    try {
      final raw = preferences.getString(_historyKey);
      final decoded = raw == null ? null : jsonDecode(raw);
      if (decoded is List) {
        for (final item in decoded.whereType<Map>()) {
          final entry = HistoryEntry.fromJson(Map<String, dynamic>.from(item));
          if (entry.video.id.isNotEmpty) history[entry.video.id] = entry;
        }
      }
    } on FormatException {
      await preferences.remove(_historyKey);
    }

    return LocalLibrary._(preferences, favorites, history);
  }

  List<VideoSummary> get favorites =>
      _favorites.values.toList().reversed.toList();

  List<HistoryEntry> get history {
    final entries = _history.values.toList()
      ..sort((a, b) => b.openedAt.compareTo(a.openedAt));
    return entries;
  }

  bool isFavorite(String videoId) => _favorites.containsKey(videoId);

  int positionFor(String videoId) => _history[videoId]?.positionSeconds ?? 0;

  Future<void> toggleFavorite(VideoSummary video) async {
    if (_favorites.containsKey(video.id)) {
      _favorites.remove(video.id);
    } else {
      _favorites[video.id] = video;
    }
    notifyListeners();
    await _saveFavorites();
  }

  Future<void> recordOpened(VideoSummary video) async {
    final previous = _history[video.id];
    _history[video.id] = HistoryEntry(
      video: video,
      openedAt: DateTime.now(),
      positionSeconds: previous?.positionSeconds ?? 0,
    );
    _trimHistory();
    notifyListeners();
    await _saveHistory();
  }

  Future<void> savePosition(String videoId, int seconds) async {
    final previous = _history[videoId];
    if (previous == null || seconds < 0) return;
    _history[videoId] = previous.copyWith(positionSeconds: seconds);
    await _saveHistory();
  }

  Future<void> removeHistory(String videoId) async {
    _history.remove(videoId);
    notifyListeners();
    await _saveHistory();
  }

  Future<void> clearHistory() async {
    _history.clear();
    notifyListeners();
    await _preferences.remove(_historyKey);
  }

  Future<void> clearFavorites() async {
    _favorites.clear();
    notifyListeners();
    await _preferences.remove(_favoritesKey);
  }

  void _trimHistory() {
    if (_history.length <= _maxHistoryItems) return;
    final oldest = history
        .skip(_maxHistoryItems)
        .map((entry) => entry.video.id);
    for (final id in oldest.toList()) {
      _history.remove(id);
    }
  }

  Future<void> _saveFavorites() {
    return _preferences.setString(
      _favoritesKey,
      jsonEncode(_favorites.values.map((item) => item.toStoredJson()).toList()),
    );
  }

  Future<void> _saveHistory() {
    return _preferences.setString(
      _historyKey,
      jsonEncode(history.map((item) => item.toJson()).toList()),
    );
  }
}
