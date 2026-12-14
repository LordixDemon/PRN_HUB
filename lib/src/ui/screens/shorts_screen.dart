import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_theme.dart';
import '../../core/tv_mode.dart';
import '../../data/local_library.dart';
import '../../data/models.dart';
import '../../data/parsers/media_definition_parser.dart';
import '../../data/pornhub_client.dart';
import '../controllers/paged_items_controller.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../widgets/native_video_player.dart';
import '../widgets/native_video_player_utils.dart';
import '../widgets/tv_focus.dart';
import 'creator_screen.dart';
import 'tag_screen.dart';

class ShortsScreen extends StatefulWidget {
  const ShortsScreen({
    required this.client,
    required this.library,
    required this.active,
    this.playerFocusNode,
    super.key,
  });

  final PornhubClient client;
  final LocalLibrary library;
  final bool active;
  final FocusNode? playerFocusNode;

  @override
  State<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends State<ShortsScreen>
    with AutomaticKeepAliveClientMixin {
  final _pageController = PageController();
  late final PagedItemsController<VideoSummary> _pagination;
  final _details = <String, Future<VideoDetails>>{};
  var _currentIndex = 0;
  var _focusPlayerOnChange = false;
  var _routeCovered = false;
  var _lastItemCount = 0;

  List<VideoSummary> get _videos => _pagination.items;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _pagination = PagedItemsController<VideoSummary>(
      (page) => widget.client.fetchShorts(page: page),
      idOf: (video) => video.id,
      maxConsecutiveDuplicatePages: 2,
    )..addListener(_onFeedChanged);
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
    _pagination
      ..removeListener(_onFeedChanged)
      ..dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _onFeedChanged() {
    if (!mounted) return;
    final count = _videos.length;
    if (count > 0 && _lastItemCount == 0) {
      _prefetchAround(_currentIndex);
      if (widget.active) {
        unawaited(widget.library.recordOpened(_videos[_currentIndex]));
      }
    }
    _lastItemCount = count;
    setState(() {});
  }

  void _moveShort(int delta) {
    _focusPlayerOnChange =
        widget.playerFocusNode?.hasFocus == true ||
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<NativeVideoPlayer>() !=
            null;
    final next = _currentIndex + delta;
    if (next >= 0 && next < _videos.length && _pageController.hasClients) {
      _pageController.jumpToPage(next);
    } else if (next >= _videos.length) {
      unawaited(() async {
        await _load();
        if (mounted && next < _videos.length && _pageController.hasClients) {
          _pageController.jumpToPage(next);
        }
      }());
    }
  }

  Future<void> _load({bool reset = false, bool automatic = false}) async {
    if (reset) {
      _details.clear();
      _currentIndex = 0;
      _lastItemCount = 0;
    }
    await _pagination.load(reset: reset, automatic: automatic);
  }

  Future<VideoDetails> _detailsFor(VideoSummary video, {bool force = false}) {
    if (force) {
      _details.remove(video.id);
      widget.client.evictShortDetailsCache(video.id);
    }
    return _details.putIfAbsent(
      video.id,
      () => widget.client.fetchShortDetails(video),
    );
  }

  Future<List<VideoStream>> _refreshStreams(
    VideoSummary video,
    VideoDetails? current,
  ) async {
    if (current != null && current.remoteMediaUrls.isNotEmpty) {
      final remote = await widget.client.resolveRemoteMediaStreams(current);
      if (remote.isNotEmpty) {
        return MediaDefinitionParser.deduplicateAndSort([
          ...current.streams,
          ...remote,
        ]);
      }
    }
    final details = await _detailsFor(video, force: true);
    if (details.remoteMediaUrls.isNotEmpty) {
      final remote = await widget.client.resolveRemoteMediaStreams(details);
      if (remote.isNotEmpty) {
        return MediaDefinitionParser.deduplicateAndSort([
          ...details.streams,
          ...remote,
        ]);
      }
    }
    return details.streams;
  }

  void _prefetchAround(int index) {
    for (final candidate in [index, index + 1]) {
      if (candidate >= 0 && candidate < _videos.length) {
        unawaited(
          _detailsFor(_videos[candidate]).then<void>((details) {
            // Warm the vertical poster, so the next Short shows it the moment
            // it is swiped into view, already framed like the video.
            if (!mounted || details.posterUrl.isEmpty) return;
            unawaited(
              precacheImage(
                CachedNetworkImageProvider(
                  details.posterUrl,
                  headers: VideoCard.imageHeaders,
                ),
                context,
              ).catchError((Object _) {}),
            );
          }, onError: (Object _, StackTrace _) {}),
        );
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
    if (_focusPlayerOnChange) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.active && !_routeCovered) {
          widget.playerFocusNode?.requestFocus();
        }
      });
    }
    _prefetchAround(index);
    if (widget.active) unawaited(widget.library.recordOpened(_videos[index]));
    if (index >= _videos.length - 3) unawaited(_load(automatic: true));
  }

  Future<void> _openCreator(CreatorSummary creator) async {
    if (!creator.canOpen) return;
    final navigator = Navigator.of(context);
    setState(() => _routeCovered = true);
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => CreatorScreen(
          creator: creator,
          client: widget.client,
          library: widget.library,
          onOpenVideo: _openVideo,
        ),
      ),
    );
    if (!mounted) return;
    _uncoverRoute();
  }

  Future<void> _openTag(String tag) async {
    final navigator = Navigator.of(context);
    setState(() => _routeCovered = true);
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => TagScreen(
          initialTags: [tag],
          client: widget.client,
          library: widget.library,
          onOpenVideo: _openVideo,
        ),
      ),
    );
    if (!mounted) return;
    _uncoverRoute();
  }

  void _uncoverRoute() {
    if (!mounted) return;
    setState(() {
      _routeCovered = false;
      _focusPlayerOnChange = TvMode.of(context) && widget.active;
    });
    if (_focusPlayerOnChange) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.active && !_routeCovered) {
          widget.playerFocusNode?.requestFocus();
        }
      });
    }
  }

  void _openVideo(BuildContext pageContext, VideoSummary video) =>
      openVideoScreen(pageContext, widget.client, widget.library, video);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final videos = _videos;
    final loading = _pagination.loading;
    final error = _pagination.error;
    final errorMessage = error == null
        ? null
        : userErrorMessage(error, fallback: 'Не удалось загрузить Shorts.');

    if (videos.isEmpty && loading) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (videos.isEmpty && errorMessage != null) {
      return RetryPanel(
        message: errorMessage,
        onRetry: () => unawaited(_load(reset: true)),
      );
    }
    if (videos.isEmpty) {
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
            itemCount: videos.length,
            onPageChanged: _onPageChanged,
            itemBuilder: (context, index) {
              final video = videos[index];
              return ExcludeFocus(
                excluding: index != _currentIndex,
                child: _ShortPage(
                  key: ValueKey(video.id),
                  video: video,
                  details: _detailsFor(video),
                  active:
                      widget.active && !_routeCovered && index == _currentIndex,
                  library: widget.library,
                  client: widget.client,
                  onRefreshStreams: (current) =>
                      _refreshStreams(video, current),
                  onRetryDetails: () => setState(() {
                    _details.remove(video.id);
                    widget.client.evictShortDetailsCache(video.id);
                  }),
                  onOpenCreator: (creator) => unawaited(_openCreator(creator)),
                  onOpenTag: (tag) => unawaited(_openTag(tag)),
                  onNavigate: _moveShort,
                  focusPlayer: _focusPlayerOnChange,
                  playerFocusNode: widget.playerFocusNode,
                ),
              );
            },
          ),
          if (loading)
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
          if (errorMessage != null && videos.isNotEmpty)
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Material(
                color: AppColors.graphite,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  dense: true,
                  title: Text(errorMessage, maxLines: 2),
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

/// What a Short shows before it plays: the same vertical poster, in the
/// same box, that the player will show until its first frame. The card
/// thumbnail is a 320×180 letterboxed still, so contained it was a small
/// band in the middle of the screen right before the video filled it.
class _ShortPoster extends StatelessWidget {
  const _ShortPoster({required this.video, required this.detail});

  final VideoSummary video;
  final VideoDetails? detail;

  @override
  Widget build(BuildContext context) {
    final details = detail;
    final aspect = details == null || details.streams.isEmpty
        ? 9 / 16
        : selectDefaultVideoStream(details.streams).aspectRatio;
    final poster = details != null && details.posterUrl.isNotEmpty
        ? details.posterUrl
        : video.thumbnailUrl;
    return Center(
      child: AspectRatio(
        aspectRatio: aspect > 0 ? aspect : 9 / 16,
        // Cover crops a letterboxed thumbnail down to the picture itself.
        child: CachedNetworkImage(
          imageUrl: poster,
          httpHeaders: VideoCard.imageHeaders,
          fit: BoxFit.cover,
          fadeInDuration: Duration.zero,
          errorWidget: (_, _, _) => const SizedBox.shrink(),
        ),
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
    required this.onRefreshStreams,
    required this.onRetryDetails,
    required this.onOpenCreator,
    required this.onOpenTag,
    required this.onNavigate,
    required this.focusPlayer,
    this.playerFocusNode,
    super.key,
  });

  final VideoSummary video;
  final Future<VideoDetails> details;
  final bool active;
  final LocalLibrary library;
  final PornhubClient client;
  final Future<List<VideoStream>> Function(VideoDetails? current)
  onRefreshStreams;
  final VoidCallback onRetryDetails;
  final ValueChanged<CreatorSummary> onOpenCreator;
  final ValueChanged<String> onOpenTag;
  final ValueChanged<int> onNavigate;
  final bool focusPlayer;
  final FocusNode? playerFocusNode;

  Future<void> _share() => SharePlus.instance.share(
    ShareParams(text: '${video.title}\n${video.pageUrl}', subject: video.title),
  );

  List<String> _mergedTags(VideoDetails? detail) {
    final seen = <String>{};
    final tags = <String>[];
    for (final source in [detail?.tags ?? const <String>[], video.tags]) {
      for (final raw in source) {
        final tag = raw.trim();
        if (tag.isNotEmpty && seen.add(tag.toLowerCase())) {
          tags.add(tag);
        }
      }
    }
    return tags;
  }

  Future<void> _showActions(
    BuildContext context,
    CreatorSummary? creator,
    List<String> tags,
    Future<void> Function()? quality,
    Future<void> Function()? speed,
  ) async {
    final route = DialogRoute<Future<void> Function()>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Действия с Shorts'),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TvFocusFrame(
                child: ListTile(
                  autofocus: true,
                  leading: const Icon(Icons.bookmark_outline_rounded),
                  title: Text(
                    library.isFavorite(video.id)
                        ? 'Убрать из сохранённых'
                        : 'Сохранить',
                  ),
                  onTap: () => Navigator.pop(
                    dialogContext,
                    () => library.toggleFavorite(video),
                  ),
                ),
              ),
              if (quality != null)
                TvFocusFrame(
                  child: ListTile(
                    leading: const Icon(Icons.high_quality_outlined),
                    title: const Text('Качество видео'),
                    onTap: () => Navigator.pop(dialogContext, quality),
                  ),
                ),
              if (speed != null)
                TvFocusFrame(
                  child: ListTile(
                    leading: const Icon(Icons.speed_rounded),
                    title: const Text('Скорость'),
                    onTap: () => Navigator.pop(dialogContext, speed),
                  ),
                ),
              if (creator?.canOpen == true)
                TvFocusFrame(
                  child: ListTile(
                    leading: const Icon(Icons.person_outline_rounded),
                    title: Text(creator!.name),
                    onTap: () => Navigator.pop(dialogContext, () async {
                      onOpenCreator(creator);
                    }),
                  ),
                ),
              for (final tag in tags)
                TvFocusFrame(
                  child: ListTile(
                    leading: const Icon(Icons.tag_rounded),
                    title: Text(tag),
                    onTap: () => Navigator.pop(dialogContext, () async {
                      onOpenTag(tag);
                    }),
                  ),
                ),
              TvFocusFrame(
                child: ListTile(
                  leading: const Icon(Icons.refresh_rounded),
                  title: const Text('Обновить видео'),
                  onTap: () => Navigator.pop(dialogContext, () async {
                    onRetryDetails();
                  }),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
    final action = await Navigator.of(context).push(route);
    await route.completed;
    if (context.mounted && action != null) await action();
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvMode.of(context);
    return FutureBuilder<VideoDetails>(
      future: details,
      builder: (context, snapshot) {
        final detail = snapshot.data;
        final unavailable =
            snapshot.hasError || (detail != null && detail.streams.isEmpty);
        final creator = detail?.creator ?? video.creator;
        final tags = _mergedTags(detail);
        final refererUrl = detail != null && detail.summary.pageUrl.isNotEmpty
            ? detail.summary.pageUrl
            : 'https://rt.pornhub.com/shorties/${video.id}';
        final meta = Positioned(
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
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: InkWell(
                        onTap: creator.canOpen
                            ? () => onOpenCreator(creator)
                            : null,
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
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
                              if (creator.verified) ...[
                                const SizedBox(width: 3),
                                const Icon(
                                  Icons.verified_rounded,
                                  size: 13,
                                  color: AppColors.orange,
                                  semanticLabel: 'проверенный автор',
                                ),
                              ],
                            ],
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
              if (tags.isNotEmpty) ...[
                const SizedBox(height: 2),
                SizedBox(
                  height: 26,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final tag in tags.take(3)) ...[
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
        );
        final actions = Positioned(
          right: 8,
          bottom: 18,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListenableBuilder(
                listenable: library.favoritesListenable,
                builder: (context, _) {
                  final saved = library.isFavorite(video.id);
                  return _ShortAction(
                    tooltip: saved ? 'Убрать из сохранённых' : 'Сохранить',
                    icon: saved
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_outline_rounded,
                    selected: saved,
                    onPressed: () => unawaited(library.toggleFavorite(video)),
                  );
                },
              ),
              if (!tv) ...[
                const SizedBox(height: 6),
                _ShortAction(
                  tooltip: 'Поделиться',
                  icon: Icons.share_outlined,
                  onPressed: () => unawaited(_share()),
                ),
              ],
            ],
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            if (active && detail != null && !unavailable)
              NativeVideoPlayer(
                streams: detail.streams,
                posterUrl: detail.posterUrl,
                headers: client.playerHeaders(refererUrl),
                headersProvider: () => client.playerHeaders(refererUrl),
                initialPosition: Duration(
                  seconds: library.positionFor(video.id),
                ),
                onPositionChanged: (position) => unawaited(
                  library.savePosition(video.id, position.inSeconds),
                ),
                onFullscreenChanged: (_, _) {},
                onRefreshStreams: () => onRefreshStreams(detail),
                fill: true,
                interactionMode: VideoInteractionMode.shorts,
                onVerticalNavigation: onNavigate,
                onOpenActions: (quality, speed) =>
                    _showActions(context, creator, tags, quality, speed),
                autofocus: focusPlayer || playerFocusNode?.hasFocus == true,
                focusNode: playerFocusNode,
              )
            else
              Focus(
                focusNode: active && tv ? playerFocusNode : null,
                canRequestFocus: active && tv,
                autofocus: active && tv && focusPlayer,
                onKeyEvent: (_, event) {
                  if (!tv || event is KeyUpEvent) return KeyEventResult.ignored;
                  final key = event.logicalKey;
                  if (key == LogicalKeyboardKey.arrowUp ||
                      key == LogicalKeyboardKey.arrowDown) {
                    if (event is KeyDownEvent) {
                      onNavigate(key == LogicalKeyboardKey.arrowUp ? -1 : 1);
                    }
                    return KeyEventResult.handled;
                  }
                  if (event is KeyDownEvent &&
                      key == LogicalKeyboardKey.arrowRight) {
                    unawaited(_showActions(context, creator, tags, null, null));
                    return KeyEventResult.handled;
                  }
                  if (unavailable &&
                      event is KeyDownEvent &&
                      key == LogicalKeyboardKey.select) {
                    onRetryDetails();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: ColoredBox(
                  color: Colors.black,
                  child: _ShortPoster(video: video, detail: detail),
                ),
              ),
            if (active &&
                detail == null &&
                snapshot.connectionState != ConnectionState.done)
              const Center(child: CircularProgressIndicator()),
            if (unavailable)
              Center(
                child: tv
                    ? const Padding(
                        padding: EdgeInsets.all(28),
                        child: Text(
                          'Не удалось запустить этот Shorts. Нажмите OK, чтобы повторить, или ↓ для следующего.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : RetryPanel(
                        message: 'Не удалось запустить этот Shorts.',
                        onRetry: onRetryDetails,
                      ),
              ),
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.transparent,
                      Color(0xB3000000),
                    ],
                    stops: [0, 0.7, 1],
                  ),
                ),
              ),
            ),
            if (tv)
              // On a plate: over light frames white70 text was unreadable.
              const Positioned(
                top: 16,
                right: 16,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(0xB3000000),
                      borderRadius: BorderRadius.all(Radius.circular(10)),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        '↑ ↓  Видео   ·   OK  Пауза   ·   →  Действия',
                        style: TextStyle(color: AppColors.mist, fontSize: 14),
                      ),
                    ),
                  ),
                ),
              ),
            // TV actions are available through the remote menu on →.
            if (tv) ExcludeFocus(child: meta) else meta,
            if (tv) ExcludeFocus(child: actions) else actions,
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
