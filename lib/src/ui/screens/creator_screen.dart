import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../data/local_library.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import '../controllers/paged_items_controller.dart';
import '../widgets/common.dart';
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

  @override
  void initState() {
    super.initState();
    _videos = PagedItemsController(
      (page) => widget.client.fetchCreatorVideos(_profile!, page: page),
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
    if (_scrollController.position.extentAfter < 700) {
      unawaited(_loadActive());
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
        _profileError = _message(error);
      });
    }
  }

  Future<void> _loadActive({bool reset = false}) async {
    if (_profile == null) return;
    switch (_section) {
      case _CreatorSection.videos:
        await _videos.load(reset: reset);
      case _CreatorSection.photos:
        await _albums.load(reset: reset);
      case _CreatorSection.shorts:
        await _shorts.load(reset: reset);
    }
  }

  void _selectSection(_CreatorSection section) {
    if (_section == section) return;
    setState(() => _section = section);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    unawaited(_loadActive());
  }

  List<_CreatorSection> _sections(CreatorProfile profile) => [
    _CreatorSection.videos,
    if (profile.photosUrl != null) _CreatorSection.photos,
    if (profile.shortsUrl != null) _CreatorSection.shorts,
  ];

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    if (_profileLoading && profile == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.creator.name)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_profileError != null && profile == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.creator.name)),
        body: RetryPanel(
          message: _profileError!,
          onRetry: () => unawaited(_loadProfile()),
        ),
      );
    }
    if (profile == null) return const SizedBox.shrink();

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => _loadActive(reset: true),
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(pinned: true, title: Text(profile.creator.name)),
            SliverToBoxAdapter(child: _CreatorHeader(profile: profile)),
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: Row(
                  children: [
                    for (final section in _sections(profile)) ...[
                      ChoiceChip(
                        selected: _section == section,
                        onSelected: (_) => _selectSection(section),
                        avatar: Icon(_sectionIcon(section), size: 18),
                        label: Text(_sectionLabel(section, profile)),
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
    );
  }

  List<Widget> _buildSection() {
    return switch (_section) {
      _CreatorSection.videos => _videoSection(_videos),
      _CreatorSection.photos => _albumSection(_albums),
      _CreatorSection.shorts => _videoSection(_shorts),
    };
  }

  List<Widget> _videoSection(PagedItemsController<VideoSummary> state) {
    if (state.items.isEmpty && state.loading) {
      return const [LoadingGridSliver()];
    }
    if (state.items.isEmpty && state.error != null) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: RetryPanel(
            message: _message(state.error!),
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
            icon: Icons.video_library_outlined,
            title: 'Здесь пока пусто',
            subtitle: 'У автора нет доступных роликов в этом разделе.',
          ),
        ),
      ];
    }
    return [
      VideoGridSliver(
        videos: state.items,
        onTap: (video) => widget.onOpenVideo(context, video),
      ),
      ..._tail(state),
    ];
  }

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
            message: _message(state.error!),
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
      ..._tail(state),
    ];
  }

  List<Widget> _tail<T>(PagedItemsController<T> state) => [
    if (state.loading)
      const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
    if (state.error != null)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: OutlinedButton.icon(
            onPressed: () => unawaited(_loadActive()),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Повторить загрузку'),
          ),
        ),
      ),
  ];
}

class _CreatorHeader extends StatelessWidget {
  const _CreatorHeader({required this.profile});

  final CreatorProfile profile;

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
                aspectRatio: 3.2,
                child: CachedNetworkImage(
                  imageUrl: profile.coverUrl,
                  httpHeaders: VideoCard.imageHeaders,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) =>
                      const ColoredBox(color: AppColors.raised),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: AppColors.raised,
                foregroundImage: profile.avatarUrl.isEmpty
                    ? null
                    : CachedNetworkImageProvider(
                        profile.avatarUrl,
                        headers: VideoCard.imageHeaders,
                      ),
                child: profile.avatarUrl.isEmpty
                    ? const Icon(Icons.person_rounded, size: 32)
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.creator.name,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (profile.creator.kind.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        _creatorKindLabel(profile.creator.kind),
                        style: const TextStyle(color: AppColors.smoke),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (profile.description.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              profile.description,
              maxLines: 4,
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
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: album.coverUrl,
                  httpHeaders: VideoCard.imageHeaders,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  errorWidget: (_, _, _) => const ColoredBox(
                    color: AppColors.raised,
                    child: Center(child: Icon(Icons.broken_image_outlined)),
                  ),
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

String _creatorKindLabel(String kind) => switch (kind) {
  'model' => 'Модель',
  'pornstar' => 'Исполнитель',
  'channel' => 'Канал',
  'user' => 'Пользователь',
  _ => 'Автор',
};

String _message(Object error) {
  if (error is PornhubClientException) return error.message;
  return 'Не удалось загрузить страницу автора.';
}
