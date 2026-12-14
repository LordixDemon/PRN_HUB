import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/tv_mode.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import 'common.dart';
import 'tv_focus.dart';

/// Null cancels the dialog; an empty string explicitly removes the category.
Future<String?> showCategoryPicker(
  BuildContext context, {
  required PornhubClient client,
  String? selected,
}) => showDialog<String>(
  context: context,
  builder: (_) => _CategoryPicker(client: client, selected: selected),
);

class _CategoryPicker extends StatefulWidget {
  const _CategoryPicker({required this.client, this.selected});

  final PornhubClient client;
  final String? selected;

  @override
  State<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends State<_CategoryPicker> {
  final _query = TextEditingController();
  final _queryFocus = FocusNode();
  List<String> _categories = const [];
  var _loading = true;
  var _failed = false;
  var _filter = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final categories = await widget.client.fetchCategories();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  void dispose() {
    _query.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _categories
        .where((category) => matchesCategoryFilter(category, _filter))
        .toList();
    return AlertDialog(
      title: const Text('Выбрать категорию'),
      content: SizedBox(
        width: 520,
        height: (MediaQuery.sizeOf(context).height * 0.58).clamp(160.0, 360.0),
        child: Column(
          children: [
            if (TvMode.of(context))
              TvTextEntry(
                controller: _query,
                focusNode: _queryFocus,
                autofocus: true,
                hint: 'Фильтр категорий',
                onSubmitted: (value) => setState(() => _filter = value.trim()),
              )
            else
              TextField(
                controller: _query,
                decoration: const InputDecoration(
                  hintText: 'Фильтр категорий',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (value) => setState(() => _filter = value.trim()),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _failed
                  ? RetryPanel(
                      message: 'Не удалось загрузить категории.',
                      onRetry: _load,
                    )
                  : ListView(
                      children: [
                        TvFocusFrame(
                          child: ListTile(
                            title: const Text('Все категории'),
                            selected: widget.selected == null,
                            onTap: () => Navigator.pop(context, ''),
                          ),
                        ),
                        if (shown.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('Ничего не найдено'),
                          ),
                        for (final category in shown)
                          TvFocusFrame(
                            child: ListTile(
                              title: Text(categoryLabel(category)),
                              selected: category == widget.selected,
                              trailing: category == widget.selected
                                  ? const Icon(Icons.check_rounded)
                                  : null,
                              onTap: () => Navigator.pop(context, category),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
      ],
    );
  }
}
