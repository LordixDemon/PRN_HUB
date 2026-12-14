import 'package:material_ui/material_ui.dart';

import '../data/local_library.dart';
import '../data/models.dart';
import '../data/pornhub_client.dart';
import 'screens/video_screen.dart';

void openVideoScreen(
  BuildContext context,
  PornhubClient client,
  LocalLibrary library,
  VideoSummary video, {
  bool replace = false,
  bool preferShortDetails = false,
}) {
  final route = MaterialPageRoute<void>(
    builder: (_) => VideoScreen(
      summary: video,
      client: client,
      library: library,
      preferShortDetails: preferShortDetails,
    ),
  );
  if (replace) {
    Navigator.of(context).pushReplacement(route);
  } else {
    Navigator.of(context).push(route);
  }
}

String userErrorMessage(
  Object error, {
  String fallback = 'Что-то пошло не так. Повторите попытку.',
}) {
  if (error is PornhubClientException) return error.message;
  return fallback;
}
