import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/tv_mode.dart';
import '../../data/local_library.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import '../controllers/paged_items_controller.dart';
import '../navigation.dart';
import '../widgets/catalog_slivers.dart';
import '../widgets/common.dart';
import '../widgets/tv_focus.dart';
import 'photo_screens.dart';

typedef CreatorVideoOpener =
    void Function(BuildContext context, VideoSummary video);

enum _CreatorSection { videos, photos, shorts }

class CreatorScreen extends StatefulWidget {
  const CreatorScreen({
    required this.creator,
    required this.client,
    required this.library,
    required this.onOpenVideo,
    super.key,
  });

  final CreatorSummary creator;
  final PornhubClient client;
  final LocalLibrary library;
  final CreatorVideoOpener onOpenVideo;

  @override
  State<CreatorScreen> createState() => _CreatorScreenState();
}

class _CreatorScreenState extends State<CreatorScreen> {
  final _scrollController = ScrollController();
  late final PagedItemsController<VideoSummary> _videos;
  late final PagedItemsController<PhotoAlbumSummary> _albums;
  late final PagedItemsController<VideoSummary> _shorts;
  CreatorProfile? _profile;
  var _profileLoading = true;
  String? _profileError;
  var _section = _CreatorSection.videos;
  CatalogOrder _videoOrder = CatalogOrder.newest;
  var _switchingSection = false;

  @override
  void initState() {
    super.initState();
    _videos = PagedItemsController(
      (page) => widget.client.fetchCreatorVideos(
        _profile!,
        page: page,
        order: _videoOrder,
      ),
      idOf: (video) => video.id,
    );
    _albums = PagedItemsController(
      (page) => widget.client.fetchCreatorPhotoAlbums(_profile!, page: page),
      idOf: (album) => album.id,
    );
    _shorts = PagedItemsController(
      (page) => widget.client.fetchCreatorShorts(_profile!, page: page),
      idOf: (video) => video.id,
    );
    _videos.addListener(_onPageStateChanged);
    _albums.addListener(_onPageStateChanged);
    _shorts.addListener(_onPageStateChanged);
    _scrollController.addListener(_onScroll);
    unawaited(_loadProfile());
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _videos
      ..removeListener(_onPageStateChanged)
      ..dispose();
    _albums
      ..removeListener(_onPageStateChanged)
      ..dispose();
    _shorts
      ..removeListener(_onPageStateChanged)
      ..dispose();
    super.dispose();
  }

  void _onPageStateChanged() {
    if (mounted) setState(() {});
  }

  void _onScroll() {
    if (_switchingSection) return;
    if (_scrollController.position.extentAfter < 700) {
      unawaited(_loadActive(automatic: true));
    }
  }

  Future<void> _loadProfile() async {
    setState(() {
      _profileLoading = true;
      _profileError = null;
    });
    try {
      final profile = await widget.client.fetchCreatorProfile(widget.creator);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _profileLoading = false;
      });
      await _loadActive(reset: true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _profileLoading = false;
        _profileError = userErrorMessage(
          error,
          fallback: 'Не удалось загрузить страницу автора.',
        );
      });
    }
  }

  Future<void> _loadActive({bool reset = false, bool automatic = false}) async {
    if (_profile == null) return;
    switch (_section) {
      case _CreatorSection.videos:
        await _videos.load(reset: reset, automatic: automatic);
      case _CreatorSection.photos:
        await _albums.load(reset: reset, automatic: automatic);
      case _CreatorSection.shorts:
        await _shorts.load(reset: reset, automatic: automatic);
    }
  }

  void _selectSection(_CreatorSection section) {
    if (_section == section) return;
    _switchingSection = true;
    setState(() => _section = section);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _switchingSection = false;
    final hasItems = switch (section) {
      _CreatorSection.videos => _videos.items.isNotEmpty,
      _CreatorSection.photos => _albums.items.isNotEmpty,
      _CreatorSection.shorts => _shorts.items.isNotEmpty,
    };
    if (!hasItems) unawaited(_loadActive());
  }

  void _selectVideoOrder(CatalogOrder order) {
    if (_videoOrder == order) return;
    setState(() => _videoOrder = order);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    unawaited(_videos.load(reset: true));
  }

  List<_CreatorSection> _sections(CreatorProfile profile) => [
    _CreatorSection.videos,
    if (profile.photosUrl != null) _CreatorSection.photos,
    if (profile.shortsUrl != null ||
        profile.embeddedShorts.isNotEmpty ||
        widget.client.embeddedShortsFor(profile.creator.pageUrl).isNotEmpty)
      _CreatorSection.shorts,
  ];

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    if (_profileLoading && profile == null) {
      return TvOverscan(
        child: Scaffold(
          appBar: AppBar(title: Text(widget.creator.name)),
          body: const Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (_profileError != null && profile == null) {
      return TvOverscan(
        child: Scaffold(
          appBar: AppBar(title: Text(widget.creator.name)),
          body: RetryPanel(
            message: _profileError!,
            onRetry: () => unawaited(_loadProfile()),
          ),
        ),
      );
    }
    if (profile == null) return const SizedBox.shrink();

    return TvOverscan(
      child: Scaffold(
        body: RefreshIndicator(
          onRefresh: () => _loadActive(reset: true),
          notificationPredicate: (_) => !TvMode.of(context),
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverAppBar(
                pinned: true,
                title: Text(profile.creator.name),
                actions: [
                  if (TvMode.of(context))
                    ToolbarAction(
                      icon: Icons.refresh_rounded,
                      label: 'Обновить',
                      tooltip: 'Обновить раздел',
                      onPressed: () => unawaited(_loadActive(reset: true)),
                    ),
                ],
              ),
              SliverToBoxAdapter(
                child: _CreatorHeader(
                  profile: profile,
                  library: widget.library,
                ),
              ),
              SliverToBoxAdapter(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Row(
                    children: [
                      for (final section in _sections(profile)) ...[
                        TvFocusFrame(
                          child: ChoiceChip(
                            selected: _section == section,
                            showCheckmark: false,
                            onSelected: (_) => _selectSection(section),
                            avatar: Icon(
                              _sectionIcon(section),
                              size: 18,
                              color: _section == section
                                  ? AppColors.orangeSoft
                                  : AppColors.smoke,
                            ),
                            label: Text(_sectionLabel(section, profile)),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
              ),
              if (_section == _CreatorSection.videos)
                SliverToBoxAdapter(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Row(
                      children: [
                        for (final entry in const [
                          (CatalogOrder.newest, 'Новые'),
                          (CatalogOrder.mostViewed, 'Популярные'),
                          (CatalogOrder.topRated, 'Лучшие'),
                        ]) ...[
                          TvFocusFrame(
                            child: ChoiceChip(
                              selected: _videoOrder == entry.$1,
                              onSelected: (_) => _selectVideoOrder(entry.$1),
                              label: Text(entry.$2),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                ),
              ..._buildSection(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSection() {
    return switch (_section) {
      _CreatorSection.videos => _videoSection(_videos, isShorts: false),
      _CreatorSection.photos => _albumSection(_albums),
      _CreatorSection.shorts => _videoSection(_shorts, isShorts: true),
    };
  }

  List<Widget> _videoSection(
    PagedItemsController<VideoSummary> state, {
    required bool isShorts,
  }) => catalogResultSlivers(
    videos: state.items,
    loading: state.loading,
    error: state.error,
    onRetry: () => unawaited(_loadActive(reset: true)),
    onRetryMore: () => unawaited(_loadActive()),
    onOpen: (video) => isShorts
        ? openVideoScreen(
            context,
            widget.client,
            widget.library,
            video,
            preferShortDetails: true,
          )
        : widget.onOpenVideo(context, video),
    emptyTitle: 'Пусто',
    emptySubtitle: 'В этом разделе ничего нет.',
    errorFallback: 'Не удалось загрузить страницу автора.',
    previewHeadersProvider: widget.client.playerHeaders,
  );

  List<Widget> _albumSection(PagedItemsController<PhotoAlbumSummary> state) {
    if (state.items.isEmpty && state.loading) {
      return const [
        SliverFillRemaining(child: Center(child: CircularProgressIndicator())),
      ];
    }
    if (state.items.isEmpty && state.error != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: RetryPanel(
            message: userErrorMessage(
              state.error!,
              fallback: 'Не удалось загрузить страницу автора.',
            ),
            onRetry: () => unawaited(_loadActive(reset: true)),
          ),
        ),
      ];
    }
    if (state.items.isEmpty) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyPanel(
            icon: Icons.photo_library_outlined,
            title: 'Фото пока нет',
            subtitle: 'У автора нет доступных фотоальбомов.',
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 240,
            childAspectRatio: 0.82,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
          ),
          delegate: SliverChildBuilderDelegate((context, index) {
            final album = state.items[index];
            return _AlbumCard(
              album: album,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      PhotoAlbumScreen(album: album, client: widget.client),
                ),
              ),
            );
          }, childCount: state.items.length),
        ),
      ),
      ...paginationTailSlivers(
        loading: state.loading,
        error: state.error,
        onRetryMore: () => unawaited(_loadActive()),
      ),
    ];
  }
}

class _CreatorHeader extends StatelessWidget {
  const _CreatorHeader({required this.profile, required this.library});

  final CreatorProfile profile;
  final LocalLibrary library;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (profile.coverUrl.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(
                // A TV screen is short: a 3.2 banner took half of it and
                // pushed the sections and videos below the fold.
                aspectRatio: TvMode.of(context) ? 5.5 : 3.2,
                child: NetworkThumbnail(
                  imageUrl: profile.coverUrl,
                  tvMemCachePhysicalWidth: 1920,
                  errorWidget: (_, _, _) =>
                      const ColoredBox(color: AppColors.raised),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: AppColors.raised,
                foregroundImage: profile.avatarUrl.isEmpty
                    ? null
                    : CachedNetworkImageProvider(
                        profile.avatarUrl,
                        headers: VideoCard.imageHeaders,
                      ),
                child: profile.avatarUrl.isEmpty
                    ? const Icon(Icons.person_rounded, size: 28)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        profile.creator.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (profile.creator.verified) ...[
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.verified_rounded,
                        size: 20,
                        color: AppColors.orange,
                        semanticLabel: 'проверенный автор',
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (profile.creator.canOpen) ...[
            const SizedBox(height: 10),
            ListenableBuilder(
              listenable: library.followedCreatorsListenable,
              builder: (context, _) {
                final following = library.isFollowingCreator(
                  profile.creator.pageUrl,
                );
                return TvFocusFrame(
                  child: FilledButton.tonalIcon(
                    onPressed: () =>
                        unawaited(library.toggleFollowCreator(profile.creator)),
                    icon: Icon(
                      following
                          ? Icons.check_rounded
                          : Icons.person_add_alt_1_rounded,
                      size: 18,
                      color: following ? AppColors.orange : null,
                    ),
                    label: Text(following ? 'В подписках' : 'Подписаться'),
                  ),
                );
              },
            ),
          ],
          if (profile.description.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              profile.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.smoke, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({required this.album, required this.onTap});

  final PhotoAlbumSummary album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${album.title}, ${album.photoCount} фото',
      child: TvFocusFrame(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: NetworkThumbnail(
                    imageUrl: album.coverUrl,
                    tvMemCacheLogicalWidth: 220,
                    width: double.infinity,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                album.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (album.photoCount > 0)
                Text(
                  '${album.photoCount} фото',
                  style: const TextStyle(color: AppColors.smoke, fontSize: 12),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData _sectionIcon(_CreatorSection section) => switch (section) {
  _CreatorSection.videos => Icons.video_library_outlined,
  _CreatorSection.photos => Icons.photo_library_outlined,
  _CreatorSection.shorts => Icons.video_collection_outlined,
};

String _sectionLabel(_CreatorSection section, CreatorProfile profile) {
  final count = switch (section) {
    _CreatorSection.videos => profile.videoCount,
    _CreatorSection.photos => profile.photoCount,
    _CreatorSection.shorts => profile.shortsCount,
  };
  final label = switch (section) {
    _CreatorSection.videos => 'Видео',
    _CreatorSection.photos => 'Фото',
    _CreatorSection.shorts => 'Shorts',
  };
  return count > 0 ? '$label $count' : label;
}
