import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_theme.dart';
import '../../data/local_library.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import '../widgets/common.dart';
import '../widgets/native_video_player.dart';
import 'creator_screen.dart';
import 'tag_screen.dart';
import 'video_screen.dart';

class ShortsScreen extends StatefulWidget {
  const ShortsScreen({
    required this.client,
    required this.library,
    required this.active,
    super.key,
  });

  final PornhubClient client;
  final LocalLibrary library;
  final bool active;

  @override
  State<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends State<ShortsScreen>
    with AutomaticKeepAliveClientMixin {
  final _pageController = PageController();
  final _videos = <VideoSummary>[];
  final _details = <String, Future<VideoDetails>>{};
  var _page = 1;
  var _currentIndex = 0;
  var _loading = false;
  var _hasMore = true;
  var _routeCovered = false;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  @override
  void didUpdateWidget(covariant ShortsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active && _videos.isNotEmpty) {
      unawaited(widget.library.recordOpened(_videos[_currentIndex]));
      _prefetchAround(_currentIndex);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading || (!_hasMore && !reset)) return;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _page = 1;
        _hasMore = true;
      }
    });
    try {
      final result = await widget.client.fetchShorts(page: _page);
      if (!mounted) return;
      setState(() {
        if (reset) {
          _videos.clear();
          _details.clear();
          _currentIndex = 0;
        }
        final knownIds = _videos.map((video) => video.id).toSet();
        _videos.addAll(result.where((video) => knownIds.add(video.id)));
        _page++;
        _hasMore = result.isNotEmpty;
        _loading = false;
      });
      if (_videos.isNotEmpty) {
        _prefetchAround(_currentIndex);
        if (widget.active) {
          unawaited(widget.library.recordOpened(_videos[_currentIndex]));
        }
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is PornhubClientException
            ? error.message
            : 'Не удалось загрузить Shorts.';
      });
    }
  }

  Future<VideoDetails> _detailsFor(VideoSummary video) {
    return _details.putIfAbsent(
      video.id,
      () => widget.client.fetchVideoDetails(video),
    );
  }

  void _prefetchAround(int index) {
    for (final candidate in [index, index + 1]) {
      if (candidate >= 0 && candidate < _videos.length) {
        unawaited(_detailsFor(_videos[candidate]));
      }
    }
    if (_details.length > 10) {
      final keep = <String>{
        for (var offset = -2; offset <= 3; offset++)
          if (index + offset >= 0 && index + offset < _videos.length)
            _videos[index + offset].id,
      };
      _details.removeWhere((id, _) => !keep.contains(id));
    }
  }

  void _onPageChanged(int index) {
    setState(() => _currentIndex = index);
    _prefetchAround(index);
    if (widget.active) unawaited(widget.library.recordOpened(_videos[index]));
    if (index >= _videos.length - 3) unawaited(_load());
  }

  Future<void> _openCreator(CreatorSummary creator) async {
    if (!creator.canOpen) return;
    setState(() => _routeCovered = true);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CreatorScreen(
          creator: creator,
          client: widget.client,
          library: widget.library,
          onOpenVideo: _openVideo,
        ),
      ),
    );
    if (mounted) setState(() => _routeCovered = false);
  }

  Future<void> _openTag(String tag) async {
    setState(() => _routeCovered = true);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TagScreen(
          initialTags: [tag],
          client: widget.client,
          library: widget.library,
          onOpenVideo: _openVideo,
        ),
      ),
    );
    if (mounted) setState(() => _routeCovered = false);
  }

  void _openVideo(BuildContext pageContext, VideoSummary video) {
    Navigator.of(pageContext).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoScreen(
          summary: video,
          client: widget.client,
          library: widget.library,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_videos.isEmpty && _loading) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_videos.isEmpty && _error != null) {
      return RetryPanel(
        message: _error!,
        onRetry: () => unawaited(_load(reset: true)),
      );
    }
    if (_videos.isEmpty) {
      return const EmptyPanel(
        icon: Icons.video_collection_outlined,
        title: 'Shorts пока нет',
        subtitle: 'Обновите ленту немного позже.',
      );
    }

    return Material(
      color: Colors.black,
      child: Stack(
        children: [
          PageView.builder(
            controller: _pageController,
            scrollDirection: Axis.vertical,
            itemCount: _videos.length,
            onPageChanged: _onPageChanged,
            itemBuilder: (context, index) {
              final video = _videos[index];
              return _ShortPage(
                key: ValueKey(video.id),
                video: video,
                details: _detailsFor(video),
                active:
                    widget.active && !_routeCovered && index == _currentIndex,
                library: widget.library,
                client: widget.client,
                onOpenCreator: (creator) => unawaited(_openCreator(creator)),
                onOpenTag: (tag) => unawaited(_openTag(tag)),
              );
            },
          ),
          if (_loading)
            const Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          if (_error != null && _videos.isNotEmpty)
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Material(
                color: AppColors.graphite,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  dense: true,
                  title: Text(_error!, maxLines: 2),
                  trailing: TextButton(
                    onPressed: () => unawaited(_load()),
                    child: const Text('Повторить'),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ShortPage extends StatelessWidget {
  const _ShortPage({
    required this.video,
    required this.details,
    required this.active,
    required this.library,
    required this.client,
    required this.onOpenCreator,
    required this.onOpenTag,
    super.key,
  });

  final VideoSummary video;
  final Future<VideoDetails> details;
  final bool active;
  final LocalLibrary library;
  final PornhubClient client;
  final ValueChanged<CreatorSummary> onOpenCreator;
  final ValueChanged<String> onOpenTag;

  Future<void> _share() => SharePlus.instance.share(
    ShareParams(text: '${video.title}\n${video.pageUrl}', subject: video.title),
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<VideoDetails>(
      future: details,
      builder: (context, snapshot) {
        final detail = snapshot.data;
        final creator = detail?.creator ?? video.creator;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (active && detail != null)
              NativeVideoPlayer(
                streams: detail.streams,
                posterUrl: detail.posterUrl,
                headers: client.playerHeaders(video.pageUrl),
                initialPosition: Duration(
                  seconds: library.positionFor(video.id),
                ),
                onPositionChanged: (position) => unawaited(
                  library.savePosition(video.id, position.inSeconds),
                ),
                onFullscreenChanged: (_, _) {},
                fill: true,
                interactionMode: VideoInteractionMode.shorts,
              )
            else
              ColoredBox(
                color: Colors.black,
                child: CachedNetworkImage(
                  imageUrl: video.thumbnailUrl,
                  httpHeaders: VideoCard.imageHeaders,
                  fit: BoxFit.contain,
                  errorWidget: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            if (active &&
                detail == null &&
                snapshot.connectionState != ConnectionState.done)
              const Center(child: CircularProgressIndicator()),
            if (snapshot.hasError)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Text(
                    'Не удалось запустить этот Shorts.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.7),
                    ],
                    stops: const [0, 0.7, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 68,
              bottom: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (creator != null && creator.name.isNotEmpty) ...[
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 120),
                          child: InkWell(
                            onTap: creator.canOpen
                                ? () => onOpenCreator(creator)
                                : null,
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                creator.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  height: 1.1,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Text(
                          '  ·  ',
                          style: TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                      ],
                      Expanded(
                        child: Text(
                          video.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            height: 1.1,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (video.tags.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    SizedBox(
                      height: 26,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final tag in video.tags.take(3)) ...[
                              Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  key: ValueKey('short-tag-$tag'),
                                  onTap: () => onOpenTag(tag),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      '#$tag',
                                      maxLines: 1,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12.5,
                                        height: 1.1,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 3),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Positioned(
              right: 8,
              bottom: 18,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: library,
                    builder: (context, _) {
                      final saved = library.isFavorite(video.id);
                      return _ShortAction(
                        tooltip: saved ? 'Убрать из сохранённых' : 'Сохранить',
                        icon: saved
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_outline_rounded,
                        selected: saved,
                        onPressed: () =>
                            unawaited(library.toggleFavorite(video)),
                      );
                    },
                  ),
                  const SizedBox(height: 6),
                  _ShortAction(
                    tooltip: 'Поделиться',
                    icon: Icons.share_outlined,
                    onPressed: () => unawaited(_share()),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ShortAction extends StatelessWidget {
  const _ShortAction({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.selected = false,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return IconButton.filledTonal(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size(44, 44),
        maximumSize: const Size(44, 44),
        backgroundColor: Colors.black54,
        foregroundColor: selected ? AppColors.orange : Colors.white,
      ),
      icon: Icon(icon),
    );
  }
}
