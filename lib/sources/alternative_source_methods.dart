import 'asura_source.dart';
import 'doujindesu_source.dart';
import 'imhentai_source.dart';
import 'komiku_source.dart';
import 'manga_source.dart';
import 'madara_source.dart';
import 'mangathemesia_source.dart';
import 'natsuid_source.dart';
import 'shinigami_source.dart';
import 'softkomik_source.dart';
import 'sveltekit_comic_source.dart';
import 'universal_html_source.dart';

/// Kumpulan parser tambahan yang dicoba SETELAH parser utama gagal.
///
/// Jangan menaruh parser utama di sini lagi. Tujuan class ini cuma menjadi
/// jaring pengaman untuk extension repo yang struktur situsnya ternyata
/// cocok dengan tema WordPress lain. Dengan begitu jalur extension yang sudah
/// berhasil tetap menjadi prioritas dan tidak ikut diubah.
class AlternativeSourceMethods implements MangaSource, GenreCatalogSource {
  AlternativeSourceMethods({
    required this.name,
    required this.baseUrl,
    List<MangaSource>? strategies,
  }) : _strategies =
           strategies ??
           [
             ?_knownNativeSource(name, baseUrl),
             // Banyak source modern berpindah dari WordPress ke frontend/API
             // SvelteKit. Ini hanya dicoba setelah extension + fallback utama
             // gagal, jadi jalur lama yang sudah berhasil tetap tidak berubah.
             SvelteKitComicSource(name: name, baseUrl: baseUrl),
             MangaThemesiaSource(name: name, baseUrl: baseUrl),
             NatsuIdSource(name: name, baseUrl: baseUrl),
             MadaraSource(name: name, baseUrl: baseUrl),
             UniversalHtmlSource(
               name: name,
               baseUrl: baseUrl,
               enableBrowserSessionFallback: true,
             ),
           ];

  static MangaSource? _knownNativeSource(String name, String baseUrl) {
    final lower = name.trim().toLowerCase();
    final lowerUrl = baseUrl.toLowerCase();
    if (lower.contains('doujindesu') ||
        lowerUrl.contains('doujindesu') ||
        lowerUrl.contains('doujin.desu')) {
      return DoujindesuSource(name: name, baseUrl: baseUrl);
    }
    if (lower.contains('imhentai') || lowerUrl.contains('imhentai')) {
      return ImhentaiSource(name: name, baseUrl: baseUrl);
    }
    return switch (lower) {
      'asura scans' || 'asura' => AsuraSource(),
      'shinigami' => ShinigamiSource(),
      'komiku' => KomikuSource(),
      'komikindo' => MangaThemesiaSource(name: name, baseUrl: baseUrl),
      'softkomik' => SoftkomikSource(name: name, baseUrl: baseUrl),
      'ikiru' => NatsuIdSource(name: name, baseUrl: baseUrl),
      _ => null,
    };
  }

  @override
  final String name;

  @override
  final String baseUrl;

  final List<MangaSource> _strategies;

  @override
  Future<SourceMangaPage> fetchPopular(int page) async {
    return await _first(
          (source) => source.fetchPopular(page),
          (result) => result.mangas.isNotEmpty,
        ) ??
        const SourceMangaPage(mangas: [], hasNextPage: false);
  }

  @override
  Future<SourceMangaPage> fetchLatest(int page) async {
    return await _first(
          (source) => source.fetchLatest(page),
          (result) => result.mangas.isNotEmpty,
        ) ??
        const SourceMangaPage(mangas: [], hasNextPage: false);
  }

  @override
  Future<SourceMangaPage> fetchSearch(String query, int page) async {
    return await _first(
          (source) => source.fetchSearch(query, page),
          (result) => result.mangas.isNotEmpty,
        ) ??
        const SourceMangaPage(mangas: [], hasNextPage: false);
  }

  @override
  Future<SourceMangaDetails> fetchMangaDetails(String mangaUrl) async {
    return await _first(
          (source) => source.fetchMangaDetails(mangaUrl),
          _hasDetails,
        ) ??
        const SourceMangaDetails();
  }

  @override
  Future<List<SourceChapter>> fetchChapterList(String mangaUrl) async {
    return await _first(
          (source) => source.fetchChapterList(mangaUrl),
          (chapters) => chapters.isNotEmpty,
        ) ??
        const [];
  }

  @override
  Future<List<SourcePage>> fetchPageList(String chapterUrl) async {
    return await _first(
          (source) => source.fetchPageList(chapterUrl),
          (pages) => pages.isNotEmpty,
        ) ??
        const [];
  }

  @override
  Future<List<String>> fetchAvailableGenres() async {
    for (final strategy in _strategies) {
      final genres = await fetchSourceGenresSafely(strategy);
      if (genres.isNotEmpty) return genres;
    }
    return const [];
  }

  Future<T?> _first<T>(
    Future<T> Function(MangaSource source) operation,
    bool Function(T result) usable,
  ) async {
    for (final strategy in _strategies) {
      try {
        final result = await operation(strategy);
        if (usable(result)) return result;
      } catch (_) {
        // Situs tidak cocok atau sedang menolak request: coba strategi lain.
      }
    }
    return null;
  }

  bool _hasDetails(SourceMangaDetails details) =>
      details.description != null ||
      details.author != null ||
      details.artist != null ||
      details.genres.isNotEmpty ||
      details.thumbnailUrl != null ||
      details.status != SourceMangaStatus.unknown;
}
