part of '../browse_screens.dart';

enum _CategorySegment {
  all('Все'),
  lesbian('Lesbian'),
  gay('Gay'),
  vr('VR');

  const _CategorySegment(this.label);

  final String label;
}

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({
    required this.client,
    required this.library,
    super.key,
  });

  final PornhubClient client;
  final LocalLibrary library;

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen>
    with AutomaticKeepAliveClientMixin {
  final _filterController = TextEditingController();
  List<String> _categories = const [];
  var _loading = true;
  String? _error;
  var _filter = '';
  _CategorySegment _segment = _CategorySegment.all;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.client.fetchCategories();
      if (!mounted) return;
      setState(() {
        _categories = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userErrorMessage(error);
      });
    }
  }

  static bool _matchesSegment(String slug, _CategorySegment segment) {
    final lower = slug.trim().toLowerCase();
    return switch (segment) {
      _CategorySegment.all => true,
      _CategorySegment.lesbian =>
        lower == 'lesbian' || lower.endsWith('-lesbian'),
      _CategorySegment.gay => lower == 'gay' || lower.endsWith('-gay'),
      _CategorySegment.vr =>
        lower == 'vr' ||
            lower == '180-1' ||
            lower == '360-1' ||
            lower == 'virtual-reality-1' ||
            lower == '60fps-1' ||
            lower.startsWith('vr-') ||
            lower.endsWith('-vr'),
    };
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final shown = _categories
        .where(
          (item) =>
              _matchesSegment(item, _segment) &&
              matchesCategoryFilter(item, _filter),
        )
        .toList(growable: false);

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          pinned: true,
          toolbarHeight: 72,
          titleSpacing: 16,
          title: TvMode.of(context)
              ? TvTextEntry(
                  controller: _filterController,
                  hint: 'Фильтр категорий',
                  onSubmitted: (value) =>
                      setState(() => _filter = value.trim()),
                )
              : TextField(
                  controller: _filterController,
                  onChanged: (value) => setState(() => _filter = value.trim()),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Фильтр категорий',
                    prefixIcon: const Icon(Icons.filter_list_rounded),
                    suffixIcon: _filter.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Очистить',
                            onPressed: () {
                              _filterController.clear();
                              setState(() => _filter = '');
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
        ),
        if (!_loading && _error == null && _categories.isNotEmpty)
          SliverToBoxAdapter(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  for (final segment in _CategorySegment.values) ...[
                    TvFocusFrame(
                      child: ChoiceChip(
                        selected: _segment == segment,
                        onSelected: (_) {
                          if (_segment != segment) {
                            setState(() => _segment = segment);
                          }
                        },
                        label: Text(segment.label),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
        if (_loading)
          const SliverFillRemaining(
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: RetryPanel(
              message: _error!,
              onRetry: () => unawaited(_load()),
            ),
          )
        else if (shown.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyPanel(
              icon: Icons.search_off_rounded,
              title: 'Ничего не найдено',
              subtitle: 'Попробуйте более короткое название.',
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220,
                mainAxisExtent: 70,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final category = shown[index];
                return Semantics(
                  button: true,
                  label: 'Категория ${categoryLabel(category)}',
                  child: TvFocusFrame(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => TagScreen(
                            initialCategory: category,
                            initialTags: const [],
                            client: widget.client,
                            library: widget.library,
                            onOpenVideo: (context, video) => openVideoScreen(
                              context,
                              widget.client,
                              widget.library,
                              video,
                            ),
                          ),
                        ),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.graphite,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  categoryLabel(category),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: AppColors.smoke,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }, childCount: shown.length),
            ),
          ),
      ],
    );
  }
}
