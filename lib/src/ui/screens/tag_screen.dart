import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/tv_mode.dart';
import '../../data/catalog_filters.dart';
import '../../data/local_library.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import '../controllers/paginated_video_controller.dart';
import '../widgets/catalog_filter_bar.dart';
import '../widgets/catalog_slivers.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import '../widgets/tv_focus.dart';

typedef TagVideoOpener =
    void Function(BuildContext context, VideoSummary video);

final _asciiLetterOrDigit = RegExp(r'^[a-z0-9]$');

class TagScreen extends StatefulWidget {
  const TagScreen({
    required this.initialTags,
    required this.client,
    required this.library,
    required this.onOpenVideo,
    this.initialCategory,
    super.key,
  });

  final List<String> initialTags;
  final String? initialCategory;
  final PornhubClient client;
  final LocalLibrary library;
  final TagVideoOpener onOpenVideo;

  @override
  State<TagScreen> createState() => _TagScreenState();
}

class _TagScreenState extends State<TagScreen> {
  static const _maxSubstringScan = 8000;

  final _tagController = TextEditingController();
  final _tagFocus = FocusNode();
  final _scrollController = ScrollController();
  late final PaginatedVideoController _pagination;
  final _selectedTags = <String>[];
  List<String> _allTags = const [];
  CatalogOrder _order = CatalogOrder.featured;
  CatalogPeriod? _period;
  CatalogProduction _production = CatalogProduction.all;
  CatalogDuration _duration = CatalogDuration.any;
  var _hdOnly = false;
  String? _excludedCategory;
  var _filter = '';
  var _loadedTagPrefix = '';
  var _tagRequest = 0;
  Timer? _tagDebounce;
  String? _category;

  CatalogFilters get _currentFilters => CatalogFilters(
    tags: _selectedTags,
    category: _category,
    order: _order,
    period: _period,
    production: _production,
    duration: _duration,
    hdOnly: _hdOnly,
    excludedCategory: _excludedCategory,
  );

  bool get _hasFilters => !_currentFilters.isEmpty;

  @override
  void initState() {
    super.initState();
    final initial = CatalogFilters(
      tags: widget.initialTags,
      category: widget.initialCategory,
    );
    _selectedTags.addAll(initial.tags);
    _category = initial.category;
    _pagination = PaginatedVideoController(
      (page) => widget.client.fetchFilteredVideos(
        filters: _currentFilters,
        page: page,
      ),
    );
    _scrollController.addListener(_onScroll);
    if (_hasFilters) {
      unawaited(_pagination.load(reset: true));
    }
  }

  @override
  void dispose() {
    _tagDebounce?.cancel();
    _pagination.dispose();
    _tagController.dispose();
    _dialogSuggestions.dispose();
    _tagFocus.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 700 && _hasFilters) {
      unawaited(_pagination.load(automatic: true));
    }
  }

  void _changeFilter(String value) {
    final filter = value.trim();
    setState(() {
      _filter = filter;
      _refreshSuggestions();
    });
    final query = CatalogFilters.normalizeTag(
      filter.split(CatalogFilters.tagDelimiterPattern).last,
    );
    if (query.isEmpty) {
      _tagDebounce?.cancel();
      return;
    }
    final firstChar = String.fromCharCode(query.toLowerCase().runes.first);
    if (!_asciiLetterOrDigit.hasMatch(firstChar)) {
      _tagDebounce?.cancel();
      return;
    }
    if (_loadedTagPrefix == firstChar) return;
    if (_tagDebounce == null) {
      unawaited(_loadTags(firstChar));
      _tagDebounce = Timer(const Duration(milliseconds: 130), () {
        _tagDebounce = null;
      });
    } else {
      _tagDebounce?.cancel();
      _tagDebounce = Timer(const Duration(milliseconds: 130), () {
        _tagDebounce = null;
        if (mounted) unawaited(_loadTags(firstChar));
      });
    }
  }

  Future<void> _loadTags(String key) async {
    if (!_asciiLetterOrDigit.hasMatch(key) || _loadedTagPrefix == key) return;
    _loadedTagPrefix = key;
    setState(() => _allTags = const []);
    final request = ++_tagRequest;
    try {
      final tags = await widget.client.fetchTags(prefix: key);
      if (mounted && request == _tagRequest) {
        setState(() {
          // The client returns a sorted lowercase directory; small lists from
          // elsewhere are normalised here so the binary search holds.
          _allTags = tags.length > 20000
              ? tags
              : List.unmodifiable(
                  {for (final tag in tags) tag.toLowerCase()}.toList()..sort(),
                );
          _refreshSuggestions();
        });
      }
    } catch (_) {
      if (request == _tagRequest) _loadedTagPrefix = '';
      // Suggestions are optional; exact tags can still be entered manually.
    }
  }

  void _addTag(String raw) {
    final known = _selectedTags.map((tag) => tag.toLowerCase()).toSet();
    final additions = CatalogFilters.parseInput(
      raw,
    ).where((tag) => known.add(tag.toLowerCase())).toList();
    setState(() {
      _selectedTags.addAll(additions);
      _tagController.clear();
      _filter = '';
      _refreshSuggestions();
    });
    if (TvMode.of(context)) {
      _tagFocus.requestFocus();
    } else {
      _tagFocus.unfocus();
    }
    if (additions.isNotEmpty) _reload();
  }

  void _removeTag(String tag) {
    setState(() {
      _selectedTags.remove(tag);
      _refreshSuggestions();
    });
    _reload();
    if (TvMode.of(context)) _tagFocus.requestFocus();
  }

  void _selectOrder(CatalogOrder order) {
    if (_order == order) return;
    setState(() => _order = order);
    _reload();
  }

  void _applyExtraFilters(CatalogFilters next) {
    if (next == _currentFilters) return;
    setState(() {
      _period = next.period;
      _production = next.production;
      _duration = next.duration;
      _hdOnly = next.hdOnly;
      _excludedCategory = next.excludedCategory;
    });
    _reload();
  }

  Future<void> _openFiltersDialog() async {
    final updated = await showCatalogFiltersDialog(
      context,
      current: _currentFilters,
      client: widget.client,
    );
    if (!mounted || updated == null) return;
    _applyExtraFilters(updated);
  }

  void _reload() {
    if (!_hasFilters) {
      _pagination.clear();
    } else {
      unawaited(_pagination.load(reset: true));
    }
    // Mark the reset as loading before scrolling: jumpTo can notify pagination.
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  Future<void> _chooseCategory() async {
    final category = await showCategoryPicker(
      context,
      client: widget.client,
      selected: _category,
    );
    if (!mounted || category == null) return;
    final next = category.isEmpty ? null : category;
    if (_category == next) return;
    setState(() => _category = next);
    _reload();
  }

  void _clearCategory() {
    setState(() => _category = null);
    _reload();
    if (TvMode.of(context)) _tagFocus.requestFocus();
  }

  void _clearFilters() {
    setState(() {
      _selectedTags.clear();
      _suggestions = const [];
      _dialogSuggestions.value = const [];
      _category = null;
      _period = null;
      _production = CatalogProduction.all;
      _duration = CatalogDuration.any;
      _hdOnly = false;
      _excludedCategory = null;
      _tagController.clear();
      _filter = '';
    });
    _reload();
    if (TvMode.of(context)) _tagFocus.requestFocus();
  }

  /// Computed when the input, the tag directory or the selection changes,
  /// not on every build: a letter's directory holds ~460k tags.
  List<String> _suggestions = const [];

  /// The same suggestions for the TV keyboard dialog, which outlives builds.
  final _dialogSuggestions = ValueNotifier<List<String>>(const []);

  /// Replaces the last, unfinished tag of [draft] with [tag].
  static String _completeDraft(String draft, String tag) {
    final terms = draft.split(CatalogFilters.tagDelimiterPattern);
    return [
      ...terms.take(terms.isEmpty ? 0 : terms.length - 1),
      tag,
    ].join(', ');
  }

  void _refreshSuggestions() {
    final query = CatalogFilters.normalizeTag(
      _filter.split(CatalogFilters.tagDelimiterPattern).last,
    ).toLowerCase();
    if (query.isEmpty || _allTags.isEmpty) {
      _suggestions = const [];
      _dialogSuggestions.value = const [];
      return;
    }
    final selected = {for (final tag in _selectedTags) tag.toLowerCase()};
    final found = <String>[];
    // Sorted lowercase list: prefix matches first, found by binary search.
    var low = 0;
    var high = _allTags.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (_allTags[mid].compareTo(query) < 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    for (
      var i = low;
      i < _allTags.length && found.length < 8 && _allTags[i].startsWith(query);
      i++
    ) {
      if (!selected.contains(_allTags[i])) found.add(_allTags[i]);
    }
    // Then words inside longer tags, bounded so a 474k-tag directory never
    // blocks the UI isolate on a keystroke.
    if (found.length < 8) {
      final scanLimit = _allTags.length <= _maxSubstringScan
          ? _allTags.length
          : _maxSubstringScan;
      for (var i = 0; i < scanLimit && found.length < 8; i++) {
        final tag = _allTags[i];
        if (!tag.startsWith(query) &&
            tag.contains(query) &&
            !selected.contains(tag)) {
          found.add(tag);
        }
      }
    }
    _suggestions = List.unmodifiable(found);
    _dialogSuggestions.value = _suggestions;
  }

  List<String> _contextualRelatedTags() {
    if (_filter.isNotEmpty || !_hasFilters) return const [];
    final selected = {for (final tag in _selectedTags) tag.toLowerCase()};
    return widget.client
        .relatedTagsFor(_currentFilters)
        .where((tag) => !selected.contains(tag.toLowerCase()))
        .take(10)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvMode.of(context);
    return TvOverscan(
      child: Scaffold(
        body: ListenableBuilder(
          listenable: _pagination,
          builder: (context, _) {
            final videos = _pagination.videos;
            final error = _pagination.error;
            final filters = _currentFilters;
            final extraCount = filters.activeExtraFilterCount;
            final relatedTags = _contextualRelatedTags();
            final availableOrders = _selectedTags.isNotEmpty
                ? CatalogOrder.searchOrders
                : CatalogOrder.values;
            return RefreshIndicator(
              onRefresh: () {
                if (!_hasFilters) return Future<void>.value();
                widget.client.clearCatalogCache();
                return _pagination.load(reset: true);
              },
              notificationPredicate: (_) => !tv,
              child: CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverAppBar(
                    pinned: true,
                    title: Text(
                      _category == null ? 'Теги' : categoryLabel(_category!),
                    ),
                    actions: [
                      ToolbarAction(
                        icon: Icons.tune_rounded,
                        label: extraCount > 0
                            ? 'Фильтры · $extraCount'
                            : 'Фильтры',
                        tooltip: 'Дополнительные фильтры',
                        badgeCount: extraCount,
                        onPressed: () => unawaited(_openFiltersDialog()),
                      ),
                      if (_hasFilters)
                        ToolbarAction(
                          icon: Icons.filter_alt_off_rounded,
                          label: 'Сбросить',
                          tooltip: 'Сбросить фильтры',
                          onPressed: _clearFilters,
                        ),
                      const SizedBox(width: 8),
                    ],
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              TvFocusFrame(
                                child: OutlinedButton.icon(
                                  onPressed: _chooseCategory,
                                  icon: const Icon(Icons.grid_view_rounded),
                                  label: Text(
                                    _category == null
                                        ? 'Выбрать категорию'
                                        : 'Изменить категорию',
                                  ),
                                ),
                              ),
                              if (_category != null)
                                TvFocusFrame(
                                  child: InputChip(
                                    label: Text(
                                      'Категория: ${categoryLabel(_category!)}',
                                    ),
                                    avatar: tv
                                        ? const Icon(
                                            Icons.close_rounded,
                                            size: 16,
                                          )
                                        : null,
                                    onPressed: tv ? _clearCategory : null,
                                    onDeleted: tv ? null : _clearCategory,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (_selectedTags.isNotEmpty) ...[
                            Wrap(
                              spacing: 7,
                              runSpacing: 7,
                              children: [
                                for (final tag in _selectedTags)
                                  TvFocusFrame(
                                    child: InputChip(
                                      label: Text('#$tag'),
                                      avatar: tv
                                          ? const Icon(
                                              Icons.close_rounded,
                                              size: 16,
                                            )
                                          : null,
                                      onPressed: tv
                                          ? () => _removeTag(tag)
                                          : null,
                                      onDeleted: tv
                                          ? null
                                          : () => _removeTag(tag),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                          ],
                          tv
                              ? Row(
                                  children: [
                                    Expanded(
                                      child: TvTextEntry(
                                        controller: _tagController,
                                        focusNode: _tagFocus,
                                        hint: 'Добавить тег',
                                        // «Готово» adds the typed tags, as on
                                        // a phone. A separate "+" step after
                                        // the keyboard read as "nothing
                                        // happened".
                                        onSubmitted: _addTag,
                                        onDraftChanged: _changeFilter,
                                        suggestions: _dialogSuggestions,
                                        applySuggestion: _completeDraft,
                                      ),
                                    ),
                                    TvFocusFrame(
                                      child: IconButton(
                                        tooltip: 'Добавить тег',
                                        onPressed: _filter.isEmpty
                                            ? null
                                            : () =>
                                                  _addTag(_tagController.text),
                                        icon: const Icon(Icons.add_rounded),
                                      ),
                                    ),
                                  ],
                                )
                              : TextField(
                                  controller: _tagController,
                                  focusNode: _tagFocus,
                                  onChanged: _changeFilter,
                                  onSubmitted: _addTag,
                                  textInputAction: TextInputAction.done,
                                  autocorrect: false,
                                  decoration: InputDecoration(
                                    labelText: 'Добавить тег',
                                    hintText: 'Введите название',
                                    prefixIcon: const Icon(Icons.tag_rounded),
                                    suffixIcon: IconButton(
                                      tooltip: 'Добавить тег',
                                      onPressed: () =>
                                          _addTag(_tagController.text),
                                      icon: const Icon(Icons.add_rounded),
                                    ),
                                  ),
                                ),
                          if (_suggestions.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final tag in _suggestions) ...[
                                    TvFocusFrame(
                                      child: ActionChip(
                                        avatar: const Icon(
                                          Icons.add_rounded,
                                          size: 17,
                                        ),
                                        label: Text(tag),
                                        onPressed: () => _addTag(
                                          _completeDraft(_filter, tag),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                  ],
                                ],
                              ),
                            ),
                          ] else if (relatedTags.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final tag in relatedTags) ...[
                                    TvFocusFrame(
                                      child: ActionChip(
                                        avatar: const Icon(
                                          Icons.add_rounded,
                                          size: 17,
                                        ),
                                        label: Text(tag),
                                        onPressed: () => _addTag(tag),
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (_hasFilters)
                    SliverToBoxAdapter(
                      child: CatalogOrderSelector(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        selected: availableOrders.contains(_order)
                            ? _order
                            : CatalogOrder.featured,
                        orders: availableOrders,
                        onChanged: _selectOrder,
                        featuredLabel: 'Актуальное',
                      ),
                    ),
                  if (extraCount > 0)
                    SliverToBoxAdapter(
                      child: ActiveExtraFilterChips(
                        filters: filters,
                        onChanged: _applyExtraFilters,
                      ),
                    ),
                  if (!_hasFilters)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: EmptyPanel(
                        icon: Icons.tag_rounded,
                        title: 'Выберите категорию или теги',
                        subtitle:
                            'Добавьте несколько тегов через запятую и при необходимости выберите категорию.',
                      ),
                    )
                  else
                    ...catalogResultSlivers(
                      videos: videos,
                      loading: _pagination.loading,
                      error: error,
                      onRetry: () => unawaited(_pagination.load(reset: true)),
                      onRetryMore: () => unawaited(_pagination.load()),
                      onOpen: (video) => widget.onOpenVideo(context, video),
                      emptyIcon: Icons.search_off_rounded,
                      emptyTitle: 'Совпадений нет',
                      emptySubtitle:
                          'Уберите один из тегов или измените фильтры.',
                      errorFallback: 'Не удалось загрузить подборку по тегам.',
                      previewHeadersProvider: widget.client.playerHeaders,
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
