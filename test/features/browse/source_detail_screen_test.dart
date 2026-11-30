import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:aplikasi_komik/data/models.dart';
import 'package:aplikasi_komik/data/sources_state.dart';
import 'package:aplikasi_komik/features/browse/source_detail_screen.dart';
import 'package:aplikasi_komik/features/detail/comic_detail_screen.dart';
import 'package:aplikasi_komik/sources/manga_source.dart';

void main() {
  Comic comic(String id, String title) =>
      Comic(id: id, title: title, src: 'Source', hue: 10, ch: 0);

  test('pagination mempertahankan urutan dan membuang ID duplikat', () {
    final merged = mergeDiscoverResults(
      [comic('a', 'A'), comic('b', 'B')],
      [comic('b', 'B duplikat'), comic('c', 'C')],
    );

    expect(merged.map((item) => item.id), ['a', 'b', 'c']);
    expect(merged[1].title, 'B');
  });

  group('computeSourceSearchQuery', () {
    test('mengembalikan text bersih jika genre null atau kosong', () {
      expect(
        computeSourceSearchQuery(text: '  Solo Leveling  ', genre: null),
        'Solo Leveling',
      );
      expect(
        computeSourceSearchQuery(text: 'Solo Leveling', genre: ''),
        'Solo Leveling',
      );
      expect(
        computeSourceSearchQuery(text: 'Solo Leveling', genre: '   '),
        'Solo Leveling',
      );
    });

    test('mengembalikan genre jika text kosong', () {
      expect(
        computeSourceSearchQuery(text: '', genre: 'Action'),
        'Action',
      );
      expect(
        computeSourceSearchQuery(text: '   ', genre: '  Romance  '),
        'Romance',
      );
    });

    test('menggabungkan text dan genre jika keduanya ada', () {
      expect(
        computeSourceSearchQuery(text: 'Leveling', genre: 'Action'),
        'Leveling Action',
      );
    });

    test('tidak menduplikasi genre jika text sudah mengandung genre tersebut', () {
      expect(
        computeSourceSearchQuery(text: 'Isekai Fantasy', genre: 'Fantasy'),
        'Isekai Fantasy',
      );
      expect(
        computeSourceSearchQuery(text: 'action hero', genre: 'Action'),
        'action hero',
      );
    });

    test('mengembalikan string kosong jika keduanya kosong', () {
      expect(
        computeSourceSearchQuery(text: '', genre: null),
        '',
      );
      expect(
        computeSourceSearchQuery(text: '   ', genre: '   '),
        '',
      );
    });
  });

  group('Widget UI Genre & Filter Mihon', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets(
      'SourceDetailScreen merender quick genre, active filter, dan bottom sheet tanpa error',
      (tester) async {
        const fallback = ComicSource(
          id: 'demo-src',
          name: 'Demo Sumber',
          url: 'https://demo.invalid',
          lang: 'ID',
          hue: 200,
        );

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: SourceDetailScreen(
                sourceId: 'demo-src',
                fallbackSource: fallback,
                initialGenre: 'Romance',
                initialTab: SourceDiscoverTab.search,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Indikator filter aktif muncul
        expect(find.text('Filter aktif: '), findsOneWidget);
        expect(find.text('Romance'), findsWidgets);
        expect(find.text('Hapus filter'), findsOneWidget);

        // Buka Filter Bottom Sheet
        await tester.tap(find.byIcon(LucideIcons.slidersHorizontal));
        await tester.pumpAndSettle();

        expect(find.text('Filter Genre · Demo Sumber'), findsOneWidget);
        expect(find.text('PILIH GENRE'), findsOneWidget);

        // Ketik di search bar genre sheet
        final sheetSearchField = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.hintText?.contains('Cari genre') ?? false),
        );
        expect(sheetSearchField, findsOneWidget);
        await tester.enterText(sheetSearchField, 'Isekai');
        await tester.pump();

        expect(find.text('Isekai'), findsWidgets);

        // Pilih Isekai lalu tekan Terapkan
        await tester.tap(find.text('Isekai').last);
        await tester.pump();
        await tester.tap(find.text('Terapkan Filter: Isekai'));
        await tester.pumpAndSettle();

        // Filter aktif berubah ke Isekai tanpa error
        expect(find.text('Filter aktif: '), findsOneWidget);
        expect(find.text('Isekai'), findsWidgets);
      },
    );

    testWidgets(
      'ComicDetailScreen menampilkan genre chip interaktif',
      (tester) async {
        const comic = Comic(
          id: 'demo-comic',
          title: 'Solo Demo',
          src: 'DemoSrc',
          hue: 180,
          ch: 10,
        );

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: ComicDetailScreen(comic: comic),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Action'), findsOneWidget);
        expect(find.text('Fantasy'), findsOneWidget);
        expect(find.text('Drama'), findsOneWidget);

        // Tap genre chip pada comic demo menampilkan toast tanpa crash
        await tester.tap(find.text('Action'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Mencari komik bergenre Action...'), findsOneWidget);

        // Bersihkan timer toast
        await tester.pump(const Duration(milliseconds: 3000));
      },
    );

    testWidgets(
      'SourceDetailScreen menampilkan daftar genre dinamis sesuai web sumber',
      (tester) async {
        const fallback = ComicSource(
          id: 'web-src',
          name: 'Web Komik Asli',
          url: 'https://webkomik.invalid',
          lang: 'ID',
          hue: 160,
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: SourceDetailScreen(
                sourceId: 'web-src',
                fallbackSource: fallback,
                debugMatchedSource: _FakeWebsiteGenreSource(),
              ),
            ),
          ),
        );
        // Tunggu fetchPopular + fetchAvailableGenres selesai
        await tester.pumpAndSettle();

        // Quick bar menampilkan genre unik dari web tersebut, bukan cuma list standar
        expect(find.text('Cultivation'), findsOneWidget);
        expect(find.text('Murim'), findsOneWidget);
        expect(find.text('Regression'), findsOneWidget);
        expect(find.text('Villainess'), findsNothing);

        // Buka Filter Bottom Sheet -> menampilkan badge "Sesuai web (3)"
        await tester.tap(find.byIcon(LucideIcons.slidersHorizontal));
        await tester.pumpAndSettle();

        expect(find.text('Sesuai web (3)'), findsOneWidget);
        expect(find.text('Cultivation'), findsWidgets);
        expect(find.text('Murim'), findsWidgets);
        expect(find.text('Regression'), findsWidgets);
        expect(find.text('Villainess'), findsNothing);
      },
    );
  });

  group('computeDisplayGenreCatalog & computeQuickGenres', () {
    test('memprioritaskan genre website jika ada dan fallback ke standar jika kosong', () {
      expect(
        computeDisplayGenreCatalog(
          websiteGenres: const ['Murim', 'Cultivation', 'Action'],
          fallbackGenres: const ['Isekai', 'Villainess'],
          selectedGenre: 'Action',
        ),
        ['Action', 'Cultivation', 'Murim'],
      );
      expect(
        computeDisplayGenreCatalog(
          websiteGenres: const [],
          fallbackGenres: const ['Isekai', 'Romance'],
          selectedGenre: 'CustomTag',
        ),
        ['CustomTag', 'Isekai', 'Romance'],
      );
      expect(
        computeQuickGenres(
          websiteGenres: const ['Cultivation', 'Action', 'Murim'],
          fallbackQuickGenres: const ['Action', 'Romance', 'Fantasy'],
          selectedGenre: 'Murim',
        ),
        ['Murim', 'Action', 'Cultivation'],
      );
    });
  });
}

class _FakeWebsiteGenreSource implements MangaSource, GenreCatalogSource {
  @override
  String get baseUrl => 'https://webkomik.invalid';

  @override
  String get name => 'Web Komik Asli';

  @override
  Future<List<String>> fetchAvailableGenres() async =>
      const ['Cultivation', 'Murim', 'Regression'];

  @override
  Future<SourceMangaPage> fetchPopular(int page) async => const SourceMangaPage(
    mangas: [SourceManga(url: '/manga/demo', title: 'Demo Komik')],
    hasNextPage: false,
  );

  @override
  Future<SourceMangaPage> fetchLatest(int page) async =>
      const SourceMangaPage(mangas: [], hasNextPage: false);

  @override
  Future<SourceMangaPage> fetchSearch(String query, int page) async =>
      const SourceMangaPage(mangas: [], hasNextPage: false);

  @override
  Future<SourceMangaDetails> fetchMangaDetails(String mangaUrl) async =>
      const SourceMangaDetails();

  @override
  Future<List<SourceChapter>> fetchChapterList(String mangaUrl) async => [];

  @override
  Future<List<SourcePage>> fetchPageList(String chapterUrl) async => [];
}
