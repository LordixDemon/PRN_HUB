import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

typedef PageLoader<T> = Future<List<T>> Function(int page);

class PagedItemsController<T> extends ChangeNotifier {
  PagedItemsController(
    this._loadPage, {
    required this.idOf,
    this.maxConsecutiveDuplicatePages = 1,
  });

  final PageLoader<T> _loadPage;
  final String Function(T item) idOf;

  /// Number of consecutive non-empty all-duplicate pages tolerated before
  /// declaring the feed exhausted. Dynamic feeds (e.g. Shorts, Recommendations)
  /// can set this to `2` to avoid stopping on a single overlapping page.
  final int maxConsecutiveDuplicatePages;

  final _items = <T>[];
  final _knownIds = <String>{};

  late final UnmodifiableListView<T> items = UnmodifiableListView(_items);
  var _page = 1;
  var _loading = false;
  var _hasMore = true;
  var _consecutiveDuplicatePages = 0;
  Object? _error;
  var _request = 0;
  var _disposed = false;
  Future<void>? _inFlight;

  bool get loading => _loading;
  bool get hasMore => _hasMore;
  Object? get error => _error;

  Future<void> load({bool reset = false, bool automatic = false}) async {
    if (_disposed) return;
    if (_loading && !reset) {
      // Let explicit callers (e.g. Shorts remote Down) await the active page.
      if (!automatic && _inFlight != null) await _inFlight;
      return;
    }
    if ((!_hasMore && !reset) || (automatic && _error != null && !reset)) {
      return;
    }

    final future = _runLoad(reset: reset);
    _inFlight = future;
    try {
      await future;
    } finally {
      if (identical(_inFlight, future)) _inFlight = null;
    }
  }

  Future<void> _runLoad({required bool reset}) async {
    final request = reset ? ++_request : _request;
    if (reset) {
      _page = 1;
      _hasMore = true;
      _consecutiveDuplicatePages = 0;
      _error = null;
      _items.clear();
      _knownIds.clear();
    }
    _loading = true;
    notifyListeners();

    final page = _page;
    try {
      final result = await _loadPage(page);
      if (!_accepts(request)) return;

      final previousCount = _items.length;
      for (final item in result) {
        if (_knownIds.add(idOf(item))) _items.add(item);
      }
      _page = page + 1;
      final added = _items.length > previousCount;
      if (result.isEmpty) {
        _hasMore = false;
      } else if (added) {
        _consecutiveDuplicatePages = 0;
        _hasMore = true;
      } else {
        _consecutiveDuplicatePages++;
        _hasMore = _consecutiveDuplicatePages < maxConsecutiveDuplicatePages;
      }
      _loading = false;
      _error = null;
      notifyListeners();
    } catch (error) {
      if (!_accepts(request)) return;
      _loading = false;
      _error = error;
      notifyListeners();
    }
  }

  bool _accepts(int request) => !_disposed && request == _request;

  void clear() {
    if (_disposed) return;
    _request++;
    _items.clear();
    _knownIds.clear();
    _page = 1;
    _loading = false;
    _hasMore = true;
    _consecutiveDuplicatePages = 0;
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _request++;
    super.dispose();
  }
}
