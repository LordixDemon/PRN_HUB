import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_theme.dart';
import '../../core/tv_mode.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import '../controllers/paged_items_controller.dart';
import '../navigation.dart';
import '../widgets/catalog_slivers.dart';
import '../widgets/common.dart';
import '../widgets/tv_focus.dart';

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
    if (_scrollController.position.extentAfter < 600) {
      unawaited(_photos.load(automatic: true));
    }
  }

  Future<void> _load({bool reset = false}) => _photos.load(reset: reset);

  void _openPhoto(int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoViewerScreen(
          photos: _photos.items,
          initialIndex: index,
          client: widget.client,
          controller: _photos,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = _photos.items;
    final loading = _photos.loading;
    final error = _photos.error;
    return TvOverscan(
      child: Scaffold(
        body: RefreshIndicator(
          onRefresh: () => _load(reset: true),
          notificationPredicate: (_) => !TvMode.of(context),
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverAppBar(
                pinned: true,
                title: Text(widget.album.title),
                actions: [
                  if (TvMode.of(context))
                    ToolbarAction(
                      icon: Icons.refresh_rounded,
                      label: 'Обновить',
                      tooltip: 'Обновить альбом',
                      onPressed: () => unawaited(_load(reset: true)),
                    ),
                ],
              ),
              if (photos.isEmpty && loading)
                const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (photos.isEmpty && error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: RetryPanel(
                    message: userErrorMessage(
                      error,
                      fallback: 'Не удалось загрузить фото.',
                    ),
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
              else ...[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                        ),
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final photo = photos[index];
                      return Semantics(
                        button: true,
                        label: 'Открыть фото ${index + 1}',
                        child: TvFocusFrame(
                          child: InkWell(
                            onTap: () => _openPhoto(index),
                            borderRadius: BorderRadius.circular(10),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: NetworkThumbnail(
                                imageUrl: photo.thumbnailUrl,
                                tvMemCacheLogicalWidth: 220,
                                placeholder: (_, _) =>
                                    const ColoredBox(color: AppColors.raised),
                              ),
                            ),
                          ),
                        ),
                      );
                    }, childCount: photos.length),
                  ),
                ),
                ...paginationTailSlivers(
                  loading: loading,
                  error: error,
                  onRetryMore: () => unawaited(_load()),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class PhotoViewerScreen extends StatefulWidget {
  const PhotoViewerScreen({
    required this.photos,
    required this.initialIndex,
    required this.client,
    this.controller,
    super.key,
  });

  final List<PhotoItem> photos;
  final int initialIndex;
  final PornhubClient client;

  /// Optional live pagination controller so swiping near the end loads page 2+.
  final PagedItemsController<PhotoItem>? controller;

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  static const _detailsCacheLimit = 20;

  late final PageController _pageController;
  final _details = <String, Future<PhotoItem>>{};
  late int _index;
  final _surfaceFocus = FocusNode(debugLabel: 'Photo surface');
  final _backFocus = FocusNode(debugLabel: 'Photo back');
  final _transform = TransformationController();
  var _zoomed = false;

  /// True while a pinch has the photo enlarged. The PageView must not take
  /// horizontal drags then, or panning a zoomed photo flips to the next one.
  var _pinchZoomed = false;

  /// Bumped per photo on "Повторить": a new image key forces a fresh load,
  /// since the same URL would otherwise keep showing the cached error.
  final _imageAttempts = <String, int>{};
  Size _viewerSize = Size.zero;

  List<PhotoItem> get _photos => widget.controller?.items ?? widget.photos;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onPhotosUpdated);
    final items = _photos;
    _index = items.isEmpty ? 0 : widget.initialIndex.clamp(0, items.length - 1);
    _pageController = PageController(initialPage: _index);
    _transform.addListener(_onTransformChanged);
    _prefetch(_index);
  }

  void _onPhotosUpdated() {
    if (mounted) setState(() {});
  }

  void _onTransformChanged() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _pinchZoomed && mounted) {
      setState(() => _pinchZoomed = zoomed);
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onPhotosUpdated);
    _pageController.dispose();
    _surfaceFocus.dispose();
    _backFocus.dispose();
    _transform
      ..removeListener(_onTransformChanged)
      ..dispose();
    super.dispose();
  }

  Future<PhotoItem> _detailsFor(PhotoItem photo) {
    return _details.putIfAbsent(
      photo.id,
      () => widget.client.fetchPhotoDetails(photo),
    );
  }

  void _precachePhoto(String imageUrl) {
    if (!mounted || imageUrl.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        precacheImage(
          CachedNetworkImageProvider(imageUrl, headers: VideoCard.imageHeaders),
          context,
        ).catchError((Object _) {}),
      );
    });
  }

  void _prefetch(int index) {
    final photos = _photos;
    for (final candidate in [index, index + 1]) {
      if (candidate >= 0 && candidate < photos.length) {
        unawaited(
          _detailsFor(photos[candidate]).then<void>((resolved) {
            _precachePhoto(resolved.imageUrl);
          }, onError: (Object _, StackTrace _) {}),
        );
      }
    }
    if (widget.controller != null && index >= photos.length - 4) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(widget.controller!.load(automatic: true));
      });
    }
    if (_details.length > _detailsCacheLimit) {
      final keep = <String>{
        for (var offset = -4; offset <= 6; offset++)
          if (index + offset >= 0 && index + offset < photos.length)
            photos[index + offset].id,
      };
      _details.removeWhere((id, _) => !keep.contains(id));
    }
  }

  Future<void> _share() {
    final photo = _photos[_index];
    return SharePlus.instance.share(
      ShareParams(text: '${photo.title}\n${photo.pageUrl}'),
    );
  }

  void _movePhoto(int delta) {
    final next = _index + delta;
    if (next >= 0 && next < _photos.length) {
      _pageController.jumpToPage(next);
    }
  }

  void _toggleZoom() {
    setState(() {
      _zoomed = !_zoomed;
      _transform.value = _zoomed
          ? (Matrix4.identity()
              ..translateByDouble(
                -_viewerSize.width / 2,
                -_viewerSize.height / 2,
                0,
                1,
              )
              ..scaleByDouble(2, 2, 1, 1))
          : Matrix4.identity();
    });
  }

  KeyEventResult _onPhotoKey(FocusNode node, KeyEvent event) {
    if (!TvMode.of(context) || !node.hasPrimaryFocus || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.gameButtonA) {
      if (event is KeyDownEvent) _toggleZoom();
      return KeyEventResult.handled;
    }
    if (_zoomed) {
      final (dx, dy) = switch (key) {
        LogicalKeyboardKey.arrowLeft => (60.0, 0.0),
        LogicalKeyboardKey.arrowRight => (-60.0, 0.0),
        LogicalKeyboardKey.arrowUp => (0.0, 60.0),
        LogicalKeyboardKey.arrowDown => (0.0, -60.0),
        _ => (0.0, 0.0),
      };
      if (dx != 0 || dy != 0) {
        final matrix = _transform.value.clone();
        matrix.setTranslationRaw(
          (matrix.storage[12] + dx).clamp(-_viewerSize.width, 0),
          (matrix.storage[13] + dy).clamp(-_viewerSize.height, 0),
          0,
        );
        _transform.value = matrix;
        return KeyEventResult.handled;
      }
    } else {
      if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowRight) {
        _movePhoto(key == LogicalKeyboardKey.arrowLeft ? -1 : 1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp) {
        _backFocus.requestFocus();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  Future<void> _retryPhoto(PhotoItem photo, [String? imageUrl]) async {
    final url = imageUrl ?? photo.imageUrl;
    if (url.isNotEmpty) await CachedNetworkImage.evictFromCache(url);
    if (!mounted) return;
    setState(() {
      _details.remove(photo.id);
      _imageAttempts[photo.id] = (_imageAttempts[photo.id] ?? 0) + 1;
    });
    _prefetch(_index);
  }

  @override
  Widget build(BuildContext context) {
    final photos = _photos;
    if (photos.isEmpty) {
      return TvOverscan(
        child: Scaffold(
          appBar: AppBar(title: const Text('Фото')),
          body: const EmptyPanel(
            icon: Icons.photo_library_outlined,
            title: 'Фото не найдены',
            subtitle: 'В альбоме нет доступных фотографий.',
          ),
        ),
      );
    }
    return TvOverscan(
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          title: Text('${_index + 1} / ${photos.length}'),
          leading: TvFocusFrame(
            child: IconButton(
              focusNode: _backFocus,
              tooltip: 'Назад',
              onPressed: () => Navigator.maybePop(context),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ),
          actions: [
            if (TvMode.of(context)) ...[
              TvFocusFrame(
                child: IconButton(
                  tooltip: 'Предыдущее фото',
                  onPressed: () => _movePhoto(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
              ),
              TvFocusFrame(
                child: IconButton(
                  tooltip: 'Следующее фото',
                  onPressed: () => _movePhoto(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ),
              TvFocusFrame(
                child: IconButton(
                  tooltip: _zoomed ? 'Обычный масштаб' : 'Увеличить фото',
                  onPressed: _toggleZoom,
                  icon: Icon(
                    _zoomed ? Icons.zoom_out_rounded : Icons.zoom_in_rounded,
                  ),
                ),
              ),
            ],
            if (!TvMode.of(context))
              IconButton(
                tooltip: 'Поделиться',
                onPressed: () => unawaited(_share()),
                icon: const Icon(Icons.share_outlined),
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: Focus(
          focusNode: _surfaceFocus,
          autofocus: TvMode.of(context),
          canRequestFocus: TvMode.of(context),
          onKeyEvent: _onPhotoKey,
          child: LayoutBuilder(
            builder: (context, constraints) {
              _viewerSize = constraints.biggest;
              return PageView.builder(
                controller: _pageController,
                physics: _zoomed || _pinchZoomed
                    ? const NeverScrollableScrollPhysics()
                    : null,
                itemCount: photos.length,
                onPageChanged: (index) {
                  setState(() {
                    _index = index;
                    _zoomed = false;
                    _transform.value = Matrix4.identity();
                  });
                  _prefetch(index);
                },
                itemBuilder: (context, index) {
                  final photo = photos[index];
                  return FutureBuilder<PhotoItem>(
                    future: _detailsFor(photo),
                    builder: (context, snapshot) {
                      final resolved = snapshot.data ?? photo;
                      if (snapshot.hasError && resolved.imageUrl.isEmpty) {
                        return RetryPanel(
                          message: 'Фото недоступно.',
                          onRetry: () => unawaited(_retryPhoto(photo)),
                        );
                      }
                      if (resolved.imageUrl.isEmpty &&
                          snapshot.connectionState == ConnectionState.done) {
                        return RetryPanel(
                          message: 'Фото недоступно.',
                          onRetry: () => unawaited(_retryPhoto(photo)),
                        );
                      }
                      if (resolved.imageUrl.isEmpty) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      return InteractiveViewer(
                        transformationController: index == _index
                            ? _transform
                            : null,
                        minScale: 1,
                        maxScale: 5,
                        child: Center(
                          child: CachedNetworkImage(
                            key: ValueKey(
                              '${resolved.imageUrl}#${_imageAttempts[photo.id] ?? 0}',
                            ),
                            imageUrl: resolved.imageUrl,
                            httpHeaders: VideoCard.imageHeaders,
                            fit: BoxFit.contain,
                            placeholder: (_, _) => const Center(
                              child: CircularProgressIndicator(),
                            ),
                            errorWidget: (_, _, _) => RetryPanel(
                              message: 'Не удалось загрузить изображение.',
                              onRetry: () => unawaited(
                                _retryPhoto(photo, resolved.imageUrl),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
