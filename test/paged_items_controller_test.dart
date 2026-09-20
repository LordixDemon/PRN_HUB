import 'package:flutter_test/flutter_test.dart';
import 'package:prn_hub/src/ui/controllers/paged_items_controller.dart';

void main() {
  test(
    'generic pagination uses the supplied identity and stops on empty page',
    () async {
      final requestedPages = <int>[];
      final controller = PagedItemsController<_FixtureItem>((page) async {
        requestedPages.add(page);
        return switch (page) {
          1 => const [_FixtureItem('a'), _FixtureItem('b')],
          2 => const [_FixtureItem('b'), _FixtureItem('c')],
          _ => const [],
        };
      }, idOf: (item) => item.key);
      addTearDown(controller.dispose);

      await controller.load();
      await controller.load();
      await controller.load();
      await controller.load();

      expect(controller.items.map((item) => item.key), ['a', 'b', 'c']);
      expect(requestedPages, [1, 2, 3]);
      expect(controller.hasMore, isFalse);
      expect(controller.error, isNull);
    },
  );
}

class _FixtureItem {
  const _FixtureItem(this.key);

  final String key;
}
