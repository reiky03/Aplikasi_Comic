import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:aplikasi_komik/sources/adaptive_source.dart';
import 'package:aplikasi_komik/sources/genre_extractor.dart';
import 'package:aplikasi_komik/sources/madara_source.dart';
import 'package:aplikasi_komik/sources/manga_source.dart';
import 'package:aplikasi_komik/sources/mangathemesia_source.dart';
import 'package:aplikasi_komik/sources/natsuid_source.dart';
import 'package:aplikasi_komik/sources/shinigami_source.dart';
import 'package:aplikasi_komik/sources/universal_html_source.dart';

void main() {
  group('genre_extractor', () {
    test('ekstrak checkbox, select option, dan link genre sambil buang noise', () {
      final doc = html_parser.parse('''
        <html><body>
          <form class="filters">
            <ul class="genrez">
              <li><input type="checkbox" id="g-1" name="genre[]" value="murim"><label for="g-1">Murim (42)</label></li>
              <li><input type="checkbox" id="g-2" name="genre[]" value="cultivation"><label for="g-2">Cultivation [18]</label></li>
              <li><input type="checkbox" id="g-3" name="genre[]" value="all"><label for="g-3">All Genres</label></li>
            </ul>
            <select name="genre">
              <option value="">Pilih Genre</option>
              <option value="wuxia">Wuxia</option>
            </select>
          </form>
          <div class="genre-list">
            <a href="/genres/isekai/">Isekai</a>
            <a href="/genres/action/">Action</a>
            <a href="/genres/action/">Action</a>
          </div>
        </body></html>
      ''');

      final extracted = extractGenresFromDocument(
        doc,
        baseUri: Uri.parse('https://example.test'),
      );

      expect(
        extracted.map((g) => g.name).toList(),
        ['Action', 'Cultivation', 'Isekai', 'Murim', 'Wuxia'],
      );
      expect(
        extracted.firstWhere((g) => g.name == 'Murim').slug,
        'murim',
      );
      expect(
        extracted.firstWhere((g) => g.name == 'Cultivation').slug,
        'cultivation',
      );
    });

    test('extractGenresFromJson mendukung format array maupun nested data', () {
      final parsed = extractGenresFromJson({
        'data': [
          {'name': 'Action', 'slug': 'action'},
          {'title': 'Slice of Life (12)', 'id': 99},
          {'name': 'All'},
        ],
      });
      expect(parsed.map((g) => g.name).toList(), ['Action', 'Slice of Life']);
      expect(parsed.last.slug, '99');
    });
  });

  group('fetchAvailableGenres & genre-aware search', () {
    test('MangaThemesiaSource cache genre dari catalog & buka arsip genre langsung', () async {
      var catalogCalls = 0;
      final requestedUrls = <String>[];
      final client = MockClient((req) async {
        requestedUrls.add(req.url.toString());
        if (req.url.path == '/manga/' && req.url.queryParameters['title'] == '') {
          catalogCalls++;
          return http.Response('''
            <div class="filters">
              <ul class="genrez">
                <li><input type="checkbox" id="m" name="genre[]" value="murim-id"><label for="m">Murim</label></li>
                <li><input type="checkbox" id="r" name="genre[]" value="regression"><label for="r">Regression</label></li>
              </ul>
            </div>
            <div class="listupd"><div class="bs"><div class="bsx">
              <a href="/manga/nano-machine/" title="Nano Machine"><img src="/nano.jpg"></a>
            </div></div></div>
          ''', 200);
        }
        if (req.url.path == '/genres/murim-id/') {
          return http.Response('''
            <div class="listupd"><div class="bs"><div class="bsx">
              <a href="/manga/return-mount-hua/" title="Return of Mount Hua"><img src="/hua.jpg"></a>
            </div></div></div>
          ''', 200);
        }
        return http.Response('not found', 404);
      });

      final src = MangaThemesiaSource(
        name: 'Themesia',
        baseUrl: 'https://themesia.test',
        client: client,
      );

      final pop = await src.fetchPopular(1);
      expect(pop.mangas.single.title, 'Nano Machine');

      // Mengambil genre TIDAK perlu HTTP request tambahan karena sudah ter-cache
      // dari HTML fetchPopular(1).
      final genres = await src.fetchAvailableGenres();
      expect(genres, ['Murim', 'Regression']);
      expect(catalogCalls, 1);

      // Saat search menggunakan genre persis dari situs, langsung buka /genres/murim-id/
      final search = await src.fetchSearch('Murim', 1);
      expect(search.mangas.single.title, 'Return of Mount Hua');
      expect(requestedUrls.any((u) => u.contains('/genres/murim-id/')), isTrue);
    });

    test('MadaraSource membaca WP REST wp-manga-genre dan filter arsip', () async {
      final requestedUrls = <String>[];
      final client = MockClient((req) async {
        requestedUrls.add(req.url.toString());
        if (req.url.path == '/wp-json/wp/v2/wp-manga-genre') {
          return http.Response(
            jsonEncode([
              {'id': 5, 'name': 'Villainess', 'slug': 'villainess-kr'},
              {'id': 6, 'name': 'Action', 'slug': 'action'},
            ]),
            200,
          );
        }
        if (req.url.path == '/manga-genre/villainess-kr/') {
          return http.Response('''
            <div class="page-item-detail">
              <div class="item-thumb"><a href="/manga/death-is-only-ending/"><img src="/d.jpg"></a></div>
              <div class="post-title"><h3><a href="/manga/death-is-only-ending/">Villains Are Destined</a></h3></div>
            </div>
          ''', 200);
        }
        return http.Response('not found', 404);
      });

      final src = MadaraSource(
        name: 'Madara',
        baseUrl: 'https://madara.test',
        client: client,
      );
      final genres = await src.fetchAvailableGenres();
      expect(genres, ['Action', 'Villainess']);

      final byGenre = await src.fetchSearch('Villainess', 1);
      expect(byGenre.mangas.single.title, 'Villains Are Destined');
      expect(requestedUrls.any((u) => u.contains('/manga-genre/villainess-kr/')), isTrue);
    });

    test('NatsuIdSource mengambil /wp-json/wp/v2/genre dan filter via genre term ID', () async {
      final requestedUrls = <String>[];
      final client = MockClient((req) async {
        requestedUrls.add(req.url.toString());
        if (req.url.path == '/wp-json/wp/v2/genre') {
          return http.Response(
            jsonEncode([
              {'id': 42, 'name': 'Seinen', 'slug': 'seinen'},
              {'id': 11, 'name': 'Fantasy', 'slug': 'fantasy'},
            ]),
            200,
          );
        }
        if (req.url.path == '/wp-json/wp/v2/manga' &&
            req.url.queryParameters['genre'] == '42') {
          return http.Response(
            jsonEncode([
              {
                'id': 777,
                'slug': 'berserk',
                'title': {'rendered': 'Berserk'},
              },
            ]),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final src = NatsuIdSource(
        name: 'Ikiru',
        baseUrl: 'https://natsu.test',
        client: client,
      );
      final genres = await src.fetchAvailableGenres();
      expect(genres, ['Fantasy', 'Seinen']);

      final filtered = await src.fetchSearch('Seinen', 1);
      expect(filtered.mangas.single.title, 'Berserk');
      expect(requestedUrls.any((u) => u.contains('genre=42')), isTrue);
    });

    test('ShinigamiSource mengambil /v1/genre/list', () async {
      final client = MockClient((req) async {
        if (req.url.path == '/v1/genre/list') {
          return http.Response(
            jsonEncode({
              'data': [
                {'name': 'Comedy', 'slug': 'comedy'},
                {'name': 'Action', 'slug': 'action'},
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      });

      final src = ShinigamiSource(client: client);
      final genres = await src.fetchAvailableGenres();
      expect(genres, ['Action', 'Comedy']);
    });

    test('UniversalHtmlSource mengekstrak genre situs dari homepage & cache HTML', () async {
      var homeCalls = 0;
      final client = MockClient((req) async {
        if (req.url.path == '/') {
          homeCalls++;
          return http.Response('''
            <html><body>
              <nav>
                <a href="/genre/overpowered/">Overpowered</a>
                <a href="/genre/magic/">Magic</a>
              </nav>
            </body></html>
          ''', 200);
        }
        return http.Response('not found', 404);
      });

      final src = UniversalHtmlSource(
        name: 'CustomSite',
        baseUrl: 'https://custom.test',
        client: client,
      );
      final genres = await src.fetchAvailableGenres();
      expect(genres, ['Magic', 'Overpowered']);
      // Panggilan kedua memakai _cachedGenres tanpa request HTTP ulang
      final cachedAgain = await src.fetchAvailableGenres();
      expect(cachedAgain, ['Magic', 'Overpowered']);
      expect(homeCalls, 1);
    });

    test('AdaptiveSource mendelegasikan fetchAvailableGenres ke strategi yang berhasil', () async {
      final adaptive = AdaptiveSource(
        name: 'AdaptTest',
        baseUrl: 'https://adapt.test',
        strategies: [
          _NoGenreSource(),
          _WithGenreSource(const ['Mecha', 'Sci-Fi']),
        ],
      );

      final genres = await adaptive.fetchAvailableGenres();
      expect(genres, ['Mecha', 'Sci-Fi']);
    });
  });
}

class _NoGenreSource implements MangaSource {
  @override
  String get baseUrl => 'https://nogenre.test';
  @override
  String get name => 'NoGenre';
  @override
  Future<List<SourceChapter>> fetchChapterList(String mangaUrl) async => [];
  @override
  Future<SourceMangaPage> fetchLatest(int page) async =>
      const SourceMangaPage(mangas: [], hasNextPage: false);
  @override
  Future<SourceMangaDetails> fetchMangaDetails(String mangaUrl) async =>
      const SourceMangaDetails();
  @override
  Future<List<SourcePage>> fetchPageList(String chapterUrl) async => [];
  @override
  Future<SourceMangaPage> fetchPopular(int page) async =>
      const SourceMangaPage(mangas: [], hasNextPage: false);
  @override
  Future<SourceMangaPage> fetchSearch(String query, int page) async =>
      const SourceMangaPage(mangas: [], hasNextPage: false);
}

class _WithGenreSource extends _NoGenreSource implements GenreCatalogSource {
  _WithGenreSource(this.genres);
  final List<String> genres;

  @override
  Future<List<String>> fetchAvailableGenres() async => genres;
}
