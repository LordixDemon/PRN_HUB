import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../data/local_library.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import '../controllers/paginated_video_controller.dart';
import '../widgets/app_navigation_bar.dart';
import '../widgets/common.dart';
import 'video_screen.dart';

part 'browse/categories_screen.dart';
part 'browse/home_screen.dart';
part 'browse/library_screen.dart';
part 'browse/search_screen.dart';
part 'browse/video_grid_page.dart';

void _openVideo(
  BuildContext context,
  PornhubClient client,
  LocalLibrary library,
  VideoSummary video,
) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          VideoScreen(summary: video, client: client, library: library),
    ),
  );
}

String _message(Object error) {
  if (error is PornhubClientException) return error.message;
  return 'Что-то пошло не так. Повторите попытку.';
}

int _durationSeconds(String raw) {
  final parts = raw.split(':').map(int.tryParse).toList();
  if (parts.any((item) => item == null)) return 0;
  if (parts.length == 3) {
    return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
  }
  if (parts.length == 2) return parts[0]! * 60 + parts[1]!;
  return int.tryParse(raw) ?? 0;
}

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

void _showSettings(BuildContext context, LocalLibrary library) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Настройки', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 14),
          const Text(
            'Неофициальный клиент. Каталог и медиапотоки запрашиваются напрямую с сайта; приложение хранит только локальную историю и сохранённые ролики.',
            style: TextStyle(color: AppColors.smoke, height: 1.45),
          ),
          const SizedBox(height: 18),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.history_rounded),
            title: const Text('Очистить историю'),
            onTap: () async {
              Navigator.pop(sheetContext);
              if (!context.mounted) return;
              await _confirmClear(
                context,
                title: 'Очистить историю?',
                action: library.clearHistory,
              );
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bookmark_remove_outlined),
            title: const Text('Очистить сохранённое'),
            onTap: () async {
              Navigator.pop(sheetContext);
              if (!context.mounted) return;
              await _confirmClear(
                context,
                title: 'Очистить сохранённое?',
                action: library.clearFavorites,
              );
            },
          ),
          const SizedBox(height: 8),
          Text('Версия 1.0.0', style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    ),
  );
}
