part of '../browse_screens.dart';

class VideoGridPage extends StatefulWidget {
  const VideoGridPage({
    required this.title,
    required this.client,
    required this.library,
    required this.onNavigate,
    this.category,
    this.query,
    super.key,
  });

  final String title;
  final String? category;
  final String? query;
  final PornhubClient client;
  final LocalLibrary library;
  final ValueChanged<int> onNavigate;

  @override
  State<VideoGridPage> createState() => _VideoGridPageState();
}

class _VideoGridPageState extends State<VideoGridPage> {
  final _scrollController = ScrollController();
  late final PaginatedVideoController _pagination;
  CatalogOrder _order = CatalogOrder.featured;

  @override
  void initState() {
    super.initState();
    _pagination = PaginatedVideoController(
      (page) => widget.client.fetchVideos(
        page: page,
        category: widget.category,
        query: widget.query,
        order: _order,
      ),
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
    return ListenableBuilder(
      listenable: _pagination,
      builder: (context, _) {
        final videos = _pagination.videos;
        final error = _pagination.error;
        return Scaffold(
          bottomNavigationBar: AppNavigationBar(
            selectedIndex: 1,
            onDestinationSelected: (value) {
              widget.onNavigate(value);
              Navigator.of(context).popUntil((route) => route.isFirst);
            },
          ),
          body: RefreshIndicator(
            onRefresh: () => _pagination.load(reset: true),
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverAppBar(
                  pinned: true,
                  toolbarHeight: 64,
                  title: Text(widget.title),
                ),
                SliverToBoxAdapter(
                  child: CatalogOrderSelector(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    selected: _order,
                    onChanged: _selectOrder,
                    featuredLabel: widget.query == null
                        ? 'Избранное'
                        : 'Актуальное',
                  ),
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
                else if (videos.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyPanel(
                      icon: Icons.video_library_outlined,
                      title: 'Здесь пока пусто',
                      subtitle: 'Попробуйте другую сортировку.',
                    ),
                  )
                else
                  VideoGridSliver(
                    videos: videos,
                    onTap: (video) => _openVideo(
                      context,
                      widget.client,
                      widget.library,
                      video,
                    ),
                  ),
                if (videos.isNotEmpty && _pagination.loading)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
