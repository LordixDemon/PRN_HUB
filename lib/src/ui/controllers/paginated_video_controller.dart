import '../../data/models.dart';
import 'paged_items_controller.dart';

typedef VideoPageLoader = Future<List<VideoSummary>> Function(int page);

class PaginatedVideoController extends PagedItemsController<VideoSummary> {
  PaginatedVideoController(
    super.loadPage, {
    super.maxConsecutiveDuplicatePages = 1,
  }) : super(idOf: (video) => video.id);

  List<VideoSummary> get videos => items;
}
