import '../data/source_url.dart';
import 'asura_source.dart';
import 'doujindesu_source.dart';
import 'imhentai_source.dart';
import 'komiku_source.dart';
import 'manga_source.dart';
import 'mangafire_source.dart';
import 'madara_source.dart';
import 'mangathemesia_source.dart';
import 'natsuid_source.dart';
import 'shinigami_source.dart';
import 'softkomik_source.dart';
import 'sveltekit_comic_source.dart';
import 'universal_html_source.dart';

/// Parser otomatis untuk sumber custom yang belum punya parserKind tersimpan.
/// Urutannya sengaja paling spesifik dulu, baru parser HTML umum.
class AdaptiveSource implements MangaSource, GenreCatalogSource {
  AdaptiveSource({
    required this.name,
    required this.baseUrl,
    List<MangaSource>? strategies,
    List<MangaSource> preferredStrategies = const [],
    Iterable<String> fallbackBaseUrls = const [],
  }) : _strategies =
           strategies ??
           _buildStrategies(
             name,
             baseUrl,
             preferredStrategies,
             fallbackBaseUrls,
           );

  @override
  final String name;

  @override
  final String baseUrl;

  final List<MangaSource> _strategies;
  final Map<int, String> _popularSignatures = {};
  List<String>? _cachedGenres;

  @override
  Future<List<String>> fetchAvailableGenres() async {
    final cached = _cachedGenres;
    if (cached != null && cached.isNotEmpty) return cached;

    final popularPreferred = _preferredStrategyIndexes[_cacheKey('popular')];
    final latestPreferred = _preferredStrategyIndexes[_cacheKey('latest')];
    final orderedIndexes = <int>[
      if (popularPreferred != null && popularPreferred < _strategies.length)
        popularPreferred,
      if (latestPreferred != null &&
          latestPreferred < _strategies.length &&
          latestPreferred != popularPreferred)
        latestPreferred,
      for (var i = 0; i < _strategies.length; i++)
        if (i != popularPreferred && i != latestPreferred) i,
    ];
    for (final i in orderedIndexes) {
      final genres = await fetchSourceGenresSafely(_strategies[i]);
      if (genres.isNotEmpty) {
        _cachedGenres = genres;
        return genres;
      }
    }
    return const [];
  }

  static final Map<String, int> _preferredStrategyIndexes = {};

  static List<MangaSource> _buildStrategies(
    String name,
    String baseUrl,
    List<MangaSource> preferred,
    Iterable<String> fallbackBaseUrls,
  ) {
    final normalizedBaseUrl = normalizeSourceBaseUrl(baseUrl);
    final fallbackBases = fallbackBaseUrls
        .map(normalizeSourceBaseUrl)
        .where((url) => url.isNotEmpty && url != normalizedBaseUrl)
        .toSet();
    final candidates = <MangaSource>[
      ...preferred,
      ?_knownNativeSource(name, normalizedBaseUrl),
      ..._genericStrategies(name, normalizedBaseUrl),
      for (final fallbackBase in fallbackBases) ...[
        ?_knownNativeSource(name, fallbackBase),
        ..._genericStrategies(name, fallbackBase),
      ],
    ];
    final seen = <String>{};
    return [
      for (final source in candidates)
        if (seen.add('${source.runtimeType}|${source.baseUrl}')) source,
    ];
  }

  static MangaSource? _knownNativeSource(String name, String baseUrl) {
    final lower = name.trim().toLowerCase();
    final host = Uri.tryParse(baseUrl)?.host.toLowerCase() ?? '';

    if (lower.contains('asura') || host.contains('asuracomic') || host.contains('asurascans')) {
      return AsuraSource();
    }
    if (lower.contains('shinigami') || host.contains('shinigami') || host.contains('shngm')) {
      return ShinigamiSource(baseUrl: baseUrl.isNotEmpty ? baseUrl : null);
    }
    if (lower.contains('komiku') || host.contains('komiku')) {
      return KomikuSource();
    }
    if (lower.contains('doujindesu') || host.contains('doujindesu') || host.contains('doujin.desu')) {
      return DoujindesuSource(name: name, baseUrl: baseUrl);
    }
    if (lower.contains('imhentai') || host.contains('imhentai')) {
      return ImhentaiSource(name: name, baseUrl: baseUrl);
    }
    if (lower.contains('soulscans') || host.contains('soulscans')) {
      final effectiveUrl = host.contains('soulscans.asia')
          ? 'https://v1.soulscans.asia'
          : baseUrl;
      return SvelteKitComicSource(name: name, baseUrl: effectiveUrl);
    }
    if (lower.contains('ikiru') || host.contains('ikiru')) {
      final effectiveUrl = host.contains('ikiru.wtf') ? 'https://09.ikiru.wtf' : baseUrl;
      return NatsuIdSource(name: name, baseUrl: effectiveUrl);
    }
    if (lower.contains('kiryu') || lower.contains('kiryuu') || host.contains('kiryuu')) {
      return MangaThemesiaSource(name: name, baseUrl: baseUrl);
    }
    if (lower.contains('komikcast') || host.contains('komikcast')) {
      return MangaThemesiaSource(name: name, baseUrl: baseUrl);
    }
    if (lower.contains('toongod') || host.contains('toongod')) {
      final effectiveUrl = host.contains('toongod')
          ? 'https://www.toongod.org/webtoons'
          : baseUrl;
      return MadaraSource(name: name, baseUrl: effectiveUrl);
    }
    if (lower.contains('mgkomik') || host.contains('mgkomik')) {
      return MadaraSource(name: name, baseUrl: baseUrl);
    }
    if (lower.contains('softkomik') || host.contains('softkomik')) {
      final effectiveUrl = (host.contains('softkomik.com') ||
              host.contains('softkomik.co') ||
              host.contains('softkomik.org'))
          ? 'https://softkomik.app'
          : baseUrl;
      return SoftkomikSource(name: name, baseUrl: effectiveUrl);
    }
    if (lower.contains('komikindo') || host.contains('komikindo')) {
      return MangaThemesiaSource(name: name, baseUrl: baseUrl);
    }
    return null;
  }

  static List<MangaSource> _genericStrategies(String name, String baseUrl) {
    final lower = name.trim().toLowerCase();
    final host = Uri.tryParse(baseUrl)?.host.toLowerCase() ?? '';

    return [
      if (_isMangaFire(baseUrl)) MangaFireSource(name: name, baseUrl: baseUrl),
      if (lower.contains('doujindesu') || host.contains('doujindesu') || host.contains('doujin.desu'))
        DoujindesuSource(name: name, baseUrl: baseUrl),
      if (lower.contains('imhentai') || host.contains('imhentai'))
        ImhentaiSource(name: name, baseUrl: baseUrl),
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
  }

  static bool _isMangaFire(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase();
    return host == 'mangafire.to' || host?.endsWith('.mangafire.to') == true;
  }

  @override
  Future<SourceMangaPage> fetchPopular(int page) async {
    final result =
        await _first(
          (source) => source.fetchPopular(page),
          (result) => result.mangas.isNotEmpty,
          operationKey: 'popular',
        ) ??
        _throwWebView(baseUrl);
    _popularSignatures[page] = _catalogSignature(result);
    return result;
  }

  @override
  Future<SourceMangaPage> fetchLatest(int page) async {
    final popularSignature = _popularSignatures[page];
    return await _first<SourceMangaPage>(
          (source) => source.fetchLatest(page),
          (result) => result.mangas.isNotEmpty,
          operationKey: 'latest',
          prefer: popularSignature == null
              ? null
              : (result) => _catalogSignature(result) != popularSignature,
        ) ??
        _throwWebView(baseUrl);
  }

  @override
  Future<SourceMangaPage> fetchSearch(String query, int page) async {
    return await _first(
          (source) => source.fetchSearch(query, page),
          (result) => result.mangas.isNotEmpty,
          operationKey: 'search',
        ) ??
        _throwWebView(baseUrl);
  }

  @override
  Future<SourceMangaDetails> fetchMangaDetails(String mangaUrl) async {
    return await _firstWithUrl(
          mangaUrl,
          (source, url) => source.fetchMangaDetails(url),
          _hasDetails,
          operationKey: 'details',
        ) ??
        _throwWebView(mangaUrl);
  }

  @override
  Future<List<SourceChapter>> fetchChapterList(String mangaUrl) async {
    return await _firstWithUrl(
          mangaUrl,
          (source, url) => source.fetchChapterList(url),
          (chapters) => chapters.isNotEmpty,
          operationKey: 'chapters',
        ) ??
        _throwWebView(mangaUrl);
  }

  @override
  Future<List<SourcePage>> fetchPageList(String chapterUrl) async {
    return await _firstWithUrl(
          chapterUrl,
          (source, url) => source.fetchPageList(url),
          (pages) => pages.isNotEmpty,
          operationKey: 'pages',
        ) ??
        _throwWebView(chapterUrl);
  }

  Future<T?> _first<T>(
    Future<T> Function(MangaSource source) request,
    bool Function(T result) usable, {
    required String operationKey,
    bool Function(T result)? prefer,
  }) async {
    final cacheKey = _cacheKey(operationKey);
    final preferred = _preferredStrategyIndexes[cacheKey];
    final indexes = <int>[
      if (preferred != null && preferred < _strategies.length) preferred,
      for (var index = 0; index < _strategies.length; index++)
        if (index != preferred) index,
    ];
    T? firstUsable;
    int? firstUsableIndex;
    MangaSourceWebViewException? lastWebViewException;
    for (final index in indexes) {
      final strategy = _strategies[index];
      try {
        final result = await request(strategy);
        if (usable(result)) {
          if (prefer == null || prefer(result)) {
            _rememberStrategy(cacheKey, index);
            return result;
          }
          firstUsable ??= result;
          firstUsableIndex ??= index;
        }
      } catch (e) {
        if (e is MangaSourceWebViewException) {
          lastWebViewException ??= e;
        }
        // Struktur/network tidak cocok: lanjut ke metode berikutnya.
      }
    }
    if (firstUsable != null) {
      if (firstUsableIndex != null) {
        _rememberStrategy(cacheKey, firstUsableIndex);
      }
      return firstUsable;
    }
    if (lastWebViewException != null) {
      throw lastWebViewException;
    }
    return null;
  }

  String _catalogSignature(SourceMangaPage page) => page.mangas
      .take(24)
      .map((manga) => manga.title.trim().toLowerCase())
      .join('\n');

  Future<T?> _firstWithUrl<T>(
    String rawUrl,
    Future<T> Function(MangaSource source, String url) request,
    bool Function(T result) usable, {
    required String operationKey,
  }) async {
    final rebased = await _first(
      (source) => request(source, rebaseSourceUrl(rawUrl, source.baseUrl)),
      usable,
      operationKey: operationKey,
    );
    if (rebased != null || rebaseSourceUrl(rawUrl, baseUrl) == rawUrl) {
      return rebased;
    }
    return _first(
      (source) => request(source, rawUrl),
      usable,
      operationKey: operationKey,
    );
  }

  String _cacheKey(String operation) =>
      '$name|$baseUrl|$operation|'
      '${_strategies.map((s) => '${s.runtimeType}@${s.baseUrl}').join(',')}';

  void _rememberStrategy(String key, int index) {
    _preferredStrategyIndexes[key] = index;
    while (_preferredStrategyIndexes.length > 128) {
      _preferredStrategyIndexes.remove(_preferredStrategyIndexes.keys.first);
    }
  }

  bool _hasDetails(SourceMangaDetails details) =>
      details.description != null ||
      details.author != null ||
      details.artist != null ||
      details.genres.isNotEmpty ||
      details.thumbnailUrl != null ||
      details.status != SourceMangaStatus.unknown;

  Never _throwWebView(String url) => throw MangaSourceWebViewException(
    message:
        'Semua metode parser $name sudah dicoba. Buka lewat WebView untuk melanjutkan.',
    url: rebaseSourceUrl(_absoluteUrl(url), baseUrl),
  );

  String _absoluteUrl(String raw) {
    final value = raw.trim();
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }
    return Uri.parse(baseUrl).resolve(value).toString();
  }
}
