import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/kizen_http_client.dart';
import '../data/source_session_store.dart';
import 'genre_extractor.dart';
import 'manga_source.dart';

/// Parser native untuk Shinigami (https://s1.shinigami.mx) — API JSON
/// murni (api.shinigami.io / api.shngm.io), diporting dari extension Kotlin open-source
/// `keiyoushi/extensions-source` (src/id/shinigami) supaya jalan native
/// di Flutter tanpa perlu menjalankan APK Tachiyomi.
class ShinigamiSource implements MangaSource, GenreCatalogSource {
  ShinigamiSource({
    String? baseUrl,
    http.Client? client,
  })  : _baseUrl = baseUrl ?? 'https://s1.shinigami.mx',
        _client = client ?? createKizenHttpClient();

  final String _baseUrl;
  final http.Client _client;
  List<String>? _cachedGenres;
  final Map<String, String> _genreSlugs = {};

  @override
  Future<List<String>> fetchAvailableGenres() async {
    final cached = _cachedGenres;
    if (cached != null && cached.isNotEmpty) return cached;

    for (final path in const [
      '/v1/genre/list',
      '/v1/taxonomy/genre',
      '/v1/genre',
    ]) {
      try {
        final json = await _getJson(path);
        final extracted = extractGenresFromJson(json);
        if (extracted.isNotEmpty) {
          for (final g in extracted) {
            if (g.slug != null && g.slug!.isNotEmpty) {
              _genreSlugs[g.name.toLowerCase()] = g.slug!;
            }
          }
          _cachedGenres = List<String>.unmodifiable(
            extracted.map((g) => g.name),
          );
          return _cachedGenres!;
        }
      } catch (_) {}
    }
    return _cachedGenres ?? const [];
  }

  static const _apiUrls = [
    'https://api.shinigami.io',
    'https://api.shngm.io',
  ];

  @override
  String get name => 'Shinigami';

  @override
  String get baseUrl => _baseUrl;

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    'Origin': baseUrl,
    'Referer': '$baseUrl/',
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
    ...SourceSessionStore.headersFor(baseUrl),
  };

  /// Ekstrak id/UUID dari mangaUrl atau chapterUrl yang bisa berupa UUID langsung
  /// atau full URL web Shinigami (mis. https://s1.shinigami.mx/series/c0f1d049-ff7f-474d-8c6a-3a55e4c44147).
  static String extractId(String raw) {
    var val = raw.trim();
    if (val.isEmpty) return val;
    val = val.split('?').first.split('#').first;
    while (val.endsWith('/')) {
      val = val.substring(0, val.length - 1);
    }
    final segments = val.split('/');
    if (segments.isNotEmpty) {
      return segments.last;
    }
    return val;
  }

  Future<Map<String, dynamic>> _getJson(String pathWithQuery) async {
    Object? lastError;
    for (final apiBase in _apiUrls) {
      final url = Uri.parse('$apiBase$pathWithQuery');
      try {
        final response = await _client
            .get(url, headers: _headers)
            .timeout(const Duration(seconds: 12));
        if (response.statusCode == 200) {
          try {
            return jsonDecode(response.body) as Map<String, dynamic>;
          } catch (e) {
            lastError = MangaSourceException('Respons $name tidak sesuai format JSON.');
            continue;
          }
        } else {
          lastError = MangaSourceException(
            '$name mengembalikan status ${response.statusCode}.',
          );
        }
      } catch (e) {
        lastError = MangaSourceException('Gagal menghubungi $name: $e');
      }
    }
    throw lastError ?? MangaSourceException('Gagal menghubungi $name.');
  }

  Future<SourceMangaPage> _list({
    required int page,
    String? sort,
    String? query,
  }) async {
    const limit = 30;
    final offset = (page - 1) * limit;
    final params = {
      'page': '$page',
      'offset': '$offset',
      'limit': '$limit',
      'page_size': '$limit',
      'sort': ?sort,
      if (query != null && query.isNotEmpty) 'q': query,
    };
    final queryString = Uri(queryParameters: params).query;
    final json = await _getJson('/v1/manga/list?$queryString');
    final data = (json['data'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    final mangas = data
        .map(
          (m) => SourceManga(
            url: (m['manga_id'] ?? m['id'] ?? '') as String,
            title: m['title'] as String? ?? '',
            thumbnailUrl:
                (m['cover_image_url'] ?? m['cover_portrait_url']) as String?,
          ),
        )
        .toList();
    final meta = json['meta'] as Map<String, dynamic>? ?? {};
    final currentPage = (meta['page'] as num?)?.toInt() ?? page;
    final totalPage = (meta['total_page'] as num?)?.toInt();
    final hasNextPage = (meta['has_next'] as bool?) ??
        (totalPage != null ? currentPage < totalPage : data.length >= limit);
    return SourceMangaPage(mangas: mangas, hasNextPage: hasNextPage);
  }

  @override
  Future<SourceMangaPage> fetchPopular(int page) =>
      _list(page: page, sort: 'popularity');

  @override
  Future<SourceMangaPage> fetchLatest(int page) =>
      _list(page: page, sort: 'latest');

  @override
  Future<SourceMangaPage> fetchSearch(String query, int page) =>
      _list(page: page, query: query);

  static final _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Mencari manga ID kanonis (UUID) jika diberikan slug atau judul lama.
  Future<String?> _resolveCanonicalId(String rawId) async {
    final clean = rawId.trim();
    if (_uuidPattern.hasMatch(clean)) return clean;
    final query = clean.replaceAll('-', ' ').replaceAll('_', ' ').trim();
    if (query.isEmpty) return null;
    try {
      final searchPage = await _list(page: 1, query: query);
      if (searchPage.mangas.isNotEmpty) {
        return searchPage.mangas.first.url;
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<SourceMangaDetails> fetchMangaDetails(String mangaUrl) async {
    var id = extractId(mangaUrl);
    Map<String, dynamic> json;
    try {
      json = await _getJson('/v1/manga/detail/$id');
    } catch (e) {
      final resolved = await _resolveCanonicalId(id);
      if (resolved != null && resolved != id) {
        id = resolved;
        json = await _getJson('/v1/manga/detail/$id');
      } else {
        rethrow;
      }
    }
    final data = json['data'] as Map<String, dynamic>? ?? {};
    final taxonomy = data['taxonomy'] as Map<String, dynamic>? ?? {};

    List<String> namesOf(String key) => (taxonomy[key] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>()
        .map((e) => e['name'] as String? ?? '')
        .where((s) => s.isNotEmpty)
        .toList();

    return SourceMangaDetails(
      description: data['description'] as String?,
      author: namesOf('Author').join(', ').ifEmptyNull(),
      artist: namesOf('Artist').join(', ').ifEmptyNull(),
      genres: [...namesOf('Genre'), ...namesOf('Format')],
      status: _statusOf((data['status'] as num?)?.toInt()),
    );
  }

  SourceMangaStatus _statusOf(int? status) => switch (status) {
    1 => SourceMangaStatus.ongoing,
    2 => SourceMangaStatus.completed,
    3 => SourceMangaStatus.hiatus,
    _ => SourceMangaStatus.unknown,
  };

  @override
  Future<List<SourceChapter>> fetchChapterList(String mangaUrl) async {
    var id = extractId(mangaUrl);
    if (!_uuidPattern.hasMatch(id)) {
      final resolved = await _resolveCanonicalId(id);
      if (resolved != null) {
        id = resolved;
      }
    }
    final chapters = <SourceChapter>[];
    final seenChapterIds = <String>{};
    String? cursor;
    int pageCount = 0;
    const maxPages = 20; // Batas pengaman s.d. 40.000 chapter

    do {
      final params = <String, String>{
        'limit': '2000',
        'sort_by': 'chapter_number',
        'sort_order': 'desc',
        'page_size': '2000',
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      };
      final qs = Uri(queryParameters: params).query;
      final Map<String, dynamic> json;
      try {
        json = await _getJson('/v1/chapter/$id/list?$qs');
      } catch (e) {
        if (chapters.isNotEmpty) {
          // Jika sudah berhasil dapat batch sebelumnya, kembalikan yang ada
          break;
        }
        rethrow;
      }

      final list = (json['data'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();

      if (list.isEmpty) break;

      for (final c in list) {
        final chapterId = (c['chapter_id'] ?? c['id'] ?? '') as String;
        if (chapterId.isNotEmpty && !seenChapterIds.add(chapterId)) {
          continue;
        }
        final rawNum = c['chapter_number'];
        final double number;
        if (rawNum is num) {
          number = rawNum.toDouble();
        } else if (rawNum is String) {
          number = double.tryParse(rawNum.replaceAll(RegExp(r'[^\d.]'), '')) ?? 0;
        } else {
          number = 0;
        }
        final numberLabel = number == number.roundToDouble()
            ? number.toInt().toString()
            : number.toString();
        final title = c['chapter_title'] as String? ?? '';
        final date = (c['release_date'] ?? c['created_at'] ?? c['updated_at']) as String?;
        chapters.add(
          SourceChapter(
            url: chapterId,
            name: 'Chapter $numberLabel${title.isNotEmpty ? ' $title' : ''}',
            dateUpload: date == null ? null : DateTime.tryParse(date),
          ),
        );
      }

      final meta = json['meta'] as Map<String, dynamic>? ?? {};
      final hasNext = meta['has_next'] as bool? ?? false;
      final nextCursor = meta['next_cursor'] as String?;

      pageCount++;
      if (!hasNext ||
          nextCursor == null ||
          nextCursor.isEmpty ||
          nextCursor == cursor ||
          pageCount >= maxPages) {
        break;
      }
      cursor = nextCursor;
    } while (true);

    return chapters;
  }

  @override
  Future<List<SourcePage>> fetchPageList(String chapterUrl) async {
    final id = extractId(chapterUrl);
    final json = await _getJson('/v1/chapter/detail/$id');
    final data = json['data'] as Map<String, dynamic>? ?? {};
    final chapterBaseUrl = data['base_url'] as String? ?? '';
    final chapter = data['chapter'] as Map<String, dynamic>? ?? {};
    final path = chapter['path'] as String? ?? '';
    final pages = (chapter['data'] as List<dynamic>? ?? [])
        .map((e) => e?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
    return [
      for (var i = 0; i < pages.length; i++)
        SourcePage(index: i, imageUrl: '$chapterBaseUrl$path${pages[i]}'),
    ];
  }
}

extension _StringExt on String {
  String? ifEmptyNull() => isEmpty ? null : this;
}
