import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/local_library.dart';
import '../../data/models.dart';
import '../../data/pornhub_client.dart';
import '../controllers/paginated_video_controller.dart';
import '../widgets/common.dart';

typedef TagVideoOpener =
    void Function(BuildContext context, VideoSummary video);

class TagScreen extends StatefulWidget {
  const TagScreen({
    required this.initialTags,
    required this.client,
    required this.library,
    required this.onOpenVideo,
    super.key,
  });

  final List<String> initialTags;
  final PornhubClient client;
  final LocalLibrary library;
  final TagVideoOpener onOpenVideo;

  @override
  State<TagScreen> createState() => _TagScreenState();
}

class _TagScreenState extends State<TagScreen> {
  final _tagController = TextEditingController();
  final _tagFocus = FocusNode();
  final _scrollController = ScrollController();
  late final PaginatedVideoController _pagination;
  final _selectedTags = <String>[];
  List<String> _allTags = const [];
  CatalogOrder _order = CatalogOrder.featured;
  var _filter = '';
  var _loadedTagPrefix = '';
  var _tagRequest = 0;

  @override
  void initState() {
    super.initState();
    final known = <String>{};
    for (final raw in widget.initialTags) {
      final tag = _normalizeTag(raw);
      if (tag.isNotEmpty && known.add(tag.toLowerCase())) {
        _selectedTags.add(tag);
      }
    }
    _pagination = PaginatedVideoController(
      (page) => widget.client.fetchTaggedVideos(
        tags: _selectedTags,
        page: page,
        order: _order,
      ),
    );
    _scrollController.addListener(_onScroll);
    if (_selectedTags.isNotEmpty) {
      unawaited(_pagination.load(reset: true));
    }
  }

  @override
  void dispose() {
    _pagination.dispose();
    _tagController.dispose();
    _tagFocus.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 700 &&
        _selectedTags.isNotEmpty) {
      unawaited(_pagination.load());
    }
  }

  void _changeFilter(String value) {
    final filter = value.trim();
    setState(() => _filter = filter);
    if (filter.isNotEmpty) unawaited(_loadTags(filter));
  }

  Future<void> _loadTags(String prefix) async {
    final normalized = prefix.trim().toLowerCase();
    if (normalized.isEmpty) return;
    final key = String.fromCharCode(normalized.runes.first);
    if (_loadedTagPrefix == key) return;
    _loadedTagPrefix = key;
    final request = ++_tagRequest;
    try {
      final tags = await widget.client.fetchTags(prefix: key);
      if (mounted && request == _tagRequest) {
        setState(() => _allTags = tags);
      }
    } catch (_) {
      if (request == _tagRequest) _loadedTagPrefix = '';
      // Suggestions are optional; exact tags can still be entered manually.
    }
  }

  void _addTag(String raw) {
    final tag = _normalizeTag(raw);
    if (tag.isEmpty ||
        _selectedTags.any(
          (selected) => selected.toLowerCase() == tag.toLowerCase(),
        )) {
      return;
    }
    setState(() {
      _selectedTags.add(tag);
      _tagController.clear();
      _filter = '';
    });
    _tagFocus.unfocus();
    unawaited(_pagination.load(reset: true));
  }

  void _removeTag(String tag) {
    setState(() => _selectedTags.remove(tag));
    unawaited(_pagination.load(reset: true));
  }

  void _selectOrder(CatalogOrder order) {
    if (_order == order) return;
    setState(() => _order = order);
    unawaited(_pagination.load(reset: true));
  }

  List<String> get _suggestions {
    final query = _filter.toLowerCase();
    if (query.isEmpty) return const [];
    return _allTags
        .where(
          (tag) =>
              tag.toLowerCase().contains(query) &&
              !_selectedTags.any(
                (selected) => selected.toLowerCase() == tag.toLowerCase(),
              ),
        )
        .take(8)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: _pagination,
        builder: (context, _) {
          final videos = _pagination.videos;
          final error = _pagination.error;
          return RefreshIndicator(
            onRefresh: () => _pagination.load(reset: true),
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                const SliverAppBar(pinned: true, title: Text('Теги')),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_selectedTags.isNotEmpty) ...[
                          Wrap(
                            spacing: 7,
                            runSpacing: 7,
                            children: [
                              for (final tag in _selectedTags)
                                InputChip(
                                  label: Text('#$tag'),
                                  onDeleted: () => _removeTag(tag),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                        ],
                        TextField(
                          controller: _tagController,
                          focusNode: _tagFocus,
                          onChanged: _changeFilter,
                          onSubmitted: _addTag,
                          textInputAction: TextInputAction.done,
                          autocorrect: false,
                          decoration: InputDecoration(
                            labelText: 'Добавить тег',
                            hintText: 'Введите название',
                            prefixIcon: const Icon(Icons.tag_rounded),
                            suffixIcon: IconButton(
                              tooltip: 'Добавить тег',
                              onPressed: () => _addTag(_tagController.text),
                              icon: const Icon(Icons.add_rounded),
                            ),
                          ),
                        ),
                        if (_suggestions.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final tag in _suggestions) ...[
                                  ActionChip(
                                    avatar: const Icon(
                                      Icons.add_rounded,
                                      size: 17,
                                    ),
                                    label: Text(tag),
                                    onPressed: () => _addTag(tag),
                                  ),
                                  const SizedBox(width: 7),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_selectedTags.isNotEmpty)
                  SliverToBoxAdapter(
                    child: CatalogOrderSelector(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      selected: _order,
                      onChanged: _selectOrder,
                      featuredLabel: 'Актуальное',
                    ),
                  ),
                if (_selectedTags.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyPanel(
                      icon: Icons.tag_rounded,
                      title: 'Выберите теги',
                      subtitle:
                          'Можно добавить несколько тегов — подборка будет учитывать их вместе.',
                    ),
                  )
                else if (videos.isEmpty && _pagination.loading)
                  const LoadingGridSliver()
                else if (videos.isEmpty && error != null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: RetryPanel(
                      message: _message(error),
                      onRetry: () => unawaited(_pagination.load(reset: true)),
                    ),
                  )
                else if (videos.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyPanel(
                      icon: Icons.search_off_rounded,
                      title: 'Совпадений нет',
                      subtitle:
                          'Уберите один из тегов или измените сортировку.',
                    ),
                  )
                else
                  VideoGridSliver(
                    videos: videos,
                    onTap: (video) => widget.onOpenVideo(context, video),
                  ),
                if (videos.isNotEmpty && _pagination.loading)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
                if (videos.isNotEmpty && error != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      child: OutlinedButton.icon(
                        onPressed: () => unawaited(_pagination.load()),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Повторить загрузку'),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

String _normalizeTag(String raw) => raw.trim().replaceFirst(RegExp(r'^#+'), '');

String _message(Object error) {
  if (error is PornhubClientException) return error.message;
  return 'Не удалось загрузить подборку по тегам.';
}
