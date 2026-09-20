import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:prn_hub/src/app.dart';
import 'package:prn_hub/src/core/app_theme.dart';
import 'package:prn_hub/src/data/local_library.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';
import 'package:prn_hub/src/ui/screens/browse_screens.dart';
import 'package:prn_hub/src/ui/widgets/app_navigation_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('app opens directly into the native catalog', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final library = await LocalLibrary.load();
    final client = _FakeClient();

    await tester.pumpWidget(PrnHubApp(client: client, library: library));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(CategoriesScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(SearchScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(LibraryScreen, skipOffstage: false), findsOneWidget);
    expect(find.text('PRN HUB', findRichText: true), findsNothing);
    expect(find.text('Смотреть сейчас'), findsNothing);
    expect(find.text('Главная'), findsOneWidget);
    expect(find.text('Категории'), findsOneWidget);
    expect(find.text('Shorts'), findsOneWidget);
    expect(find.text('Поиск'), findsOneWidget);
    expect(find.text('Моё'), findsOneWidget);
    expect(find.textContaining('18'), findsNothing);
    final homeAppBar = tester.widget<SliverAppBar>(
      find.byType(SliverAppBar).first,
    );
    expect(homeAppBar.pinned, isTrue);
    expect(homeAppBar.floating, isFalse);

    await tester.tap(find.text('Shorts'));
    await tester.pumpAndSettle();
    expect(find.text('Shorts пока нет'), findsOneWidget);
    expect(find.text('Shorts'), findsOneWidget);

    await tester.tap(find.text('Поиск'));
    await tester.pumpAndSettle();
    expect(find.text('Название, тег или автор'), findsOneWidget);
    expect(find.text('Поиск'), findsOneWidget);

    await tester.tap(find.text('Категории'));
    await tester.pumpAndSettle();
    expect(find.text('Фильтр категорий'), findsOneWidget);
    expect(find.text('Категории'), findsOneWidget);

    await tester.tap(find.text('Моё'));
    await tester.pumpAndSettle();
    expect(find.text('Моё'), findsOneWidget);
  });

  testWidgets('category page keeps the app navigation bar', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final library = await LocalLibrary.load();
    final client = _FakeClient();
    var selectedDestination = -1;
    addTearDown(() {
      client.close();
      library.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: VideoGridPage(
          title: 'fixture-category',
          category: 'fixture-category',
          client: client,
          library: library,
          onNavigate: (value) => selectedDestination = value,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final navigation = tester.widget<AppNavigationBar>(
      find.byType(AppNavigationBar),
    );
    expect(navigation.selectedIndex, 1);
    await tester.tap(find.text('Поиск'));
    await tester.pumpAndSettle();
    expect(selectedDestination, 3);
  });
}

class _FakeClient extends PornhubClient {
  _FakeClient()
    : super(httpClient: MockClient((_) async => http.Response('{}', 200)));

  @override
  Future<List<VideoSummary>> fetchVideos({
    int page = 1,
    String? query,
    String? category,
    CatalogOrder order = CatalogOrder.featured,
    String? period,
  }) async {
    return const [];
  }

  @override
  Future<List<String>> fetchCategories() async => const [];

  @override
  Future<List<VideoSummary>> fetchShorts({int page = 1}) async => const [];
}
