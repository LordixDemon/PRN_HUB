import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:prn_hub/src/data/models.dart';
import 'package:prn_hub/src/data/pornhub_client.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('live original viewer contract', (_) async {
    final client = PornhubClient();
    addTearDown(client.close);

    final newest = await client.fetchVideos(order: CatalogOrder.newest);
    expect(newest, isNotEmpty);
    expect(
      newest.every(
        (video) =>
            video.title.trim().toLowerCase() != 'просмотрено' &&
            video.thumbnailUrl.startsWith('https://') &&
            Uri.parse(video.thumbnailUrl).host != 'pix-cdn77.phncdn.com',
      ),
      isTrue,
    );

    final shorts = await client.fetchShorts();
    expect(shorts, isNotEmpty);
    expect(shorts.first.pageUrl, contains('viewkey='));
    final shortDetails = await client.fetchVideoDetails(shorts.first);
    expect(shortDetails.streams, isNotEmpty);
    expect(shortDetails.streams.last.height, greaterThan(0));

    const creator = CreatorSummary(
      name: 'Madelaine Rousset',
      pageUrl: 'https://rt.pornhub.com/model/madelaine-rousset',
      kind: 'model',
    );
    final profile = await client.fetchCreatorProfile(creator);
    expect(profile.creator.name.toLowerCase(), contains('madelaine'));
    expect(profile.videosUrl, contains('/model/madelaine-rousset'));

    final creatorVideos = await client.fetchCreatorVideos(profile);
    expect(creatorVideos, isNotEmpty);
    expect(creatorVideos.every((video) => video.pageUrl.isNotEmpty), isTrue);

    final albums = await client.fetchCreatorPhotoAlbums(profile);
    expect(albums, isNotEmpty);
    var photos = <PhotoItem>[];
    for (final album in albums.take(5)) {
      photos = await client.fetchAlbumPhotos(album);
      if (photos.isNotEmpty) break;
    }
    expect(photos, isNotEmpty);
    final fullPhoto = await client.fetchPhotoDetails(photos.first);
    expect(fullPhoto.imageUrl, startsWith('https://'));

    const reportedVideo = VideoSummary(
      id: '684c544e1f724',
      title: 'Reported album fixture',
      pageUrl: 'https://rt.pornhub.com/view_video.php?viewkey=684c544e1f724',
      thumbnailUrl: '',
      duration: '',
      views: 0,
      rating: 0,
      ratingCount: 0,
      publishDate: '',
      tags: [],
      categories: [],
      performers: [],
    );
    final reportedDetails = await client.fetchVideoDetails(reportedVideo);
    final reportedCreator = reportedDetails.creator;
    expect(reportedCreator, isNotNull);
    expect(reportedCreator!.name.toLowerCase(), contains('acarrino'));
    final reportedProfile = await client.fetchCreatorProfile(reportedCreator);
    final reportedAlbums = await client.fetchCreatorPhotoAlbums(
      reportedProfile,
    );
    expect(reportedAlbums, isNotEmpty);
    var reportedPhotos = <PhotoItem>[];
    for (final album in reportedAlbums.take(5)) {
      reportedPhotos = await client.fetchAlbumPhotos(album);
      if (reportedPhotos.length > 1) break;
    }
    expect(reportedPhotos.length, greaterThan(1));
    expect(
      reportedPhotos.every(
        (photo) =>
            photo.pageUrl.contains('/photo/') &&
            photo.thumbnailUrl.startsWith('https://'),
      ),
      isTrue,
    );

    final jTags = await client.fetchTags(prefix: 'joi');
    final sTags = await client.fetchTags(prefix: 'solo');
    expect(jTags, contains('joi'));
    expect(sTags, contains('solo'));
    final tagged = await client.fetchTaggedVideos(tags: const ['joi', 'solo']);
    expect(tagged, isNotEmpty);
    expect(
      tagged.every(
        (video) =>
            video.tags.isEmpty ||
            ({
              for (final tag in video.tags) tag.toLowerCase(),
            }.containsAll(const {'joi', 'solo'})),
      ),
      isTrue,
    );
  }, timeout: const Timeout(Duration(minutes: 3)));
}
