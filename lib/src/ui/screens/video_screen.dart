import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_theme.dart';
import '../../core/picture_in_picture.dart';
import '../../core/tv_mode.dart';
import '../../data/local_library.dart';
import '../../data/models.dart';
import '../../data/parsers/media_definition_parser.dart';
import '../../data/pornhub_client.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../widgets/native_video_player.dart';
import '../widgets/tv_focus.dart';
import 'creator_screen.dart';
import 'tag_screen.dart';

class VideoScreen extends StatefulWidget {
  const VideoScreen({
    required this.summary,
    required this.client,
    required this.library,
    this.preferShortDetails = false,
    super.key,
  });

  final VideoSummary summary;
  final PornhubClient client;
  final LocalLibrary library;
  final bool preferShortDetails;

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  final _scrollController = ScrollController();
  final _playerKey = GlobalKey(debugLabel: 'video-player');
  final _playerFocus = FocusNode(debugLabel: 'Video surface');
  final _relatedFocus = FocusNode(debugLabel: 'First related video');
  final _relatedBackFocus = FocusNode(debugLabel: 'Return to video');
  final _relatedHeadingKey = GlobalKey(debugLabel: 'related-heading');
  final _detailsKey = GlobalKey(debugLabel: 'video-details');

  /// Parent of the creator, category and tag controls, so remote focus can
  /// land on the first of them when the details are opened.
  final _detailsFocus = FocusNode(
    debugLabel: 'Video details',
    canRequestFocus: false,
    skipTraversal: true,
  );
  VideoDetails? _details;
  VideoSummary? _refreshedSummary;
  List<VideoSummary> _related = const [];
  var _relatedLoading = true;
  String? _relatedError;
  String? _error;
  var _loading = true;
  var _loadGeneration = 0;
  var _fullscreen = false;
  late final PictureInPictureState _pictureInPictureState;
  var _pictureInPicture = false;
  var _tv = false;
  var _displayModeInitialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tv = TvMode.of(context);
    if (!_displayModeInitialized) {
      _displayModeInitialized = true;
      _fullscreen = _tv;
    }
  }

  @override
  void initState() {
    super.initState();
    _pictureInPictureState = PictureInPictureState.instance;
    _pictureInPicture = _pictureInPictureState.videoOnly;
    _pictureInPictureState.addListener(_onPictureInPictureChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.library.recordOpened(widget.summary));
    });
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
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    unawaited(_refreshSummary(generation));
    try {
      final useShortEndpoint =
          widget.preferShortDetails ||
          widget.summary.pageUrl.contains('/shorties/');
      final details = useShortEndpoint
          ? await widget.client.fetchShortDetails(widget.summary)
          : await widget.client.fetchVideoDetails(widget.summary);
      if (details.streams.isEmpty) {
        throw const PornhubClientException(
          'Видеопотоки не найдены. Повторите загрузку.',
        );
      }
      if (!mounted || generation != _loadGeneration) return;
      final htmlRelated = details.relatedVideos
          .where((video) => video.id != widget.summary.id)
          .toList(growable: false);
      setState(() {
        _details = details;
        _loading = false;
        if (htmlRelated.isNotEmpty) {
          _related = htmlRelated;
          _relatedLoading = false;
          _relatedError = null;
        }
      });
      _focusFullscreenPlayer();
      if (htmlRelated.isEmpty) {
        unawaited(_loadRelated(generation));
      }
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = userErrorMessage(error, fallback: 'Не удалось открыть ролик.');
      });
    }
  }

  Future<void> _loadRelated([int? generation]) async {
    final activeGeneration = generation ?? _loadGeneration;
    if (!_relatedLoading) {
      setState(() {
        _relatedLoading = true;
        _relatedError = null;
      });
    }
    try {
      final seed = _refreshedSummary ?? _details?.summary ?? widget.summary;
      final related = await widget.client.fetchRelated(seed);
      if (!mounted || activeGeneration != _loadGeneration) return;
      setState(() {
        _related = related
            .where((video) => video.id != widget.summary.id)
            .toList(growable: false);
        _relatedLoading = false;
        _relatedError = null;
      });
    } catch (_) {
      if (!mounted || activeGeneration != _loadGeneration) return;
      setState(() {
        _relatedLoading = false;
        _relatedError = 'Не удалось загрузить похожие видео.';
      });
    }
  }

  Future<List<VideoStream>> _refreshStreams() async {
    final current = _details;
    if (current != null && current.remoteMediaUrls.isNotEmpty) {
      final remote = await widget.client.resolveRemoteMediaStreams(current);
      if (remote.isNotEmpty) {
        final merged = MediaDefinitionParser.deduplicateAndSort([
          ...current.streams,
          ...remote,
        ]);
        if (mounted) {
          setState(() => _details = current.copyWith(streams: merged));
        }
        return merged;
      }
    }
    final refreshed = await widget.client.refreshVideoDetailsWithFallback(
      widget.summary,
    );
    if (mounted) {
      setState(() => _details = refreshed);
    }
    return refreshed.streams;
  }

  void _browseRelated() {
    unawaited(_setFullscreen(false));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final heading = _relatedHeadingKey.currentContext;
      if (heading != null) {
        unawaited(Scrollable.ensureVisible(heading));
      }
      // The lazy grid attaches its first card after the scroll has laid out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _fullscreen ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        if (_relatedFocus.context != null) {
          _relatedFocus.requestFocus();
        } else {
          _relatedBackFocus.requestFocus();
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// TV: "О видео" leaves fullscreen and brings the title, creator, categories
  /// and tags into view. They sit below the related grid, out of reach of
  /// the remote unless focus is taken there.
  void _showDetails() {
    unawaited(_setFullscreen(false));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final details = _detailsKey.currentContext;
      if (details != null) {
        unawaited(Scrollable.ensureVisible(details, alignment: 0.1));
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _fullscreen ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        final target = _detailsFocus.traversalDescendants
            .where((node) => node.canRequestFocus && !node.skipTraversal)
            .firstOrNull;
        (target ?? _relatedBackFocus).requestFocus();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _returnToPlayer() {
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    unawaited(_setFullscreen(true));
  }

  void _openRelatedVideo(VideoSummary video) => openVideoScreen(
    context,
    widget.client,
    widget.library,
    video,
    replace: true,
  );

  Future<void> _refreshSummary(int generation) async {
    try {
      final summary = await widget.client.refreshSummary(widget.summary.id);
      if (mounted && generation == _loadGeneration) {
        setState(() => _refreshedSummary = summary);
      }
    } catch (_) {
      // Rating metadata is optional and must never prevent playback.
    }
  }

  /// Bumped on every system UI change, so a slow fullscreen request that
  /// resolves after exit or dispose cannot lock the app in landscape.
  var _systemUiRequest = 0;

  Future<void> _setFullscreen(bool value, {double aspectRatio = 16 / 9}) async {
    if (_fullscreen == value) return;
    final request = ++_systemUiRequest;
    if (value && _scrollController.hasClients) _scrollController.jumpTo(0);
    setState(() => _fullscreen = value);
    if (value) _focusFullscreenPlayer();
    if (value) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      if (!mounted || request != _systemUiRequest || !_fullscreen) return;
      if (!_tv) {
        await SystemChrome.setPreferredOrientations(
          aspectRatio < 1
              ? const [DeviceOrientation.portraitUp]
              : const [
                  DeviceOrientation.landscapeLeft,
                  DeviceOrientation.landscapeRight,
                ],
        );
      }
    } else {
      await _restoreSystemUi();
    }
  }

  void _focusFullscreenPlayer() {
    if (!_tv || !_fullscreen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _fullscreen && ModalRoute.of(context)?.isCurrent == true) {
        _playerFocus.requestFocus();
      }
    });
  }

  Future<void> _restoreSystemUi() async {
    _systemUiRequest++;
    if (_tv) return;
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

  Future<void> _shareVideo() {
    final title = _resolvedTitle;
    return SharePlus.instance.share(
      ShareParams(text: '$title\n${widget.summary.pageUrl}', subject: title),
    );
  }

  String get _resolvedTitle {
    final refreshed = _refreshedSummary?.title.trim() ?? '';
    if (refreshed.isNotEmpty) return refreshed;
    final parsed = _details?.summary.title.trim() ?? '';
    if (parsed.isNotEmpty) return parsed;
    return widget.summary.title;
  }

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
    _openFilters(tags: [tag]);
  }

  void _openFilters({List<String> tags = const [], String? category}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TagScreen(
          initialTags: tags,
          initialCategory: category,
          client: widget.client,
          library: widget.library,
          onOpenVideo: _openNestedVideo,
        ),
      ),
    );
  }

  void _openNestedVideo(BuildContext pageContext, VideoSummary video) =>
      openVideoScreen(pageContext, widget.client, widget.library, video);

  @override
  void dispose() {
    _loadGeneration++;
    _pictureInPictureState.removeListener(_onPictureInPictureChanged);
    _scrollController.dispose();
    _playerFocus.dispose();
    _relatedFocus.dispose();
    _relatedBackFocus.dispose();
    _detailsFocus.dispose();
    unawaited(_restoreSystemUi());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    final refererUrl = details?.summary.pageUrl.isNotEmpty == true
        ? details!.summary.pageUrl
        : widget.summary.pageUrl;
    final player = details == null
        ? null
        : NativeVideoPlayer(
            key: _playerKey,
            focusNode: _playerFocus,
            streams: details.streams,
            posterUrl: details.posterUrl,
            headers: widget.client.playerHeaders(refererUrl),
            headersProvider: () => widget.client.playerHeaders(refererUrl),
            skipIntroDuration: details.hasIntro
                ? shortsIntroSkipDuration
                : Duration.zero,
            initialPosition: Duration(
              seconds: widget.library.positionFor(widget.summary.id),
            ),
            onPositionChanged: (position) => unawaited(
              widget.library.savePosition(
                widget.summary.id,
                position.inSeconds,
              ),
            ),
            onFullscreenChanged: (value, aspectRatio) => _tv && !value
                ? _showDetails()
                : unawaited(_setFullscreen(value, aspectRatio: aspectRatio)),
            onRefreshStreams: _refreshStreams,
            onBrowseRelated: _tv ? _browseRelated : null,
            fullscreen: _fullscreen,
            pictureInPicture: _pictureInPicture,
            favoriteListenable: _tv ? widget.library.favoritesListenable : null,
            isFavorite: _tv
                ? () => widget.library.isFavorite(widget.summary.id)
                : null,
            onFavoritePressed: _tv
                ? () => unawaited(widget.library.toggleFavorite(widget.summary))
                : null,
          );
    final videoOnly =
        (_fullscreen || _pictureInPicture) && (_tv || player != null);

    return LayoutBuilder(
      builder: (context, constraints) => PopScope<Object?>(
        canPop: !_fullscreen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _fullscreen) unawaited(_setFullscreen(false));
        },
        child: Scaffold(
          backgroundColor: videoOnly ? Colors.black : null,
          body: _tv && !_pictureInPicture
              ? player == null
                    ? _buildTvLoading()
                    : _buildTvPage(player, constraints.maxHeight)
              : TvOverscan(
                  child: CustomScrollView(
                    controller: _scrollController,
                    physics: videoOnly
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    slivers: [
                      SliverOffstage(
                        offstage: videoOnly,
                        sliver: SliverAppBar(
                          pinned: true,
                          toolbarHeight: 64,
                          actions: [
                            ListenableBuilder(
                              listenable: widget.library.favoritesListenable,
                              builder: (context, _) {
                                final saved = widget.library.isFavorite(
                                  widget.summary.id,
                                );
                                return IconButton(
                                  tooltip: saved
                                      ? 'Убрать из сохранённых'
                                      : 'Сохранить',
                                  onPressed: () => unawaited(
                                    widget.library.toggleFavorite(
                                      widget.summary,
                                    ),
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
                            previewHeadersProvider: widget.client.playerHeaders,
                            onTap: _openRelatedVideo,
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildTvPage(Widget player, double height) {
    // Keep the player in the same sliver while browsing. Reparenting a native
    // SurfaceView when leaving fullscreen makes the decoder's surface detach.
    return CustomScrollView(
      controller: _scrollController,
      physics: _fullscreen ? const NeverScrollableScrollPhysics() : null,
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: _fullscreen ? height : height * 0.46,
            child: player,
          ),
        ),
        if (!_fullscreen) ...[
          SliverToBoxAdapter(
            child: Padding(
              key: _relatedHeadingKey,
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Похожие видео',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TvFocusFrame(
                    child: OutlinedButton.icon(
                      onPressed: _showDetails,
                      icon: const Icon(Icons.info_outline_rounded),
                      label: const Text('О видео'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TvFocusFrame(
                    child: FilledButton.tonalIcon(
                      focusNode: _relatedBackFocus,
                      onPressed: _returnToPlayer,
                      icon: const Icon(Icons.fullscreen_rounded),
                      label: const Text('К видео'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_relatedLoading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            )
          else if (_relatedError != null)
            SliverToBoxAdapter(
              child: RetryPanel(
                message: _relatedError!,
                onRetry: () => unawaited(_loadRelated()),
              ),
            )
          else if (_related.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Похожие видео не найдены.'),
              ),
            )
          else
            VideoGridSliver(
              videos: _related,
              firstFocusNode: _relatedFocus,
              onLeaveUp: _returnToPlayer,
              previewHeadersProvider: widget.client.playerHeaders,
              onTap: _openRelatedVideo,
            ),
          SliverToBoxAdapter(
            child: Focus(
              key: _detailsKey,
              focusNode: _detailsFocus,
              child: _buildDetails(_details),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ],
    );
  }

  Widget _buildTvLoading() {
    final error = _error;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (error == null) const CircularProgressIndicator(),
          const SizedBox(height: 20),
          Text(error ?? 'Загрузка видео…', textAlign: TextAlign.center),
          if (error != null) ...[
            const SizedBox(height: 20),
            FilledButton.icon(
              autofocus: true,
              onPressed: () => unawaited(_load()),
              icon: const Icon(Icons.refresh),
              label: const Text('Повторить'),
            ),
          ],
        ],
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
    final detailSummary = details?.summary;
    final creator = details?.creator ?? metadata.creator;
    final effectiveViews = metadata.views > 0
        ? metadata.views
        : (widget.summary.views > 0
              ? widget.summary.views
              : detailSummary?.views ?? 0);
    final effectiveRating = metadata.rating > 0
        ? metadata.rating
        : (widget.summary.rating > 0
              ? widget.summary.rating
              : detailSummary?.rating ?? 0);
    final rating = effectiveRating > 0
        ? '  ·  ${effectiveRating.toStringAsFixed(0)}% понравилось'
        : '';
    final rawHtmlCategories = details?.categories ?? const <String>[];
    final categories = metadata.categories.isNotEmpty
        ? _mergeUniqueCategories([
            metadata.categories,
            // Only merge canonical ASCII slugs from HTML when webmasters
            // already supplied canonical categories, avoiding localized
            // duplicates like "Азиатки" alongside "Asian".
            rawHtmlCategories.where(_isAsciiSlugOrWord).toList(growable: false),
            widget.summary.categories,
          ])
        : _mergeUniqueCategories([
            rawHtmlCategories,
            widget.summary.categories,
          ]);
    final tags = _mergeUnique([
      metadata.tags,
      details?.tags ?? const [],
      widget.summary.tags,
    ]);
    final creatorLower = creator?.name.trim().toLowerCase() ?? '';
    final performerProfilesByKey = <String, CreatorSummary>{
      for (final profile in details?.performerProfiles ?? const [])
        if (profile.name.trim().isNotEmpty)
          profile.name.trim().toLowerCase(): profile,
    };
    final performers = _mergeUnique([
      metadata.performers,
      details?.performers ?? const [],
      widget.summary.performers,
    ]).where((name) => name.toLowerCase() != creatorLower).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _resolvedTitle,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontSize: 18,
              height: 1.25,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${viewsLabel(effectiveViews)}$rating',
            style: const TextStyle(color: AppColors.smoke),
          ),
          if (creator?.name.isNotEmpty == true) ...[
            const SizedBox(height: 12),
            Semantics(
              button: creator!.canOpen,
              label: creator.canOpen
                  ? 'Открыть страницу автора ${creator.name}'
                  : 'Автор ${creator.name}',
              child: TvFocusFrame(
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
                          child: Row(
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
                                const SizedBox(width: 5),
                                const Icon(
                                  Icons.verified_rounded,
                                  size: 16,
                                  color: AppColors.orange,
                                  semanticLabel: 'проверенный автор',
                                ),
                              ],
                            ],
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
            ),
          ],
          if (details?.description.isNotEmpty == true) ...[
            const SizedBox(height: 4),
            if (_tv)
              TvFocusFrame(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Описание'),
                  trailing: const Icon(Icons.notes_rounded),
                  onTap: () => unawaited(
                    showDialog<void>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: const Text('Описание'),
                        content: SingleChildScrollView(
                          child: Text(
                            details!.description,
                            style: const TextStyle(
                              color: AppColors.smoke,
                              height: 1.45,
                            ),
                          ),
                        ),
                        actions: [
                          TextButton(
                            autofocus: true,
                            onPressed: () => Navigator.pop(dialogContext),
                            child: const Text('Закрыть'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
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
          if (performers.isNotEmpty ||
              categories.isNotEmpty ||
              tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final performer in performers)
                  TvFocusFrame(
                    child: _MetadataLabel(
                      text: performer,
                      kind: _MetadataKind.performer,
                      onTap: () {
                        final profile =
                            performerProfilesByKey[performer.toLowerCase()];
                        if (profile != null && profile.canOpen) {
                          _openCreator(profile);
                        } else {
                          _openTag(performer);
                        }
                      },
                    ),
                  ),
                for (final category in categories)
                  TvFocusFrame(
                    child: _MetadataLabel(
                      text: categoryLabel(category),
                      kind: _MetadataKind.category,
                      onTap: () => _openFilters(category: category),
                    ),
                  ),
                for (final tag in tags)
                  TvFocusFrame(
                    child: _MetadataLabel(
                      text: tag,
                      kind: _MetadataKind.tag,
                      onTap: () => _openTag(tag),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          const Divider(height: 1),
        ],
      ),
    );
  }
}

final _asciiWordPattern = RegExp(r'^[a-zA-Z0-9\s\-&/]+$');

bool _isAsciiSlugOrWord(String value) => _asciiWordPattern.hasMatch(value);

List<String> _mergeUniqueCategories(List<List<String>> lists) {
  final seen = <String>{};
  final merged = <String>[];
  for (final list in lists) {
    for (final raw in list) {
      final item = raw.trim();
      if (item.isEmpty) continue;
      final normalized = categoryLabel(item).toLowerCase();
      if (seen.add(normalized)) {
        merged.add(item);
      }
    }
  }
  return merged;
}

List<String> _mergeUnique(List<List<String>> lists) {
  final seen = <String>{};
  final merged = <String>[];
  for (final list in lists) {
    for (final raw in list) {
      final item = raw.trim();
      if (item.isNotEmpty && seen.add(item.toLowerCase())) {
        merged.add(item);
      }
    }
  }
  return merged;
}

enum _MetadataKind { category, tag, performer }

class _MetadataLabel extends StatelessWidget {
  const _MetadataLabel({
    required this.text,
    this.kind = _MetadataKind.category,
    this.onTap,
  });

  final String text;
  final _MetadataKind kind;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isTag = kind == _MetadataKind.tag;
    final isPerformer = kind == _MetadataKind.performer;
    final keyPrefix = switch (kind) {
      _MetadataKind.tag => 'tag',
      _MetadataKind.category => 'category',
      _MetadataKind.performer => 'performer',
    };
    final semanticLabel = switch (kind) {
      _MetadataKind.tag => 'Открыть тег $text',
      _MetadataKind.category => 'Открыть категорию $text',
      _MetadataKind.performer => 'Открыть актёра $text',
    };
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
          key: onTap == null ? null : ValueKey('video-$keyPrefix-$text'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: onTap == null ? 0 : 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              child: Center(
                widthFactor: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isPerformer) ...[
                      const Icon(
                        Icons.person_outline_rounded,
                        size: 15,
                        color: AppColors.orange,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text.rich(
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
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (onTap == null) return label;
    return Semantics(button: true, label: semanticLabel, child: label);
  }
}
