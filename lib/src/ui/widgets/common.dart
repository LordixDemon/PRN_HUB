import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import '../../core/native_platform.dart';
import '../../core/site_profile.dart';
import '../../core/tv_mode.dart';
import '../../data/models.dart';
import 'letterbox_thumbnail.dart';
import 'tv_focus.dart';
import 'video_card_preview.dart';

final _imageStatusCodePattern = RegExp(r'Invalid statusCode:\s*(\d{3})');

class VideoCard extends StatelessWidget {
  const VideoCard({
    required this.video,
    required this.onTap,
    this.progress,
    this.focusNode,
    this.previewHeadersProvider,
    super.key,
  });

  final VideoSummary video;
  final VoidCallback onTap;
  final double? progress;
  final FocusNode? focusNode;
  final Map<String, String> Function(String pageUrl)? previewHeadersProvider;

  static const imageHeaders = SiteProfile.imageHeaders;

  /// The TV focus frame's 4px inset on both sides.
  static double framePadding({required bool tv}) => tv ? 8 : 0;

  /// Height a card needs at [width], as laid out by the catalog grid.
  static double tileExtent(BuildContext context, double width) {
    final padding = framePadding(tv: TvMode.of(context));
    return (width - padding) * 9 / 16 + _videoCardTextExtent(context) + padding;
  }

  /// Views line under the title. On TV it is read from across the room, so
  /// it is larger and brighter than the phone's caption style.
  static TextStyle statsStyle({required bool tv}) => TextStyle(
    color: tv ? AppColors.mist : AppColors.smoke,
    fontSize: tv ? 14 : 12,
    fontWeight: tv ? FontWeight.w600 : FontWeight.w400,
  );

  @override
  Widget build(BuildContext context) {
    final tv = TvMode.of(context);
    return Semantics(
      button: true,
      label: '${video.title}, ${video.duration}',
      child: TvFocusFrame(
        child: InkWell(
          focusNode: focusNode,
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      VideoCardPreview(
                        video: video,
                        headersProvider: previewHeadersProvider,
                        child: ColoredBox(
                          color: AppColors.raised,
                          child: LetterboxAwareThumbnail(
                            imageUrl: video.thumbnailUrl,
                            headers: imageHeaders,
                            child: CachedNetworkImage(
                              imageUrl: video.thumbnailUrl,
                              httpHeaders: imageHeaders,
                              fit: BoxFit.cover,
                              memCacheWidth: tv
                                  ? (300 *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .ceil()
                                  : null,
                              fadeInDuration: tv
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                              fadeOutDuration: tv
                                  ? Duration.zero
                                  : const Duration(milliseconds: 1000),
                              placeholder: (_, _) =>
                                  const _ThumbnailPlaceholder(),
                              errorWidget: (_, url, error) {
                                final statusCode = _imageStatusCodePattern
                                    .firstMatch(error.toString())
                                    ?.group(1);
                                unawaited(
                                  NetworkDiagnostics.record(
                                    'IMAGE card_error id=${video.id} '
                                    'host=${Uri.tryParse(url)?.host ?? '-'} '
                                    'error=${statusCode == null ? error.runtimeType : 'http_$statusCode'}',
                                  ),
                                );
                                return const Center(
                                  child: Icon(
                                    Icons.image_not_supported_outlined,
                                    color: AppColors.smoke,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                      if (video.duration.isNotEmpty || video.isVr)
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (video.isVr) ...[
                                _VrBadge(tv: tv),
                                if (video.duration.isNotEmpty)
                                  const SizedBox(width: 4),
                              ],
                              if (video.duration.isNotEmpty)
                                _DurationBadge(video.duration, tv: tv),
                            ],
                          ),
                        ),
                      if (progress != null && progress! > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: LinearProgressIndicator(
                            value: progress!.clamp(0, 1),
                            minHeight: 3,
                            backgroundColor: Colors.white24,
                            color: AppColors.orange,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                video.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.24,
                ),
              ),
              const SizedBox(height: 4),
              // Ratings arrive only for cards whose optional metadata loaded,
              // so they live on the video page; every card shows the same line.
              _CardByline(video: video, tv: tv),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Creator ✓ · 👁 1,2 млн": who made it, as on the site's cards, then
/// views; "1,2 млн просмотров" when the creator is unknown. One line, so the
/// card height does not depend on it.
class _CardByline extends StatelessWidget {
  const _CardByline({required this.video, required this.tv});

  static final _viewsWidthCache = <(String, double, double, bool), double>{};

  final VideoSummary video;
  final bool tv;

  static double _measureViewsWidth(
    String views,
    TextStyle style,
    TextScaler textScaler,
    double iconSize,
    bool verified,
  ) {
    final fontSize = style.fontSize ?? 12;
    final scaled = textScaler.scale(fontSize);
    final key = (views, fontSize, scaled, verified);
    final cached = _viewsWidthCache[key];
    if (cached != null) return cached;
    final painter = TextPainter(
      text: TextSpan(text: '  ·  $views', style: style),
      textScaler: textScaler,
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width + iconSize + 4 + (verified ? iconSize + 5 : 0);
    painter.dispose();
    if (_viewsWidthCache.length >= 128) {
      _viewsWidthCache.remove(_viewsWidthCache.keys.first);
    }
    _viewsWidthCache[key] = width;
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final style = VideoCard.statsStyle(tv: tv);
    final creator = video.creator;
    final name = creator?.name.trim() ?? '';
    if (name.isEmpty) {
      return Text(
        viewsLabel(video.views),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final iconSize = style.fontSize ?? 12;
    final views = compactViews(video.views);
    final viewsWidth = _measureViewsWidth(
      views,
      style,
      MediaQuery.textScalerOf(context),
      iconSize,
      creator!.verified,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Too narrow (small phone, large text): one ellipsized line.
        if (viewsWidth + 40 > constraints.maxWidth) {
          return Text(
            '$name  ·  $views',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          );
        }
        return _row(name, creator.verified, views, style, iconSize);
      },
    );
  }

  /// A long name gives way; the view count always stays whole.
  Widget _row(
    String name,
    bool verified,
    String views,
    TextStyle style,
    double iconSize,
  ) {
    return Row(
      children: [
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(
              color: AppColors.paper,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (verified)
          Padding(
            padding: const EdgeInsets.only(left: 3),
            child: Icon(
              Icons.verified_rounded,
              size: iconSize + 1,
              color: AppColors.orange,
              semanticLabel: 'проверенный автор',
            ),
          ),
        Text('  ·  ', style: style),
        Icon(
          Icons.visibility_outlined,
          size: iconSize,
          color: style.color,
          semanticLabel: 'просмотры',
        ),
        const SizedBox(width: 3),
        Text(views, maxLines: 1, style: style),
      ],
    );
  }
}

class _VrBadge extends StatelessWidget {
  const _VrBadge({required this.tv});

  final bool tv;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.82),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: AppColors.orange.withValues(alpha: 0.85)),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: tv ? 6 : 4.5, vertical: 2),
      child: Text(
        'VR',
        style: TextStyle(
          color: AppColors.orangeSoft,
          fontSize: tv ? 12 : 10,
          fontWeight: FontWeight.w800,
          height: 1.2,
        ),
      ),
    ),
  );
}

/// Duration on a dark plate: bare text with a shadow disappears on light
/// frames and burned-in watermarks.
class _DurationBadge extends StatelessWidget {
  const _DurationBadge(this.duration, {required this.tv});

  final String duration;
  final bool tv;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.78),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: tv ? 7 : 5, vertical: 2),
      child: Text(
        compactDuration(duration),
        style: TextStyle(
          color: Colors.white,
          fontSize: tv ? 13 : 11,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
          height: 1.2,
        ),
      ),
    ),
  );
}

/// App bar action. Phones keep a compact icon with a tooltip; on TV there is
/// no hover to reveal a tooltip, so the action is a labelled button.
class ToolbarAction extends StatelessWidget {
  const ToolbarAction({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.badgeCount = 0,
    super.key,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onPressed;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    if (!TvMode.of(context)) {
      final glyph = badgeCount > 0
          ? Badge.count(
              count: badgeCount,
              backgroundColor: AppColors.orange,
              textColor: AppColors.ink,
              child: Icon(icon),
            )
          : Icon(icon);
      return IconButton(tooltip: tooltip, onPressed: onPressed, icon: glyph);
    }
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: TvFocusFrame(
        radius: 28,
        child: Tooltip(
          message: tooltip,
          excludeFromSemantics: true,
          child: TextButton.icon(
            onPressed: onPressed,
            icon: Icon(icon, size: 22),
            label: Text(label),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.paper,
              backgroundColor: AppColors.raised,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
              shape: const StadiumBorder(),
            ),
          ),
        ),
      ),
    );
  }
}

class CatalogOrderSelector extends StatefulWidget {
  const CatalogOrderSelector({
    required this.selected,
    required this.onChanged,
    this.orders = CatalogOrder.values,
    this.padding = EdgeInsets.zero,
    this.featuredLabel,
    super.key,
  });

  final CatalogOrder selected;
  final ValueChanged<CatalogOrder> onChanged;
  final List<CatalogOrder> orders;
  final EdgeInsetsGeometry padding;
  final String? featuredLabel;

  @override
  State<CatalogOrderSelector> createState() => _CatalogOrderSelectorState();
}

class _CatalogOrderSelectorState extends State<CatalogOrderSelector> {
  /// On a phone the chips don't fit next to the app bar actions; fade the
  /// trailing edge only when there actually is more content to scroll.
  var _moreToTheRight = false;

  bool _onMetrics(ScrollMetrics metrics) {
    final more = metrics.extentAfter > 1;
    if (more != _moreToTheRight) setState(() => _moreToTheRight = more);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final row = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: widget.padding,
      child: Row(
        children: [
          for (final order in widget.orders) ...[
            TvFocusFrame(
              child: ChoiceChip(
                label: Text(
                  order == CatalogOrder.featured
                      ? widget.featuredLabel ?? order.label
                      : order.label,
                ),
                selected: widget.selected == order,
                onSelected: (_) {
                  if (widget.selected != order) widget.onChanged(order);
                },
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
    if (TvMode.of(context)) return row;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) => _onMetrics(notification.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) => _onMetrics(notification.metrics),
        child: _moreToTheRight
            ? ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [Colors.black, Colors.black, Colors.transparent],
                  stops: [0, 0.88, 1],
                ).createShader(bounds),
                child: row,
              )
            : row,
      ),
    );
  }
}

/// Height of everything below the thumbnail in a [VideoCard]: 8 + two
/// title lines + 4 + one stats line, measured with the live text scale.
double _videoCardTextExtent(BuildContext context) {
  final tv = TvMode.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  // Text merges its style into DefaultTextStyle; measure the same way.
  final base = DefaultTextStyle.of(context).style;
  double lineHeight(TextStyle? style, int lines) {
    final painter = TextPainter(
      text: TextSpan(
        text: List.filled(lines, 'Ag').join('\n'),
        style: base.merge(style),
      ),
      textScaler: scaler,
      textDirection: TextDirection.ltr,
      maxLines: lines,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  final title = lineHeight(
    Theme.of(
      context,
    ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.24),
    2,
  );
  final stats = lineHeight(VideoCard.statsStyle(tv: tv), 1);
  return 8 + title + 4 + stats + 2;
}

SliverGridDelegate _videoGridDelegate(BuildContext context) {
  final tv = TvMode.of(context);
  return _VideoGridDelegate(
    maxCrossAxisExtent: tv ? 300 : 260,
    mainAxisSpacing: tv ? 24 : 10,
    crossAxisSpacing: tv ? 20 : 12,
    framePadding: VideoCard.framePadding(tv: tv),
    textExtent: _videoCardTextExtent(context),
  );
}

/// Like [SliverGridDelegateWithMaxCrossAxisExtent], but the tile height
/// follows the 16:9 thumbnail at the actual column width plus the measured
/// text below it, so cards neither overflow on narrow phones nor leave gaps
/// on wide screens.
class _VideoGridDelegate extends SliverGridDelegate {
  const _VideoGridDelegate({
    required this.maxCrossAxisExtent,
    required this.mainAxisSpacing,
    required this.crossAxisSpacing,
    required this.framePadding,
    required this.textExtent,
  });

  final double maxCrossAxisExtent;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final double framePadding;
  final double textExtent;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final columns = math.max(
      1,
      (constraints.crossAxisExtent / (maxCrossAxisExtent + crossAxisSpacing))
          .ceil(),
    );
    final usable = math.max(
      0.0,
      constraints.crossAxisExtent - crossAxisSpacing * (columns - 1),
    );
    final tileWidth = usable / columns;
    final thumbnail = math.max(0.0, tileWidth - framePadding) * 9 / 16;
    final tileHeight = thumbnail + textExtent + framePadding;
    return SliverGridRegularTileLayout(
      crossAxisCount: columns,
      mainAxisStride: tileHeight + mainAxisSpacing,
      crossAxisStride: tileWidth + crossAxisSpacing,
      childMainAxisExtent: tileHeight,
      childCrossAxisExtent: tileWidth,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(_VideoGridDelegate oldDelegate) =>
      oldDelegate.maxCrossAxisExtent != maxCrossAxisExtent ||
      oldDelegate.mainAxisSpacing != mainAxisSpacing ||
      oldDelegate.crossAxisSpacing != crossAxisSpacing ||
      oldDelegate.framePadding != framePadding ||
      oldDelegate.textExtent != textExtent;
}

class VideoGridSliver extends StatelessWidget {
  const VideoGridSliver({
    required this.videos,
    required this.onTap,
    this.progressFor,
    this.firstFocusNode,
    this.onLeaveUp,
    this.previewHeadersProvider,
    super.key,
  });

  final List<VideoSummary> videos;
  final ValueChanged<VideoSummary> onTap;
  final double? Function(VideoSummary video)? progressFor;
  final FocusNode? firstFocusNode;
  final VoidCallback? onLeaveUp;
  final Map<String, String> Function(String pageUrl)? previewHeadersProvider;

  @override
  Widget build(BuildContext context) {
    final delegate = _videoGridDelegate(context);
    final tv = TvMode.of(context);
    Widget grid(int? columns) => SliverGrid(
      gridDelegate: delegate,
      delegate: SliverChildBuilderDelegate((context, index) {
        final video = videos[index];
        final card = VideoCard(
          key: ValueKey(video.id),
          video: video,
          focusNode: index == 0 ? firstFocusNode : null,
          progress: progressFor?.call(video),
          previewHeadersProvider: previewHeadersProvider,
          onTap: () => onTap(video),
        );
        if (onLeaveUp != null) {
          if (columns == null || index >= columns) return card;
          return Focus(
            canRequestFocus: false,
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.arrowUp) {
                onLeaveUp!();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: card,
          );
        }
        if (!tv) return card;
        return Focus(
          canRequestFocus: false,
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.arrowUp) {
              final nodeContext = node.context;
              if (nodeContext != null) {
                return _revealControlsAbove(nodeContext, index, delegate);
              }
            }
            return KeyEventResult.ignored;
          },
          child: card,
        );
      }, childCount: videos.length),
    );
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      // Ordinary grids don't need to rebuild their delegate on every scroll.
      sliver: onLeaveUp == null
          ? grid(null)
          : SliverLayoutBuilder(
              builder: (context, constraints) => grid(
                (delegate.getLayout(constraints) as SliverGridRegularTileLayout)
                    .crossAxisCount,
              ),
            ),
    );
  }

  /// ↑ in the first row of a scrolled page. The controls above the grid
  /// (filters, tag field, order chips) are scrolled out of view, and
  /// directional focus picks the nearest visible control, i.e. the app bar,
  /// so they could no longer be reached with the remote. Scroll them back
  /// in first, then move focus up as usual.
  static KeyEventResult _revealControlsAbove(
    BuildContext context,
    int index,
    SliverGridDelegate delegate,
  ) {
    final sliver = context.findAncestorRenderObjectOfType<RenderSliverGrid>();
    if (sliver == null) return KeyEventResult.ignored;
    final layout = delegate.getLayout(sliver.constraints);
    final columns = layout is SliverGridRegularTileLayout
        ? layout.crossAxisCount
        : 1;
    if (index >= columns) return KeyEventResult.ignored;
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (position == null || position.pixels <= position.minScrollExtent) {
      return KeyEventResult.ignored;
    }
    final focused = FocusManager.instance.primaryFocus;
    position.jumpTo(position.minScrollExtent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (focused != null && focused.hasPrimaryFocus) {
        focused.focusInDirection(TraversalDirection.up);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return KeyEventResult.handled;
  }
}

class LoadingGridSliver extends StatelessWidget {
  const LoadingGridSliver({this.count = 8, super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      sliver: SliverGrid(
        gridDelegate: _videoGridDelegate(context),
        delegate: SliverChildBuilderDelegate(
          (_, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AspectRatio(
                aspectRatio: 16 / 9,
                child: _ThumbnailPlaceholder(),
              ),
              const SizedBox(height: 10),
              Container(
                height: 13,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppColors.raised,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: 11,
                width: 110,
                decoration: BoxDecoration(
                  color: AppColors.graphite,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
          childCount: count,
        ),
      ),
    );
  }
}

class RetryPanel extends StatelessWidget {
  const RetryPanel({required this.message, required this.onRetry, super.key});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            size: 44,
            color: AppColors.smoke,
          ),
          const SizedBox(height: 16),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.smoke, height: 1.45),
          ),
          const SizedBox(height: 18),
          TvFocusFrame(
            child: FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Повторить'),
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyPanel extends StatelessWidget {
  const EmptyPanel({
    required this.icon,
    required this.title,
    required this.subtitle,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 46, color: AppColors.smoke),
          const SizedBox(height: 16),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.smoke, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _ThumbnailPlaceholder extends StatelessWidget {
  const _ThumbnailPlaceholder();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.raised,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Center(
        child: Icon(Icons.play_arrow_rounded, color: AppColors.line, size: 34),
      ),
    );
  }
}
