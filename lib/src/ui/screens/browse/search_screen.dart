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
  CatalogOrder _order = CatalogOrder.featured;
  String _query = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _pagination = PaginatedVideoController(
      (page) =>
          widget.client.fetchVideos(page: page, query: _query, order: _order),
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
    if (_scrollController.position.extentAfter < 700) unawaited(_load());
  }

  void _submit(String value) {
    final query = value.trim();
    if (query.isEmpty) return;
    _focusNode.unfocus();
    setState(() => _query = query);
    unawaited(_load(reset: true));
  }

  void _selectOrder(CatalogOrder order) {
    if (_order == order) return;
    setState(() => _order = order);
    unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) {
    if (_query.isEmpty) return Future<void>.value();
    return _pagination.load(reset: reset);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: _pagination,
      builder: (context, _) {
        final videos = _pagination.videos;
        final error = _pagination.error;
        return CustomScrollView(
          controller: _scrollController,
          slivers: [
            SliverAppBar(
              pinned: true,
              toolbarHeight: 72,
              titleSpacing: 16,
              title: TextField(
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
            ),
            if (_query.isNotEmpty)
              SliverToBoxAdapter(
                child: CatalogOrderSelector(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  selected: _order,
                  onChanged: _selectOrder,
                  featuredLabel: 'Актуальное',
                ),
              ),
            if (_query.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyPanel(
                  icon: Icons.manage_search_rounded,
                  title: 'Найдите нужное',
                  subtitle:
                      'Поиск работает по названию, тегам и именам авторов.',
                ),
              )
            else if (videos.isEmpty && _pagination.loading)
              const LoadingGridSliver()
            else if (videos.isEmpty && error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: RetryPanel(
                  message: _message(error),
                  onRetry: () => unawaited(_load(reset: true)),
                ),
              )
            else if (videos.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyPanel(
                  icon: Icons.search_off_rounded,
                  title: 'Ничего не найдено',
                  subtitle: 'Измените запрос или выберите другую сортировку.',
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
          ],
        );
      },
    );
  }
}
