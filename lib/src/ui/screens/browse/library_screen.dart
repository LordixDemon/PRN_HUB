part of '../browse_screens.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({required this.client, required this.library, super.key});

  final PornhubClient client;
  final LocalLibrary library;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen>
    with AutomaticKeepAliveClientMixin {
  var _section = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedBuilder(
      animation: widget.library,
      builder: (context, _) {
        final favoriteVideos = widget.library.favorites;
        final historyEntries = widget.library.history;
        final videos = _section == 0
            ? favoriteVideos
            : historyEntries.map((entry) => entry.video).toList();

        return CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              toolbarHeight: videos.isEmpty ? 0 : 52,
              actions: [
                if (videos.isNotEmpty)
                  IconButton(
                    tooltip: 'Очистить раздел',
                    onPressed: () => _confirmClear(
                      context,
                      title: _section == 0
                          ? 'Очистить сохранённое?'
                          : 'Очистить историю?',
                      action: _section == 0
                          ? widget.library.clearFavorites
                          : widget.library.clearHistory,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
              ],
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: 0,
                      icon: const Icon(Icons.bookmark_outline_rounded),
                      label: Text('Сохранённые ${favoriteVideos.length}'),
                    ),
                    ButtonSegment(
                      value: 1,
                      icon: const Icon(Icons.history_rounded),
                      label: Text('История ${historyEntries.length}'),
                    ),
                  ],
                  selected: {_section},
                  onSelectionChanged: (selection) {
                    setState(() => _section = selection.first);
                  },
                ),
              ),
            ),
            if (videos.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyPanel(
                  icon: _section == 0
                      ? Icons.bookmark_add_outlined
                      : Icons.history_toggle_off_rounded,
                  title: _section == 0 ? 'Пока пусто' : 'История пуста',
                  subtitle: _section == 0
                      ? 'Нажмите закладку на странице ролика, чтобы сохранить его здесь.'
                      : 'Просмотренные ролики появятся здесь автоматически.',
                ),
              )
            else
              VideoGridSliver(
                videos: videos,
                progressFor: _section == 0
                    ? null
                    : (video) {
                        final entry = historyEntries
                            .where((item) => item.video.id == video.id)
                            .firstOrNull;
                        if (entry == null) return null;
                        final total = _durationSeconds(video.duration);
                        if (total <= 0) return null;
                        return entry.positionSeconds / total;
                      },
                onTap: (video) =>
                    _openVideo(context, widget.client, widget.library, video),
              ),
          ],
        );
      },
    );
  }
}
