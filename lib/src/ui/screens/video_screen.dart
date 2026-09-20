import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_theme.dart';
import '../../core/picture_in_picture.dart';
import '../../data/local_library.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import '../widgets/common.dart';
import '../widgets/native_video_player.dart';
import 'creator_screen.dart';
import 'tag_screen.dart';

class VideoScreen extends StatefulWidget {
  const VideoScreen({
    required this.summary,
    required this.client,
    required this.library,
    super.key,
  });

  final VideoSummary summary;
  final PornhubClient client;
  final LocalLibrary library;

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  final _scrollController = ScrollController();
  VideoDetails? _details;
  VideoSummary? _refreshedSummary;
  List<VideoSummary> _related = const [];
  String? _error;
  var _loading = true;
  var _fullscreen = false;
  late final PictureInPictureState _pictureInPictureState;
  var _pictureInPicture = false;

  @override
  void initState() {
    super.initState();
    _pictureInPictureState = PictureInPictureState.instance;
    _pictureInPicture = _pictureInPictureState.videoOnly;
    _pictureInPictureState.addListener(_onPictureInPictureChanged);
    unawaited(widget.library.recordOpened(widget.summary));
    unawaited(_load());
  }

  void _onPictureInPictureChanged() {
    if (!mounted) return;
    final pictureInPicture = _pictureInPictureState.videoOnly;
    if (_pictureInPicture == pictureInPicture) return;
    if (pictureInPicture && _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    setState(() => _pictureInPicture = pictureInPicture);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    unawaited(_refreshSummary());
    try {
      final details = await widget.client.fetchVideoDetails(widget.summary);
      if (!mounted) return;
      setState(() {
        _details = details;
        _loading = false;
      });
      try {
        final related = await widget.client.fetchRelated(widget.summary);
        if (mounted) setState(() => _related = related);
      } catch (_) {
        // Related content is optional and must not prevent playback.
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is PornhubClientException
            ? error.message
            : 'Не удалось открыть ролик.';
      });
    }
  }

  Future<void> _refreshSummary() async {
    try {
      final summary = await widget.client.refreshSummary(widget.summary.id);
      if (mounted) setState(() => _refreshedSummary = summary);
    } catch (_) {
      // Rating metadata is optional and must never prevent playback.
    }
  }

  Future<void> _setFullscreen(bool value, {double aspectRatio = 16 / 9}) async {
    if (_fullscreen == value) return;
    if (value && _scrollController.hasClients) _scrollController.jumpTo(0);
    setState(() => _fullscreen = value);
    if (value) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations(
        aspectRatio < 1
            ? const [DeviceOrientation.portraitUp]
            : const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ],
      );
    } else {
      await _restoreSystemUi();
    }
  }

  Future<void> _restoreSystemUi() async {
    await SystemChrome.setPreferredOrientations(const []);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
    );
  }

  Future<void> _shareVideo() => SharePlus.instance.share(
    ShareParams(
      text: '${widget.summary.title}\n${widget.summary.pageUrl}',
      subject: widget.summary.title,
    ),
  );

  void _openCreator(CreatorSummary creator) {
    if (!creator.canOpen) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CreatorScreen(
          creator: creator,
          client: widget.client,
          library: widget.library,
          onOpenVideo: _openNestedVideo,
        ),
      ),
    );
  }

  void _openTag(String tag) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TagScreen(
          initialTags: [tag],
          client: widget.client,
          library: widget.library,
          onOpenVideo: _openNestedVideo,
        ),
      ),
    );
  }

  void _openNestedVideo(BuildContext pageContext, VideoSummary video) {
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
  void dispose() {
    _pictureInPictureState.removeListener(_onPictureInPictureChanged);
    _scrollController.dispose();
    unawaited(_restoreSystemUi());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    final player = details == null
        ? null
        : NativeVideoPlayer(
            streams: details.streams,
            posterUrl: details.posterUrl,
            headers: widget.client.playerHeaders(widget.summary.pageUrl),
            initialPosition: Duration(
              seconds: widget.library.positionFor(widget.summary.id),
            ),
            onPositionChanged: (position) => unawaited(
              widget.library.savePosition(
                widget.summary.id,
                position.inSeconds,
              ),
            ),
            onFullscreenChanged: (value, aspectRatio) =>
                unawaited(_setFullscreen(value, aspectRatio: aspectRatio)),
            fullscreen: _fullscreen,
            pictureInPicture: _pictureInPicture,
          );
    final videoOnly = (_fullscreen || _pictureInPicture) && player != null;

    return LayoutBuilder(
      builder: (context, constraints) => PopScope<Object?>(
        canPop: !_fullscreen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _fullscreen) unawaited(_setFullscreen(false));
        },
        child: Scaffold(
          backgroundColor: videoOnly ? Colors.black : null,
          body: CustomScrollView(
            controller: _scrollController,
            physics: videoOnly ? const NeverScrollableScrollPhysics() : null,
            slivers: [
              SliverOffstage(
                offstage: videoOnly,
                sliver: SliverAppBar(
                  pinned: true,
                  toolbarHeight: 64,
                  actions: [
                    AnimatedBuilder(
                      animation: widget.library,
                      builder: (context, _) {
                        final saved = widget.library.isFavorite(
                          widget.summary.id,
                        );
                        return IconButton(
                          tooltip: saved
                              ? 'Убрать из сохранённых'
                              : 'Сохранить',
                          onPressed: () => unawaited(
                            widget.library.toggleFavorite(widget.summary),
                          ),
                          icon: Icon(
                            saved
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_outline_rounded,
                            color: saved ? AppColors.orange : null,
                          ),
                        );
                      },
                    ),
                    IconButton(
                      tooltip: 'Поделиться',
                      onPressed: () => unawaited(_shareVideo()),
                      icon: const Icon(Icons.share_outlined),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: videoOnly ? constraints.maxHeight : null,
                  child: player ?? _buildPlayerPlaceholder(),
                ),
              ),
              if (!videoOnly && _error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: RetryPanel(
                    message: _error!,
                    onRetry: () => unawaited(_load()),
                  ),
                )
              else if (!videoOnly) ...[
                SliverToBoxAdapter(child: _buildDetails(details)),
                if (_related.isNotEmpty) ...[
                  VideoGridSliver(
                    videos: _related,
                    onTap: (video) {
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute<void>(
                          builder: (_) => VideoScreen(
                            summary: video,
                            client: widget.client,
                            library: widget.library,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlayerPlaceholder() {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: Colors.black,
            child: widget.summary.thumbnailUrl.isEmpty
                ? const SizedBox.shrink()
                : CachedNetworkImage(
                    imageUrl: widget.summary.thumbnailUrl,
                    httpHeaders: VideoCard.imageHeaders,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                  ),
          ),
          ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
          if (_loading) const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }

  Widget _buildDetails(VideoDetails? details) {
    final metadata = _refreshedSummary ?? widget.summary;
    final creator = details?.creator ?? metadata.creator;
    final rating = metadata.rating > 0
        ? '  ·  ${metadata.rating.toStringAsFixed(0)}% понравилось'
        : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.summary.title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontSize: 18,
              height: 1.25,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${compactViews(metadata.views)} просмотров$rating',
            style: const TextStyle(color: AppColors.smoke),
          ),
          if (creator?.name.isNotEmpty == true) ...[
            const SizedBox(height: 12),
            Semantics(
              button: creator!.canOpen,
              label: creator.canOpen
                  ? 'Открыть страницу автора ${creator.name}'
                  : 'Автор ${creator.name}',
              child: InkWell(
                onTap: creator.canOpen ? () => _openCreator(creator) : null,
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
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
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          creator.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (creator.canOpen)
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.smoke,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (details?.description.isNotEmpty == true) ...[
            const SizedBox(height: 4),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              minTileHeight: 44,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              title: const Text('Описание'),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    details!.description,
                    style: const TextStyle(
                      color: AppColors.smoke,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (metadata.categories.isNotEmpty || metadata.tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final category in metadata.categories.take(6))
                  _MetadataLabel(text: category),
                for (final tag in metadata.tags.take(12))
                  _MetadataLabel(
                    text: tag,
                    isTag: true,
                    onTap: () => _openTag(tag),
                  ),
              ],
            ),
          ],
          const Divider(height: 1),
        ],
      ),
    );
  }
}

class _MetadataLabel extends StatelessWidget {
  const _MetadataLabel({required this.text, this.isTag = false, this.onTap});

  final String text;
  final bool isTag;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: Material(
        color: isTag
            ? AppColors.graphite.withValues(alpha: 0.62)
            : AppColors.raised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: isTag
                ? AppColors.line.withValues(alpha: 0.72)
                : AppColors.line,
          ),
        ),
        child: InkWell(
          key: isTag ? ValueKey('video-tag-$text') : null,
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: onTap == null ? 0 : 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              child: Center(
                widthFactor: 1,
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (isTag)
                        const TextSpan(
                          text: '# ',
                          style: TextStyle(color: AppColors.orange),
                        ),
                      TextSpan(text: text),
                    ],
                  ),
                  style: TextStyle(
                    color: isTag ? AppColors.smoke : AppColors.paper,
                    fontSize: 13,
                    height: 1.15,
                    fontWeight: isTag ? FontWeight.w500 : FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (onTap == null) return label;
    return Semantics(button: true, label: 'Открыть тег $text', child: label);
  }
}
