part of 'native_video_player.dart';

extension _TvVideoControls on _NativeVideoPlayerState {
  KeyEventResult _onTvControlKey(int index, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      final next = (index + (key == LogicalKeyboardKey.arrowLeft ? -1 : 1))
          .clamp(0, _detailsControlIndex);
      _tvControlNodes[next].requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      _hideControls();
      if (key == LogicalKeyboardKey.arrowDown && event is KeyDownEvent) {
        widget.onBrowseRelated?.call();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _showTvQuality() async {
    _setMenuOpen(true);
    final stream = await showDialog<VideoStream>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Качество видео'),
        scrollable: true,
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final stream in _streams.reversed)
                TvFocusFrame(
                  child: ListTile(
                    autofocus: stream.url == _selectedStream.url,
                    selected: stream.url == _selectedStream.url,
                    title: Text(streamOptionLabel(stream, _streams)),
                    trailing: stream.url == _selectedStream.url
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () => Navigator.pop(context, stream),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (stream != null && stream.url != _selectedStream.url) {
      await _initialize(stream);
    }
    if (!mounted) return;
    _setMenuOpen(false);
    if (_controller != null) {
      _tvControlNodes[3].requestFocus();
    }
    _showControlsTemporarily();
  }

  Future<void> _showTvSpeed() async {
    _setMenuOpen(true);
    final speed = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Скорость воспроизведения'),
        scrollable: true,
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final speed in const [0.5, 1.0, 1.25, 1.5, 2.0])
                TvFocusFrame(
                  child: ListTile(
                    autofocus: speed == _speed,
                    selected: speed == _speed,
                    title: Text('${speed}x'),
                    trailing: speed == _speed
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () => Navigator.pop(context, speed),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (speed != null) await _setSpeed(speed);
    if (!mounted) return;
    _setMenuOpen(false);
    _tvControlNodes[4].requestFocus();
    _showControlsTemporarily();
  }

  Widget _tvButton(
    int index, {
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool compact = false,
  }) {
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) => _onTvControlKey(index, event),
      child: TvFocusFrame(
        child: Tooltip(
          message: label,
          child: FilledButton.tonal(
            focusNode: _tvControlNodes[index],
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(56, 56),
              backgroundColor: AppColors.raised,
              foregroundColor: AppColors.paper,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 24),
                if (!compact) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTvControls() {
    final controller = _controller!;
    return Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: controller,
          builder: (context, value, _) => value.isBuffering
              ? const IgnorePointer(
                  child: Center(child: CircularProgressIndicator()),
                )
              : const SizedBox.shrink(),
        ),
        Visibility(
          visible: _controlsVisible,
          child: IgnorePointer(
            ignoring: !_controlsVisible,
            child: AnimatedOpacity(
              opacity: _controlsVisible ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(40, 64, 40, 36),
                  // The fade must be finished by the timeline row: with an
                  // even ramp the time and progress sat on ~35% black and
                  // vanished on bright scenes.
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Color(0xCC000000),
                        Color(0xF2000000),
                      ],
                      stops: [0, 0.28, 1],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _TvTimeline(
                        controller: controller,
                        positionOverride: _positionOverride,
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          SizedBox(
                            width: 60,
                            child: _tvButton(
                              0,
                              icon: Icons.replay_10_rounded,
                              label: 'Назад на 10 секунд',
                              compact: true,
                              onPressed: () => unawaited(_seekRelative(-10)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 60,
                            child: ValueListenableBuilder<VideoPlayerValue>(
                              valueListenable: controller,
                              builder: (context, value, _) => _tvButton(
                                1,
                                icon: value.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                label: value.isPlaying
                                    ? 'Пауза'
                                    : 'Воспроизвести',
                                compact: true,
                                onPressed: () => unawaited(_togglePlayback()),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 60,
                            child: _tvButton(
                              2,
                              icon: Icons.forward_10_rounded,
                              label: 'Вперёд на 10 секунд',
                              compact: true,
                              onPressed: () => unawaited(_seekRelative(10)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _tvButton(
                              3,
                              icon: Icons.high_quality_outlined,
                              label: 'Качество видео',
                              onPressed: () => unawaited(_showTvQuality()),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _tvButton(
                              4,
                              icon: Icons.speed_rounded,
                              label: 'Скорость ${_speed}x',
                              onPressed: () => unawaited(_showTvSpeed()),
                            ),
                          ),
                          if (_hasFavoriteControl) ...[
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 60,
                              child: ListenableBuilder(
                                listenable: widget.favoriteListenable!,
                                builder: (context, _) {
                                  final saved = widget.isFavorite!();
                                  return _tvButton(
                                    5,
                                    icon: saved
                                        ? Icons.bookmark_rounded
                                        : Icons.bookmark_outline_rounded,
                                    label: saved
                                        ? 'Убрать из сохранённых'
                                        : 'Сохранить',
                                    compact: true,
                                    onPressed: widget.onFavoritePressed!,
                                  );
                                },
                              ),
                            ),
                          ],
                          const SizedBox(width: 12),
                          Expanded(
                            child: _tvButton(
                              _detailsControlIndex,
                              icon: widget.fullscreen
                                  ? Icons.info_outline_rounded
                                  : Icons.fullscreen_rounded,
                              label: widget.fullscreen
                                  ? 'О видео'
                                  : 'На весь экран',
                              onPressed: () => widget.onFullscreenChanged(
                                !widget.fullscreen,
                                _mediaAspectRatio,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '${_selectedStream.quality}  ·  ↑ — управление${widget.onBrowseRelated == null ? '' : ', ↓ — похожие'}  ·  ← → — ±10 сек, OK — пауза',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.mist,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TvTimeline extends StatelessWidget {
  const _TvTimeline({required this.controller, required this.positionOverride});

  final VideoPlayerController controller;
  final ValueListenable<double?> positionOverride;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double?>(
    valueListenable: positionOverride,
    builder: (context, override, _) => ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final duration = value.duration.inMilliseconds;
        final position = (override ?? value.position.inMilliseconds.toDouble())
            .clamp(0, duration > 0 ? duration : 1);
        const timeStyle = TextStyle(
          color: AppColors.paper,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        );
        return Row(
          children: [
            Text(
              clockTime(Duration(milliseconds: position.round())),
              style: timeStyle,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: LinearProgressIndicator(
                value: duration > 0 ? position / duration : 0,
                minHeight: 5,
                backgroundColor: Colors.white24,
              ),
            ),
            const SizedBox(width: 16),
            Text(clockTime(value.duration), style: timeStyle),
          ],
        );
      },
    ),
  );
}
