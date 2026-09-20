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
  CatalogOrder _order = CatalogOrder.featured;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _pagination = PaginatedVideoController(
      (page) => widget.client.fetchVideos(page: page, order: _order),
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
      unawaited(_pagination.load());
    }
  }

  void _selectOrder(CatalogOrder order) {
    if (_order == order) return;
    setState(() => _order = order);
    unawaited(_pagination.load(reset: true));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: _pagination,
      builder: (context, _) {
        final videos = _pagination.videos;
        final error = _pagination.error;
        return RefreshIndicator(
          onRefresh: () => _pagination.load(reset: true),
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverAppBar(
                pinned: true,
                toolbarHeight: 60,
                titleSpacing: 16,
                title: CatalogOrderSelector(
                  selected: _order,
                  onChanged: _selectOrder,
                ),
                actions: [
                  IconButton(
                    tooltip: 'О приложении и данные',
                    onPressed: () => _showSettings(context, widget.library),
                    icon: const Icon(Icons.tune_rounded),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
              if (videos.isEmpty && _pagination.loading)
                const LoadingGridSliver()
              else if (videos.isEmpty && error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: RetryPanel(
                    message: _message(error),
                    onRetry: () => unawaited(_pagination.load(reset: true)),
                  ),
                )
              else
                VideoGridSliver(
                  videos: videos,
                  onTap: (video) =>
                      _openVideo(context, widget.client, widget.library, video),
                ),
              if (videos.isNotEmpty && _pagination.loading)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
              if (videos.isNotEmpty && error != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(_pagination.load()),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Повторить загрузку'),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
