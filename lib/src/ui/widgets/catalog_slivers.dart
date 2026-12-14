import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/site_profile.dart';
import '../../core/tv_mode.dart';
import '../../data/models.dart';
import '../navigation.dart';
import 'common.dart';
import 'tv_focus.dart';

/// Shared catalog video grid + loading/error/empty/pagination-tail slivers.
List<Widget> catalogResultSlivers({
  required List<VideoSummary> videos,
  required bool loading,
  required Object? error,
  required VoidCallback onRetry,
  required ValueChanged<VideoSummary> onOpen,
  required String emptyTitle,
  required String emptySubtitle,
  IconData emptyIcon = Icons.video_library_outlined,
  VoidCallback? onRetryMore,
  String errorFallback = 'Что-то пошло не так. Повторите попытку.',
  Map<String, String> Function(String pageUrl)? previewHeadersProvider,
}) {
  if (videos.isEmpty && loading) {
    return const [LoadingGridSliver()];
  }
  if (videos.isEmpty && error != null) {
    return [
      SliverFillRemaining(
        hasScrollBody: false,
        child: RetryPanel(
          message: userErrorMessage(error, fallback: errorFallback),
          onRetry: onRetry,
        ),
      ),
    ];
  }
  if (videos.isEmpty) {
    return [
      SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyPanel(
          icon: emptyIcon,
          title: emptyTitle,
          subtitle: emptySubtitle,
        ),
      ),
    ];
  }
  return [
    VideoGridSliver(
      videos: videos,
      onTap: onOpen,
      previewHeadersProvider: previewHeadersProvider,
    ),
    ...paginationTailSlivers(
      loading: loading,
      error: error,
      onRetryMore: onRetryMore,
    ),
  ];
}

/// Shared bottom spinner and TV-focusable retry button for paginated lists.
List<Widget> paginationTailSlivers({
  required bool loading,
  required Object? error,
  required VoidCallback? onRetryMore,
}) => [
  if (loading)
    const SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      ),
    ),
  if (error != null && onRetryMore != null)
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: TvFocusFrame(
          child: OutlinedButton.icon(
            onPressed: onRetryMore,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Повторить загрузку'),
          ),
        ),
      ),
    ),
];

/// Shared `CachedNetworkImage` wrapper with TV memory/fade defaults.
class NetworkThumbnail extends StatelessWidget {
  const NetworkThumbnail({
    required this.imageUrl,
    this.tvMemCacheLogicalWidth,
    this.tvMemCachePhysicalWidth,
    this.fit = BoxFit.cover,
    this.width,
    this.phoneFadeIn = const Duration(milliseconds: 500),
    this.placeholder,
    this.errorWidget,
    super.key,
  });

  final String imageUrl;
  final double? tvMemCacheLogicalWidth;
  final int? tvMemCachePhysicalWidth;
  final BoxFit fit;
  final double? width;
  final Duration phoneFadeIn;
  final Widget Function(BuildContext, String)? placeholder;
  final Widget Function(BuildContext, String, Object)? errorWidget;

  @override
  Widget build(BuildContext context) {
    final tv = TvMode.of(context);
    final memCacheWidth = tv
        ? tvMemCachePhysicalWidth ??
              (tvMemCacheLogicalWidth == null
                  ? null
                  : (tvMemCacheLogicalWidth! *
                            MediaQuery.devicePixelRatioOf(context))
                        .ceil())
        : null;
    return CachedNetworkImage(
      imageUrl: imageUrl,
      httpHeaders: SiteProfile.imageHeaders,
      memCacheWidth: memCacheWidth,
      fadeInDuration: tv ? Duration.zero : phoneFadeIn,
      fadeOutDuration: tv ? Duration.zero : const Duration(milliseconds: 1000),
      fit: fit,
      width: width,
      placeholder: placeholder,
      errorWidget:
          errorWidget ??
          (_, _, _) => const ColoredBox(
            color: AppColors.raised,
            child: Center(child: Icon(Icons.broken_image_outlined)),
          ),
    );
  }
}
