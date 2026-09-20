import 'package:flutter_test/flutter_test.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/ui/widgets/native_video_player_utils.dart';

void main() {
  test('selects the highest available quality by default', () {
    const streams = <VideoStream>[
      VideoStream(
        url: 'https://cdn.example/video-720.m3u8',
        quality: '720p',
        height: 720,
        format: 'hls',
      ),
      VideoStream(
        url: 'https://cdn.example/video-1080.m3u8',
        quality: '1080p',
        height: 1080,
        format: 'hls',
      ),
      VideoStream(
        url: 'https://cdn.example/video-240.mp4',
        quality: '240p',
        height: 240,
        format: 'mp4',
      ),
    ];

    expect(selectDefaultVideoStream(streams), same(streams[1]));
  });

  test('requires at least one stream', () {
    expect(
      () => selectDefaultVideoStream(const <VideoStream>[]),
      throwsArgumentError,
    );
  });

  test('player diagnostics do not expose signed URLs', () {
    const stream = VideoStream(
      url: 'https://cdn.example/path/master.m3u8?token=secret',
      quality: '1080p',
      height: 1080,
      format: 'hls',
    );

    expect(
      describeVideoStream(stream),
      'host=cdn.example endpoint=master.m3u8 quality=1080p format=hls',
    );

    final sanitized = sanitizePlayerError(
      Exception('failed https://cdn.example/master.m3u8?token=secret'),
    );
    expect(sanitized, contains('<url>'));
    expect(sanitized, isNot(contains('secret')));
    expect(sanitized, isNot(contains('https://')));
  });
}
