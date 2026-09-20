part of '../browse_screens.dart';

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({
    required this.client,
    required this.library,
    required this.onNavigate,
    super.key,
  });

  final PornhubClient client;
  final LocalLibrary library;
  final ValueChanged<int> onNavigate;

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
        _error = _message(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final shown = _filter.isEmpty
        ? _categories
        : _categories
              .where(
                (item) => item.toLowerCase().contains(_filter.toLowerCase()),
              )
              .toList(growable: false);

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          pinned: true,
          toolbarHeight: 72,
          titleSpacing: 16,
          title: TextField(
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
                  label: 'Категория $category',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => VideoGridPage(
                          title: category,
                          category: category,
                          client: widget.client,
                          library: widget.library,
                          onNavigate: widget.onNavigate,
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
                            Container(
                              width: 4,
                              height: 28,
                              decoration: BoxDecoration(
                                color: AppColors.orange,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                category,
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
                );
              }, childCount: shown.length),
            ),
          ),
      ],
    );
  }
}
