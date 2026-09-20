import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/native_platform.dart';
import '../../core/site_profile.dart';
import '../../data/models.dart';

class VideoCard extends StatelessWidget {
  const VideoCard({
    required this.video,
    required this.onTap,
    this.progress,
    super.key,
  });

  final VideoSummary video;
  final VoidCallback onTap;
  final double? progress;

  static const imageHeaders = SiteProfile.imageHeaders;

  @override
  Widget build(BuildContext context) {
    final views = compactViews(video.views);
    return Semantics(
      button: true,
      label: '${video.title}, ${video.duration}',
      child: InkWell(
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
                    ColoredBox(
                      color: AppColors.raised,
                      child: CachedNetworkImage(
                        imageUrl: video.thumbnailUrl,
                        httpHeaders: imageHeaders,
                        fit: BoxFit.cover,
                        fadeInDuration: const Duration(milliseconds: 180),
                        placeholder: (_, _) => const _ThumbnailPlaceholder(),
                        errorWidget: (_, url, error) {
                          final statusCode = RegExp(
                            r'Invalid statusCode:\s*(\d{3})',
                          ).firstMatch(error.toString())?.group(1);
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
                    Positioned(
                      right: 9,
                      bottom: 8,
                      child: Text(
                        video.duration,
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          shadows: [
                            Shadow(color: Colors.black, blurRadius: 5),
                            Shadow(
                              color: Colors.black,
                              offset: Offset(1, 1),
                              blurRadius: 2,
                            ),
                          ],
                        ),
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
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _VideoMetric(
                  icon: Icons.visibility_rounded,
                  label: views,
                  tooltip: '$views просмотров',
                ),
                if (video.rating > 0)
                  _VideoMetric(
                    icon: Icons.thumb_up_alt_rounded,
                    label: '${video.rating.toStringAsFixed(0)}%',
                    tooltip: '${video.rating.toStringAsFixed(0)}% понравилось',
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoMetric extends StatelessWidget {
  const _VideoMetric({
    required this.icon,
    required this.label,
    required this.tooltip,
  });

  final IconData icon;
  final String label;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.graphite.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.line.withValues(alpha: 0.75)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: AppColors.orangeSoft),
              const SizedBox(width: 4),
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.paper,
                  fontFamily: 'sans-serif',
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                  height: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CatalogOrderSelector extends StatelessWidget {
  const CatalogOrderSelector({
    required this.selected,
    required this.onChanged,
    this.padding = EdgeInsets.zero,
    this.featuredLabel,
    super.key,
  });

  final CatalogOrder selected;
  final ValueChanged<CatalogOrder> onChanged;
  final EdgeInsetsGeometry padding;
  final String? featuredLabel;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        children: [
          for (final order in CatalogOrder.values) ...[
            ChoiceChip(
              label: Text(
                order == CatalogOrder.featured
                    ? featuredLabel ?? order.label
                    : order.label,
              ),
              selected: selected == order,
              onSelected: (_) {
                if (selected != order) onChanged(order);
              },
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

SliverGridDelegateWithMaxCrossAxisExtent _videoGridDelegate(
  BuildContext context,
) {
  final textScale = MediaQuery.textScalerOf(context).scale(1);
  final scaleAllowance = (textScale - 1).clamp(0.0, 1.0);
  return SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: 260,
    mainAxisSpacing: 10,
    crossAxisSpacing: 12,
    childAspectRatio: 1.10 / (1 + scaleAllowance * 0.58),
  );
}

class VideoGridSliver extends StatelessWidget {
  const VideoGridSliver({
    required this.videos,
    required this.onTap,
    this.progressFor,
    super.key,
  });

  final List<VideoSummary> videos;
  final ValueChanged<VideoSummary> onTap;
  final double? Function(VideoSummary video)? progressFor;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      sliver: SliverGrid(
        gridDelegate: _videoGridDelegate(context),
        delegate: SliverChildBuilderDelegate((context, index) {
          final video = videos[index];
          return VideoCard(
            video: video,
            progress: progressFor?.call(video),
            onTap: () => onTap(video),
          );
        }, childCount: videos.length),
      ),
    );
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
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Повторить'),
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
