part of 'native_video_player.dart';

extension _PhoneVideoControls on _NativeVideoPlayerState {
  Widget _buildPhoneControls() {
    final controller = _controller!;
    return ExcludeFocus(
      excluding: !_controlsVisible,
      child: IgnorePointer(
        ignoring: !_controlsVisible,
        child: AnimatedOpacity(
          opacity: _controlsVisible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.72),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.82),
                ],
                stops: const [0, 0.45, 1],
              ),
            ),
            child: SafeArea(
              top: widget.fullscreen || widget.fill,
              bottom: widget.fullscreen || widget.fill,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        PopupMenuButton<double>(
                          tooltip: 'Скорость воспроизведения',
                          onOpened: () {
                            _menuOpen = true;
                            _hideControlsTimer?.cancel();
                          },
                          onCanceled: () {
                            _menuOpen = false;
                            _showControlsTemporarily();
                          },
                          initialValue: _speed,
                          onSelected: (speed) {
                            _menuOpen = false;
                            unawaited(_setSpeed(speed));
                          },
                          itemBuilder: (_) => [
                            for (final speed in const [
                              0.5,
                              1.0,
                              1.25,
                              1.5,
                              2.0,
                            ])
                              PopupMenuItem(
                                value: speed,
                                child: Text('${speed}x'),
                              ),
                          ],
                          child: _TextControl(label: '${_speed}x'),
                        ),
                        const SizedBox(width: 4),
                        PopupMenuButton<VideoStream>(
                          tooltip: 'Качество видео',
                          onOpened: () {
                            _menuOpen = true;
                            _hideControlsTimer?.cancel();
                          },
                          onCanceled: () {
                            _menuOpen = false;
                            _showControlsTemporarily();
                          },
                          initialValue: _selectedStream,
                          onSelected: (stream) {
                            _menuOpen = false;
                            unawaited(_initialize(stream));
                          },
                          itemBuilder: (_) => [
                            for (final stream in _streams.reversed)
                              PopupMenuItem(
                                value: stream,
                                child: Text(
                                  streamOptionLabel(stream, _streams),
                                ),
                              ),
                          ],
                          child: _TextControl(label: _selectedStream.quality),
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: _buildTransportControls(controller)),
                  _buildBufferingIndicator(controller),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 6, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: _PlaybackTimeline(
                            controller: controller,
                            positionOverride: _positionOverride,
                            onChangeStart: _beginScrub,
                            onChanged: _updateScrub,
                            onChangeEnd: _endScrub,
                          ),
                        ),
                        _ControlButton(
                          tooltip: 'Картинка в картинке',
                          icon: Icons.picture_in_picture_alt_rounded,
                          onPressed: _enterPictureInPicture,
                        ),
                        _ControlButton(
                          tooltip: widget.fullscreen
                              ? 'Выйти из полноэкранного режима'
                              : 'На весь экран',
                          icon: widget.fullscreen
                              ? Icons.fullscreen_exit_rounded
                              : Icons.fullscreen_rounded,
                          onPressed: () => widget.onFullscreenChanged(
                            !widget.fullscreen,
                            _mediaAspectRatio,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTransportControls(VideoPlayerController controller) {
    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _ControlButton(
            tooltip: 'Назад на 10 секунд',
            icon: Icons.replay_10_rounded,
            onPressed: () => unawaited(_seekRelative(-10)),
          ),
          const SizedBox(width: 18),
          ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: controller,
            builder: (context, value, _) => IconButton.filled(
              focusNode: _playFocus,
              tooltip: value.isPlaying ? 'Пауза' : 'Воспроизвести',
              onPressed: _togglePlayback,
              style: IconButton.styleFrom(
                backgroundColor: AppColors.orange,
                foregroundColor: AppColors.ink,
                minimumSize: const Size(58, 58),
              ),
              iconSize: 34,
              icon: Icon(
                value.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
              ),
            ),
          ),
          const SizedBox(width: 18),
          _ControlButton(
            tooltip: 'Вперёд на 10 секунд',
            icon: Icons.forward_10_rounded,
            onPressed: () => unawaited(_seekRelative(10)),
          ),
        ],
      ),
    );
  }

  Widget _buildBufferingIndicator(VideoPlayerController controller) {
    return SizedBox(
      height: 2,
      child: ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: controller,
        builder: (context, value, _) => value.isBuffering
            ? const LinearProgressIndicator(minHeight: 2)
            : const SizedBox.shrink(),
      ),
    );
  }
}

class _PlaybackTimeline extends StatelessWidget {
  const _PlaybackTimeline({
    required this.controller,
    required this.positionOverride,
    required this.onChangeStart,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final VideoPlayerController controller;
  final ValueListenable<double?> positionOverride;
  final ValueChanged<double> onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double?>(
      valueListenable: positionOverride,
      builder: (context, overridePosition, _) {
        return ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final duration = value.duration;
            final position = value.position > duration
                ? duration
                : value.position;
            final maxMilliseconds = duration.inMilliseconds <= 0
                ? 1.0
                : duration.inMilliseconds.toDouble();
            final current =
                (overridePosition ?? position.inMilliseconds.toDouble())
                    .clamp(0.0, maxMilliseconds)
                    .toDouble();

            return Row(
              children: [
                Text(
                  clockTime(Duration(milliseconds: current.round())),
                  style: _timelineTextStyle,
                ),
                Expanded(
                  child: Slider(
                    value: current,
                    max: maxMilliseconds,
                    onChangeStart: onChangeStart,
                    onChanged: onChanged,
                    onChangeEnd: onChangeEnd,
                  ),
                ),
                Text(clockTime(duration), style: _timelineTextStyle),
              ],
            );
          },
        );
      },
    );
  }
}

const _timelineTextStyle = TextStyle(
  fontFamily: 'monospace',
  fontSize: 11,
  fontWeight: FontWeight.w700,
);

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      color: Colors.white,
      icon: Icon(icon),
    );
  }
}

class _TextControl extends StatelessWidget {
  const _TextControl({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black45,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
