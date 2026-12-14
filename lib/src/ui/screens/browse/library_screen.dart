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
  final _sectionFocus = [FocusNode(), FocusNode(), FocusNode()];

  @override
  void dispose() {
    for (final node in _sectionFocus) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  void _openCreator(CreatorSummary creator) {
    if (!creator.canOpen) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CreatorScreen(
          creator: creator,
          client: widget.client,
          library: widget.library,
          onOpenVideo: (pageContext, video) => openVideoScreen(
            pageContext,
            widget.client,
            widget.library,
            video,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: widget.library,
      builder: (context, _) {
        final favoriteVideos = widget.library.favorites;
        final historyEntries = widget.library.history;
        final followedCreators = widget.library.followedCreators;
        final videos = _section == 0
            ? favoriteVideos
            : _section == 1
            ? historyEntries.map((entry) => entry.video).toList(growable: false)
            : const <VideoSummary>[];
        final hasItems = switch (_section) {
          0 => favoriteVideos.isNotEmpty,
          1 => historyEntries.isNotEmpty,
          _ => followedCreators.isNotEmpty,
        };

        return CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              toolbarHeight: hasItems ? 52 : 0,
              actions: [
                if (hasItems)
                  ToolbarAction(
                    icon: Icons.delete_outline_rounded,
                    label: 'Очистить',
                    tooltip: 'Очистить раздел',
                    onPressed: () async {
                      await _confirmClear(
                        context,
                        title: switch (_section) {
                          0 => 'Очистить сохранённое?',
                          1 => 'Очистить историю?',
                          _ => 'Очистить подписки?',
                        },
                        action: switch (_section) {
                          0 => widget.library.clearFavorites,
                          1 => widget.library.clearHistory,
                          _ => widget.library.clearFollowedCreators,
                        },
                      );
                      if (mounted) _sectionFocus[_section].requestFocus();
                    },
                  ),
                const SizedBox(width: 8),
              ],
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                // Chips hug their labels, like the catalog order chips. Expanded
                // halves stretched the focus frame across the whole row.
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final entry in [
                      (
                        0,
                        Icons.bookmark_outline_rounded,
                        'Сохранённые',
                        favoriteVideos.length,
                      ),
                      (
                        1,
                        Icons.history_rounded,
                        'История',
                        historyEntries.length,
                      ),
                      (
                        2,
                        Icons.people_outline_rounded,
                        'Авторы',
                        followedCreators.length,
                      ),
                    ])
                      TvFocusFrame(
                        radius: 22,
                        child: ChoiceChip(
                          focusNode: _sectionFocus[entry.$1],
                          selected: _section == entry.$1,
                          showCheckmark: false,
                          avatar: Icon(
                            entry.$2,
                            size: 18,
                            color: _section == entry.$1
                                ? AppColors.orangeSoft
                                : AppColors.smoke,
                          ),
                          label: Text('${entry.$3} ${entry.$4}'),
                          onSelected: (_) {
                            if (_section != entry.$1) {
                              setState(() => _section = entry.$1);
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_section == 2) ...[
              if (followedCreators.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyPanel(
                    icon: Icons.person_add_outlined,
                    title: 'Нет подписок',
                    subtitle: 'Нажмите «Подписаться» на странице автора.',
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 340,
                          mainAxisExtent: 76,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 12,
                        ),
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final creator = followedCreators[index];
                      return _FollowedCreatorCard(
                        creator: creator,
                        onTap: () => _openCreator(creator),
                      );
                    }, childCount: followedCreators.length),
                  ),
                ),
            ] else if (videos.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyPanel(
                  icon: _section == 0
                      ? Icons.bookmark_add_outlined
                      : Icons.history_toggle_off_rounded,
                  title: _section == 0 ? 'Пока пусто' : 'История пуста',
                  subtitle: _section == 0
                      ? 'Сохраните ролик закладкой на странице видео.'
                      : 'Просмотренные ролики появятся здесь.',
                ),
              )
            else
              VideoGridSliver(
                videos: videos,
                previewHeadersProvider: widget.client.playerHeaders,
                progressFor: _section == 0
                    ? null
                    : (video) {
                        final position = widget.library.positionFor(video.id);
                        if (position <= 0) return null;
                        final total = durationToSeconds(video.duration);
                        if (total <= 0) return null;
                        return position / total;
                      },
                onTap: (video) => openVideoScreen(
                  context,
                  widget.client,
                  widget.library,
                  video,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FollowedCreatorCard extends StatelessWidget {
  const _FollowedCreatorCard({required this.creator, required this.onTap});

  final CreatorSummary creator;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kindLabel = switch (creator.kind) {
      'model' => 'Модель',
      'pornstar' => 'Порнозвезда',
      'channel' => 'Канал',
      'user' => 'Пользователь',
      _ => '',
    };
    return Semantics(
      button: true,
      label: 'Открыть страницу автора ${creator.name}',
      child: TvFocusFrame(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.graphite,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: AppColors.raised,
                    foregroundImage: creator.avatarUrl.isEmpty
                        ? null
                        : CachedNetworkImageProvider(
                            creator.avatarUrl,
                            headers: VideoCard.imageHeaders,
                          ),
                    child: creator.avatarUrl.isEmpty
                        ? const Icon(
                            Icons.person_outline_rounded,
                            color: AppColors.smoke,
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                creator.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (creator.verified) ...[
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.verified_rounded,
                                size: 15,
                                color: AppColors.orange,
                                semanticLabel: 'проверенный автор',
                              ),
                            ],
                          ],
                        ),
                        if (kindLabel.isNotEmpty)
                          Text(
                            kindLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.smoke,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.smoke,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
