import 'dart:collection';

import 'package:flutter/foundation.dart';

typedef PageLoader<T> = Future<List<T>> Function(int page);

class PagedItemsController<T> extends ChangeNotifier {
  PagedItemsController(this._loadPage, {required this.idOf});

  final PageLoader<T> _loadPage;
  final String Function(T item) idOf;
  final _items = <T>[];

  late final UnmodifiableListView<T> items = UnmodifiableListView(_items);
  var _page = 1;
  var _loading = false;
  var _hasMore = true;
  Object? _error;
  var _request = 0;
  var _disposed = false;

  bool get loading => _loading;
  bool get hasMore => _hasMore;
  Object? get error => _error;

  Future<void> load({bool reset = false}) async {
    if (_disposed || (_loading && !reset) || (!_hasMore && !reset)) return;

    final request = reset ? ++_request : _request;
    if (reset) {
      _page = 1;
      _hasMore = true;
      _error = null;
    }
    _loading = true;
    notifyListeners();

    final page = _page;
    try {
      final result = await _loadPage(page);
      if (!_accepts(request)) return;

      if (reset) _items.clear();
      final knownIds = _items.map(idOf).toSet();
      _items.addAll(result.where((item) => knownIds.add(idOf(item))));
      _page = page + 1;
      _hasMore = result.isNotEmpty;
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

  @override
  void dispose() {
    _disposed = true;
    _request++;
    super.dispose();
  }
}
