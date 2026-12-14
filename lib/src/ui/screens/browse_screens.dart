import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/tv_mode.dart';
import '../../data/catalog_filters.dart';
import '../../data/local_library.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import '../controllers/paginated_video_controller.dart';
import '../navigation.dart';
import '../widgets/catalog_filter_bar.dart';
import '../widgets/catalog_slivers.dart';
import '../widgets/common.dart';
import '../widgets/tv_focus.dart';
import 'creator_screen.dart';
import 'tag_screen.dart';

part 'browse/categories_screen.dart';
part 'browse/home_screen.dart';
part 'browse/library_screen.dart';
part 'browse/search_screen.dart';

Future<void> _confirmClear(
  BuildContext context, {
  required String title,
  required Future<void> Function() action,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: const Text('Это действие нельзя отменить.'),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Очистить'),
        ),
      ],
    ),
  );
  if (confirmed == true) await action();
}

Widget _settingsBody(
  BuildContext hostContext,
  BuildContext panelContext,
  LocalLibrary library, {
  required bool television,
}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Настройки', style: Theme.of(hostContext).textTheme.headlineSmall),
        const SizedBox(height: 14),
        const Text(
          'Неофициальный клиент. История и закладки хранятся только на устройстве.',
          style: TextStyle(color: AppColors.smoke, height: 1.45),
        ),
        const SizedBox(height: 18),
        TvFocusFrame(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            autofocus: television,
            leading: const Icon(Icons.history_rounded),
            title: const Text('Очистить историю'),
            onTap: () async {
              Navigator.pop(panelContext);
              if (!hostContext.mounted) return;
              await _confirmClear(
                hostContext,
                title: 'Очистить историю?',
                action: library.clearHistory,
              );
            },
          ),
        ),
        TvFocusFrame(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bookmark_remove_outlined),
            title: const Text('Очистить сохранённое'),
            onTap: () async {
              Navigator.pop(panelContext);
              if (!hostContext.mounted) return;
              await _confirmClear(
                hostContext,
                title: 'Очистить сохранённое?',
                action: library.clearFavorites,
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Text('Версия 1.0.0', style: Theme.of(hostContext).textTheme.labelSmall),
      ],
    ),
  );
}

/// App info and local data. On TV it is opened from the sidebar.
void showAppSettings(BuildContext context, LocalLibrary library) =>
    _showSettings(context, library);

void _showSettings(BuildContext context, LocalLibrary library) {
  if (TvMode.of(context)) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          contentPadding: EdgeInsets.zero,
          content: SizedBox(
            width: 520,
            child: _settingsBody(
              context,
              dialogContext,
              library,
              television: true,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Закрыть'),
            ),
          ],
        ),
      ),
    );
    return;
  }

  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) =>
        _settingsBody(context, sheetContext, library, television: false),
  );
}
