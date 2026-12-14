part of '../browse_screens.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({required this.client, required this.library, super.key});

  final PornhubClient client;
  final LocalLibrary library;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with AutomaticKeepAliveClientMixin {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final _scrollController = ScrollController();
  late final PaginatedVideoController _pagination;
  CatalogFilters _filters = CatalogFilters();
  String _query = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _pagination = PaginatedVideoController(
      (page) => widget.client.fetchCatalog(
        filters: _filters,
        query: _query,
        page: page,
      ),
    );
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _pagination.dispose();
    _controller.dispose();
    _focusNode.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 700) {
      unawaited(_load(automatic: true));
    }
  }

  void _submit(String value) {
    final query = value.trim();
    _focusNode.unfocus();
    setState(() => _query = query);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    if (query.isEmpty) {
      _pagination.clear();
      return;
    }
    unawaited(widget.library.recordSearch(query));
    unawaited(_load(reset: true));
  }

  void _applyFilters(CatalogFilters next) {
    if (_filters == next) return;
    setState(() => _filters = next);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    unawaited(_load(reset: true));
  }

  void _selectOrder(CatalogOrder order) =>
      _applyFilters(_filters.copyWith(order: order));

  Future<void> _openFilters() async {
    final updated = await showCatalogFiltersDialog(
      context,
      current: _filters,
      client: widget.client,
      allowCategoryPick: true,
    );
    if (!mounted || updated == null) return;
    _applyFilters(updated);
  }

  void _applyRelatedTag(String tag) {
    _controller.text = tag;
    _submit(tag);
  }

  Future<void> _load({bool reset = false, bool automatic = false}) {
    if (_query.isEmpty) return Future<void>.value();
    return _pagination.load(reset: reset, automatic: automatic);
  }

  List<String> _resolveRelatedTags() {
    if (_query.isEmpty) return const <String>[];
    final fromFilters = widget.client.relatedTagsFor(
      _filters.copyWith(tags: [_query]),
    );
    if (fromFilters.isNotEmpty) return fromFilters;
    return widget.client.relatedTagsForQuery(
      _query,
      category: _filters.category,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tv = TvMode.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        _pagination,
        widget.library.searchHistoryListenable,
      ]),
      builder: (context, _) {
        final videos = _pagination.videos;
        final error = _pagination.error;
        final filterCount =
            _filters.activeExtraFilterCount +
            (_filters.category != null ? 1 : 0);
        final relatedTags = _resolveRelatedTags();
        final recentSearches = widget.library.searchHistory;
        return CustomScrollView(
          controller: _scrollController,
          slivers: [
            SliverAppBar(
              pinned: true,
              toolbarHeight: 72,
              titleSpacing: 16,
              title: tv
                  ? TvTextEntry(
                      controller: _controller,
                      hint: 'Название, тег или автор',
                      onSubmitted: _submit,
                    )
                  : TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      autofocus: false,
                      onSubmitted: _submit,
                      textInputAction: TextInputAction.search,
                      autocorrect: false,
                      decoration: InputDecoration(
                        hintText: 'Название, тег или автор',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: IconButton(
                          tooltip: 'Искать',
                          onPressed: () => _submit(_controller.text),
                          icon: const Icon(Icons.arrow_forward_rounded),
                        ),
                      ),
                    ),
              actions: [
                if (_query.isNotEmpty) ...[
                  ToolbarAction(
                    icon: Icons.tune_rounded,
                    label: filterCount > 0
                        ? 'Фильтры · $filterCount'
                        : 'Фильтры',
                    tooltip: 'Фильтры поиска',
                    badgeCount: filterCount,
                    onPressed: () => unawaited(_openFilters()),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
            if (_query.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: CatalogOrderSelector(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  selected: CatalogOrder.searchOrders.contains(_filters.order)
                      ? _filters.order
                      : CatalogOrder.featured,
                  orders: CatalogOrder.searchOrders,
                  onChanged: _selectOrder,
                  featuredLabel: 'Актуальное',
                ),
              ),
              if (_filters.category != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        TvFocusFrame(
                          child: InputChip(
                            label: Text(
                              'Категория: ${categoryLabel(_filters.category!)}',
                            ),
                            avatar: tv
                                ? const Icon(Icons.close_rounded, size: 16)
                                : null,
                            onPressed: tv
                                ? () => _applyFilters(
                                    _filters.copyWith(category: null),
                                  )
                                : null,
                            onDeleted: tv
                                ? null
                                : () => _applyFilters(
                                    _filters.copyWith(category: null),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_filters.activeExtraFilterCount > 0)
                SliverToBoxAdapter(
                  child: ActiveExtraFilterChips(
                    filters: _filters,
                    onChanged: _applyFilters,
                  ),
                ),
              if (relatedTags.isNotEmpty)
                SliverToBoxAdapter(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Row(
                      children: [
                        for (final tag in relatedTags.take(10)) ...[
                          TvFocusFrame(
                            child: ActionChip(
                              avatar: const Icon(Icons.tag_rounded, size: 16),
                              label: Text(tag),
                              onPressed: () => _applyRelatedTag(tag),
                            ),
                          ),
                          const SizedBox(width: 7),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
            if (_query.isEmpty) ...[
              if (recentSearches.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Недавние запросы',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.smoke,
                                ),
                              ),
                            ),
                            TvFocusFrame(
                              child: TextButton(
                                onPressed: () => unawaited(
                                  widget.library.clearSearchHistory(),
                                ),
                                child: const Text('Очистить историю'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final item in recentSearches)
                              TvFocusFrame(
                                child: tv
                                    ? ActionChip(
                                        avatar: const Icon(
                                          Icons.history_rounded,
                                          size: 16,
                                        ),
                                        label: Text(item),
                                        onPressed: () => _applyRelatedTag(item),
                                      )
                                    : InputChip(
                                        avatar: const Icon(
                                          Icons.history_rounded,
                                          size: 16,
                                        ),
                                        label: Text(item),
                                        onPressed: () => _applyRelatedTag(item),
                                        onDeleted: () => unawaited(
                                          widget.library.removeSearch(item),
                                        ),
                                      ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyPanel(
                  icon: Icons.manage_search_rounded,
                  title: 'Найдите нужное',
                  subtitle: 'Поиск по названию, тегам и авторам.',
                ),
              ),
            ] else
              ...catalogResultSlivers(
                videos: videos,
                loading: _pagination.loading,
                error: error,
                onRetry: () => unawaited(_load(reset: true)),
                onRetryMore: () => unawaited(_load()),
                onOpen: (video) => openVideoScreen(
                  context,
                  widget.client,
                  widget.library,
                  video,
                ),
                emptyIcon: Icons.search_off_rounded,
                emptyTitle: 'Ничего не найдено',
                emptySubtitle: 'Измените запрос или фильтры.',
                previewHeadersProvider: widget.client.playerHeaders,
              ),
          ],
        );
      },
    );
  }
}
