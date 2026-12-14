part of '../browse_screens.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({required this.client, required this.library, super.key});

  final PornhubClient client;
  final LocalLibrary library;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with AutomaticKeepAliveClientMixin {
  final _scrollController = ScrollController();
  late final PaginatedVideoController _pagination;
  CatalogFilters _filters = CatalogFilters();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _pagination = PaginatedVideoController(
      (page) => widget.client.fetchCatalog(filters: _filters, page: page),
      maxConsecutiveDuplicatePages: 2,
    );
    _scrollController.addListener(_onScroll);
    unawaited(_pagination.load(reset: true));
  }

  @override
  void dispose() {
    _pagination.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 700) {
      unawaited(_pagination.load(automatic: true));
    }
  }

  void _applyFilters(CatalogFilters next) {
    if (_filters == next) return;
    setState(() => _filters = next);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    unawaited(_pagination.load(reset: true));
  }

  void _selectOrder(CatalogOrder order) =>
      _applyFilters(_filters.copyWith(order: order));

  Future<void> _openFilters() async {
    final updated = await showCatalogFiltersDialog(
      context,
      current: _filters,
      client: widget.client,
    );
    if (!mounted || updated == null) return;
    _applyFilters(updated);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final extraCount = _filters.activeExtraFilterCount;
    return ListenableBuilder(
      listenable: _pagination,
      builder: (context, _) {
        final videos = _pagination.videos;
        final error = _pagination.error;
        return RefreshIndicator(
          onRefresh: () {
            widget.client.clearCatalogCache();
            return _pagination.load(reset: true);
          },
          notificationPredicate: (_) => !TvMode.of(context),
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverAppBar(
                pinned: true,
                toolbarHeight: 60,
                titleSpacing: 16,
                title: CatalogOrderSelector(
                  selected: _filters.order,
                  onChanged: _selectOrder,
                ),
                actions: [
                  ToolbarAction(
                    icon: Icons.tune_rounded,
                    label: extraCount > 0 ? 'Фильтры · $extraCount' : 'Фильтры',
                    tooltip: 'Фильтры каталога',
                    badgeCount: extraCount,
                    onPressed: () => unawaited(_openFilters()),
                  ),
                  if (TvMode.of(context))
                    ToolbarAction(
                      icon: Icons.refresh_rounded,
                      label: 'Обновить',
                      tooltip: 'Обновить каталог',
                      onPressed: () {
                        widget.client.clearCatalogCache();
                        unawaited(_pagination.load(reset: true));
                      },
                    ),
                  // A gear, not "tune": this opens app info and local data,
                  // not catalog filters. On TV it lives in the sidebar, which
                  // leaves the app bar room for the order chips.
                  if (!TvMode.of(context))
                    ToolbarAction(
                      icon: Icons.settings_outlined,
                      label: 'Настройки',
                      tooltip: 'О приложении и данные',
                      onPressed: () => _showSettings(context, widget.library),
                    ),
                  const SizedBox(width: 8),
                ],
              ),
              if (extraCount > 0)
                SliverToBoxAdapter(
                  child: ActiveExtraFilterChips(
                    filters: _filters,
                    onChanged: _applyFilters,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  ),
                ),
              ...catalogResultSlivers(
                videos: videos,
                loading: _pagination.loading,
                error: error,
                onRetry: () => unawaited(_pagination.load(reset: true)),
                onOpen: (video) => openVideoScreen(
                  context,
                  widget.client,
                  widget.library,
                  video,
                ),
                emptyTitle: 'Каталог пока пуст',
                emptySubtitle: 'Выберите другую сортировку или обновите.',
                onRetryMore: () => unawaited(_pagination.load()),
                previewHeadersProvider: widget.client.playerHeaders,
              ),
            ],
          ),
        );
      },
    );
  }
}
