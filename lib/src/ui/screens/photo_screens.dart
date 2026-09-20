import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_theme.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import '../controllers/paged_items_controller.dart';
import '../widgets/common.dart';

class PhotoAlbumScreen extends StatefulWidget {
  const PhotoAlbumScreen({
    required this.album,
    required this.client,
    super.key,
  });

  final PhotoAlbumSummary album;
  final PornhubClient client;

  @override
  State<PhotoAlbumScreen> createState() => _PhotoAlbumScreenState();
}

class _PhotoAlbumScreenState extends State<PhotoAlbumScreen> {
  final _scrollController = ScrollController();
  late final PagedItemsController<PhotoItem> _photos;

  @override
  void initState() {
    super.initState();
    _photos = PagedItemsController(
      (page) => widget.client.fetchAlbumPhotos(widget.album, page: page),
      idOf: (photo) => photo.id,
    )..addListener(_onPageStateChanged);
    _scrollController.addListener(_onScroll);
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _photos
      ..removeListener(_onPageStateChanged)
      ..dispose();
    super.dispose();
  }

  void _onPageStateChanged() {
    if (mounted) setState(() {});
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 600) unawaited(_load());
  }

  Future<void> _load({bool reset = false}) => _photos.load(reset: reset);

  void _openPhoto(int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoViewerScreen(
          photos: List.unmodifiable(_photos.items),
          initialIndex: index,
          client: widget.client,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = _photos.items;
    final loading = _photos.loading;
    final error = _photos.error;
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(pinned: true, title: Text(widget.album.title)),
            if (photos.isEmpty && loading)
              const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator()),
              )
            else if (photos.isEmpty && error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: RetryPanel(
                  message: _photoErrorMessage(error),
                  onRetry: () => unawaited(_load(reset: true)),
                ),
              )
            else if (photos.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyPanel(
                  icon: Icons.photo_library_outlined,
                  title: 'Фото не найдены',
                  subtitle: 'В этом альбоме пока нет доступных фотографий.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final photo = photos[index];
                    return Semantics(
                      button: true,
                      label: 'Открыть фото ${index + 1}',
                      child: InkWell(
                        onTap: () => _openPhoto(index),
                        borderRadius: BorderRadius.circular(10),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: CachedNetworkImage(
                            imageUrl: photo.thumbnailUrl,
                            httpHeaders: VideoCard.imageHeaders,
                            fit: BoxFit.cover,
                            placeholder: (_, _) =>
                                const ColoredBox(color: AppColors.raised),
                            errorWidget: (_, _, _) => const ColoredBox(
                              color: AppColors.raised,
                              child: Icon(Icons.broken_image_outlined),
                            ),
                          ),
                        ),
                      ),
                    );
                  }, childCount: photos.length),
                ),
              ),
            if (photos.isNotEmpty && loading)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
            if (photos.isNotEmpty && error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(_load()),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Повторить загрузку'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _photoErrorMessage(Object error) {
  if (error is PornhubClientException) return error.message;
  return 'Не удалось загрузить фото.';
}

class PhotoViewerScreen extends StatefulWidget {
  const PhotoViewerScreen({
    required this.photos,
    required this.initialIndex,
    required this.client,
    super.key,
  });

  final List<PhotoItem> photos;
  final int initialIndex;
  final PornhubClient client;

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  late final PageController _pageController;
  final _details = <String, Future<PhotoItem>>{};
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.photos.length - 1);
    _pageController = PageController(initialPage: _index);
    _prefetch(_index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<PhotoItem> _detailsFor(PhotoItem photo) {
    return _details.putIfAbsent(
      photo.id,
      () => widget.client.fetchPhotoDetails(photo),
    );
  }

  void _prefetch(int index) {
    for (final candidate in [index, index + 1]) {
      if (candidate >= 0 && candidate < widget.photos.length) {
        unawaited(_detailsFor(widget.photos[candidate]));
      }
    }
  }

  Future<void> _share() {
    final photo = widget.photos[_index];
    return SharePlus.instance.share(
      ShareParams(text: '${photo.title}\n${photo.pageUrl}'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text('${_index + 1} / ${widget.photos.length}'),
        actions: [
          IconButton(
            tooltip: 'Поделиться',
            onPressed: () => unawaited(_share()),
            icon: const Icon(Icons.share_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.photos.length,
        onPageChanged: (index) {
          setState(() => _index = index);
          _prefetch(index);
        },
        itemBuilder: (context, index) {
          final photo = widget.photos[index];
          return FutureBuilder<PhotoItem>(
            future: _detailsFor(photo),
            builder: (context, snapshot) {
              final resolved = snapshot.data ?? photo;
              if (snapshot.hasError && resolved.imageUrl.isEmpty) {
                return const Center(child: Text('Фото недоступно.'));
              }
              return InteractiveViewer(
                minScale: 1,
                maxScale: 5,
                child: Center(
                  child: CachedNetworkImage(
                    imageUrl: resolved.imageUrl,
                    httpHeaders: VideoCard.imageHeaders,
                    fit: BoxFit.contain,
                    placeholder: (_, _) =>
                        const Center(child: CircularProgressIndicator()),
                    errorWidget: (_, _, _) => const Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: AppColors.smoke,
                        size: 48,
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
