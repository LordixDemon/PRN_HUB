import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';
import '../../core/tv_mode.dart';
import '../../data/catalog_filters.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import 'category_picker.dart';
import 'tv_focus.dart';

/// Opens a Phone modal bottom sheet or TV dialog matching Pornhub's catalog
/// filters (time period, duration, production, HD only, category & exclusion).
Future<CatalogFilters?> showCatalogFiltersDialog(
  BuildContext context, {
  required CatalogFilters current,
  required PornhubClient client,
  bool allowCategoryPick = false,
}) {
  if (TvMode.of(context)) {
    return showDialog<CatalogFilters>(
      context: context,
      builder: (_) => _CatalogFiltersPanel(
        initial: current,
        client: client,
        allowCategoryPick: allowCategoryPick,
        television: true,
      ),
    );
  }
  return showModalBottomSheet<CatalogFilters>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _CatalogFiltersPanel(
      initial: current,
      client: client,
      allowCategoryPick: allowCategoryPick,
      television: false,
    ),
  );
}

/// Compact removable chips displaying active extra filters (period, duration,
/// production, HD, excluded category). Renders nothing when none are active.
class ActiveExtraFilterChips extends StatelessWidget {
  const ActiveExtraFilterChips({
    required this.filters,
    required this.onChanged,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 8),
    super.key,
  });

  final CatalogFilters filters;
  final ValueChanged<CatalogFilters> onChanged;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tv = TvMode.of(context);
    final chips = <Widget>[
      if (filters.hasExplicitPeriod)
        _removableChip(
          tv: tv,
          label: 'Период: ${filters.period!.label}',
          onRemove: () => onChanged(filters.copyWith(period: null)),
        ),
      if (filters.duration != CatalogDuration.any)
        _removableChip(
          tv: tv,
          label: filters.duration.label,
          onRemove: () =>
              onChanged(filters.copyWith(duration: CatalogDuration.any)),
        ),
      if (filters.production != CatalogProduction.all)
        _removableChip(
          tv: tv,
          label: filters.production.label,
          onRemove: () =>
              onChanged(filters.copyWith(production: CatalogProduction.all)),
        ),
      if (filters.hdOnly)
        _removableChip(
          tv: tv,
          label: 'Только HD',
          onRemove: () => onChanged(filters.copyWith(hdOnly: false)),
        ),
      if (filters.excludedCategory != null)
        _removableChip(
          tv: tv,
          label: 'Без: ${categoryLabel(filters.excludedCategory!)}',
          onRemove: () => onChanged(filters.copyWith(excludedCategory: null)),
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Wrap(spacing: 8, runSpacing: 8, children: chips),
    );
  }

  Widget _removableChip({
    required bool tv,
    required String label,
    required VoidCallback onRemove,
  }) {
    return TvFocusFrame(
      child: InputChip(
        label: Text(label),
        avatar: tv ? const Icon(Icons.close_rounded, size: 16) : null,
        onPressed: tv ? onRemove : null,
        onDeleted: tv ? null : onRemove,
      ),
    );
  }
}

class _CatalogFiltersPanel extends StatefulWidget {
  const _CatalogFiltersPanel({
    required this.initial,
    required this.client,
    required this.allowCategoryPick,
    required this.television,
  });

  final CatalogFilters initial;
  final PornhubClient client;
  final bool allowCategoryPick;
  final bool television;

  @override
  State<_CatalogFiltersPanel> createState() => _CatalogFiltersPanelState();
}

class _CatalogFiltersPanelState extends State<_CatalogFiltersPanel> {
  late CatalogFilters _draft;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
  }

  bool get _hasResettable =>
      _draft.activeExtraFilterCount > 0 ||
      (widget.allowCategoryPick && _draft.category != null);

  void _resetDraft() {
    setState(
      () => _draft = _draft.copyWith(
        category: widget.allowCategoryPick ? null : _draft.category,
        period: null,
        production: CatalogProduction.all,
        duration: CatalogDuration.any,
        hdOnly: false,
        excludedCategory: null,
      ),
    );
  }

  Future<void> _pickCategory({required bool exclude}) async {
    final picked = await showCategoryPicker(
      context,
      client: widget.client,
      selected: exclude ? _draft.excludedCategory : _draft.category,
    );
    if (!mounted || picked == null) return;
    final next = picked.isEmpty ? null : picked;
    setState(() {
      _draft = exclude
          ? _draft.copyWith(excludedCategory: next)
          : _draft.copyWith(category: next);
    });
  }

  Widget _buildBody() {
    final showPeriod = _draft.order.supportsPeriod;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showPeriod) ...[
          const _SectionLabel('Период'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final period in CatalogPeriod.values)
                TvFocusFrame(
                  child: ChoiceChip(
                    label: Text(period.label),
                    selected:
                        (_draft.period ?? CatalogPeriod.month) == period &&
                        (_draft.period != null ||
                            _draft.order == CatalogOrder.topRated),
                    onSelected: (_) => setState(
                      () => _draft = _draft.copyWith(period: period),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        const _SectionLabel('Длительность'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final duration in CatalogDuration.values)
              TvFocusFrame(
                child: ChoiceChip(
                  label: Text(duration.label),
                  selected: _draft.duration == duration,
                  onSelected: (_) => setState(
                    () => _draft = _draft.copyWith(duration: duration),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        const _SectionLabel('Производство'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final production in CatalogProduction.values)
              TvFocusFrame(
                child: ChoiceChip(
                  label: Text(production.label),
                  selected: _draft.production == production,
                  onSelected: (_) => setState(
                    () => _draft = _draft.copyWith(production: production),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        const _SectionLabel('Качество'),
        TvFocusFrame(
          child: FilterChip(
            label: const Text('Только HD'),
            selected: _draft.hdOnly,
            onSelected: (selected) =>
                setState(() => _draft = _draft.copyWith(hdOnly: selected)),
          ),
        ),
        const SizedBox(height: 14),
        if (widget.allowCategoryPick) ...[
          const _SectionLabel('Категория'),
          TvFocusFrame(
            child: OutlinedButton.icon(
              onPressed: () => _pickCategory(exclude: false),
              icon: const Icon(Icons.grid_view_rounded),
              label: Text(
                _draft.category == null
                    ? 'Все категории'
                    : categoryLabel(_draft.category!),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        const _SectionLabel('Исключить категорию'),
        TvFocusFrame(
          child: OutlinedButton.icon(
            onPressed: () => _pickCategory(exclude: true),
            icon: const Icon(Icons.block_rounded),
            label: Text(
              _draft.excludedCategory == null
                  ? 'Не исключать'
                  : 'Без: ${categoryLabel(_draft.excludedCategory!)}',
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.television) {
      return AlertDialog(
        title: const Text('Фильтры каталога'),
        scrollable: true,
        content: SizedBox(width: 520, child: _buildBody()),
        actions: [
          if (_hasResettable)
            TextButton(onPressed: _resetDraft, child: const Text('Сбросить')),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _draft),
            child: const Text('Применить'),
          ),
        ],
      );
    }

    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Фильтры каталога',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (_hasResettable)
                  TextButton(
                    onPressed: _resetDraft,
                    child: const Text('Сбросить'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildBody(),
              ),
            ),
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Отмена'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, _draft),
                    child: const Text('Применить'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: AppColors.smoke,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
