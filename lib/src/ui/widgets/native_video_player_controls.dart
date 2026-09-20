part of 'native_video_player.dart';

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
