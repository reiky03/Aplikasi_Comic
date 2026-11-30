import 'package:html/dom.dart';

/// Metadata satu genre yang berhasil diambil dari situs/API sumber komik.
class ExtractedGenre {
  const ExtractedGenre({required this.name, this.slug, this.url});

  final String name;
  final String? slug;
  final Uri? url;
}

const _ignoredGenreLabels = <String>{
  'all',
  'all genre',
  'all genres',
  'semua',
  'semua genre',
  'any',
  'select',
  'select genre',
  'pilih',
  'pilih genre',
  'genre',
  'genres',
  'reset',
  'filter',
  'search',
  'cari',
  'view all',
  'see all',
  'more',
  'none',
  'default',
  'type',
  'status',
  'order',
  'sort',
  'latest',
  'popular',
  'rating',
};

final _trailingCountPattern = RegExp(r'\s*[\(\[]\s*\d[\d,\.\+]*\s*[\)\]]\s*$');
final _onlyNumberOrSymbolPattern = RegExp(r'^[\d\W_]+$');

/// Bersihkan label genre mentah dari HTML/JSON (hapus angka jumlah, whitespace
/// berlebih, dan label UI generik seperti "All"/"Pilih Genre"). Mengembalikan
/// null jika bukan label genre yang valid.
String? normalizeGenreLabel(String? raw) {
  if (raw == null) return null;
  var text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  text = text.replaceFirst(_trailingCountPattern, '').trim();
  text = text.replaceAll(RegExp(r'^[,;•|/\-]+|[,;•|/\-]+$'), '').trim();
  if (text.length < 2 || text.length > 36) return null;
  if (_onlyNumberOrSymbolPattern.hasMatch(text)) return null;
  final lower = text.toLowerCase();
  if (_ignoredGenreLabels.contains(lower)) return null;
  if (lower.startsWith('http://') || lower.startsWith('https://')) return null;
  return text;
}

/// Konversi nama genre menjadi slug URL standar (`Sci-Fi` -> `sci-fi`).
String genreSlug(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

/// Urutkan dan hapus duplikat daftar nama genre tanpa membedakan huruf besar/kecil.
List<String> sortAndDedupeGenreNames(Iterable<String> rawNames) {
  final byLower = <String, String>{};
  for (final raw in rawNames) {
    final clean = normalizeGenreLabel(raw);
    if (clean == null) continue;
    byLower.putIfAbsent(clean.toLowerCase(), () => clean);
  }
  final list = byLower.values.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return List<String>.unmodifiable(list);
}

void _recordGenre(
  Map<String, ExtractedGenre> into,
  String? rawName, {
  String? slug,
  Uri? url,
}) {
  final clean = normalizeGenreLabel(rawName);
  if (clean == null) return;
  final key = clean.toLowerCase();
  final cleanSlug = slug?.trim();
  final existing = into[key];
  if (existing == null) {
    into[key] = ExtractedGenre(
      name: clean,
      slug: (cleanSlug == null || cleanSlug.isEmpty) ? genreSlug(clean) : cleanSlug,
      url: url,
    );
  } else {
    into[key] = ExtractedGenre(
      name: existing.name,
      slug: existing.slug ??
          ((cleanSlug == null || cleanSlug.isEmpty) ? null : cleanSlug),
      url: existing.url ?? url,
    );
  }
}

/// Ekstrak seluruh genre yang tersedia dari dokumen HTML web komik.
/// Mendukung checkbox filter (MangaThemesia/Madara/NatsuId), `<select>` dropdown,
/// dan tautan taksonomi `/genre/`, `/genres/`, `/manga-genre/`, `/genre=`.
List<ExtractedGenre> extractGenresFromDocument(
  Document document, {
  Uri? baseUri,
}) {
  final byLower = <String, ExtractedGenre>{};

  // 1. Peta <label for="id"> untuk menamai input checkbox/radio dengan cepat.
  final labelsByFor = <String, String>{};
  for (final label in document.querySelectorAll('label[for]')) {
    final targetId = label.attributes['for']?.trim();
    if (targetId != null && targetId.isNotEmpty) {
      labelsByFor[targetId] = label.text;
    }
  }

  // 2. Checkbox / radio filter genre (MangaThemesia .genrez, Madara .genres, NatsuId).
  final genreInputs = <Element>{
    ...document.querySelectorAll(
      '.genrez input, .filter input[type="checkbox"], div.genres input',
    ),
    for (final input in document.querySelectorAll('input'))
      if ((input.attributes['name'] ?? '').toLowerCase().contains('genre') ||
          (input.attributes['name'] ?? '').toLowerCase().contains('category'))
        input,
  };
  for (final input in genreInputs) {
    final val = input.attributes['value']?.trim();
    final id = input.attributes['id']?.trim();
    String? rawLabel = id != null ? labelsByFor[id] : null;
    rawLabel ??= input.parent?.localName == 'label' ? input.parent!.text : null;
    rawLabel ??= input.nextElementSibling?.localName == 'label'
        ? input.nextElementSibling!.text
        : null;
    rawLabel ??= input.previousElementSibling?.localName == 'label'
        ? input.previousElementSibling!.text
        : null;
    rawLabel ??= input.attributes['data-label'] ?? input.attributes['title'];
    if ((rawLabel == null || rawLabel.trim().isEmpty) &&
        val != null &&
        val.isNotEmpty &&
        int.tryParse(val) == null) {
      rawLabel = val.replaceAll('-', ' ');
    }
    _recordGenre(byLower, rawLabel, slug: val);
  }

  // 3. Label langsung dalam kontainer genre filter terkenal.
  for (final labelEl in document.querySelectorAll(
    'ul.genrez li label, div.filter.dropdown ul.dropdown-menu li label, '
    'div.genres label, .genre-filter label',
  )) {
    final input = labelEl.querySelector('input');
    _recordGenre(
      byLower,
      labelEl.text,
      slug: input?.attributes['value']?.trim(),
    );
  }

  // 4. <select> dropdown filter genre (filter atribut di Dart agar tahan huruf kapital).
  for (final select in document.querySelectorAll('select')) {
    final nameAttr = (select.attributes['name'] ?? '').toLowerCase();
    final idAttr = (select.attributes['id'] ?? '').toLowerCase();
    final classAttr = (select.attributes['class'] ?? '').toLowerCase();
    final filterAttr = (select.attributes['data-filter'] ?? '').toLowerCase();
    final isGenreSelect =
        nameAttr.contains('genre') ||
        idAttr.contains('genre') ||
        classAttr.contains('genre-select') ||
        filterAttr.contains('genre');
    if (!isGenreSelect) continue;
    for (final option in select.querySelectorAll('option')) {
      final val = option.attributes['value']?.trim();
      final selectedText = option.text;
      if ((val == null || val.isEmpty) &&
          (selectedText.toLowerCase().contains('all') ||
              selectedText.toLowerCase().contains('semua') ||
              selectedText.toLowerCase().contains('genre'))) {
        continue;
      }
      _recordGenre(byLower, selectedText, slug: val);
    }
  }

  // 5. Tautan taksonomi genre yang umum dipakai berbagai CMS / theme komik.
  for (final anchor in document.querySelectorAll(
    'a[href*="/genres/"], a[href*="/genre/"], a[href*="/manga-genre/"], '
    'a[href*="/webtoon-genre/"], a[href*="/webtoons-genre/"], '
    'a[href*="genre="], a[href*="genre[]="], '
    'ul.genre a, .genre-list a, .genres-content a, .mgen a, .seriestugenre a',
  )) {
    final href = anchor.attributes['href']?.trim() ?? '';
    if (href.isEmpty || href.startsWith('#') || href.startsWith('javascript:')) {
      continue;
    }
    final resolved = baseUri == null ? Uri.tryParse(href) : baseUri.resolve(href);
    String? slug;
    if (resolved != null) {
      slug = resolved.queryParameters['genre'] ?? resolved.queryParameters['genre[]'];
      if ((slug == null || slug.isEmpty) && resolved.pathSegments.isNotEmpty) {
        final nonEmpty = resolved.pathSegments.where((s) => s.isNotEmpty).toList();
        if (nonEmpty.isNotEmpty) {
          slug = nonEmpty.last;
        }
      }
    }
    _recordGenre(byLower, anchor.text, slug: slug, url: resolved);
  }

  final sorted = byLower.values.toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return List<ExtractedGenre>.unmodifiable(sorted);
}

/// Ekstrak daftar genre dari payload JSON berbagai bentuk API (`List`,
/// `{data: [...]}`, `{genres: [...]}`, `{results: [...]}`), beserta slug/id.
List<ExtractedGenre> extractGenresFromJson(dynamic data) {
  List<dynamic>? items;
  if (data is List) {
    items = data;
  } else if (data is Map) {
    for (final key in const [
      'genres',
      'data',
      'results',
      'items',
      'terms',
      'categories',
    ]) {
      final candidate = data[key];
      if (candidate is List) {
        items = candidate;
        break;
      }
      if (candidate is Map && candidate['genres'] is List) {
        items = candidate['genres'] as List;
        break;
      }
    }
  }
  if (items == null) return const [];

  final byLower = <String, ExtractedGenre>{};
  for (final item in items) {
    if (item is String) {
      _recordGenre(byLower, item);
      continue;
    }
    if (item is Map) {
      final rawName =
          item['name'] ??
          item['title'] ??
          item['label'] ??
          item['genre_name'] ??
          item['slug'];
      final rawSlug = item['slug'] ?? item['id'] ?? item['term_id'] ?? item['value'];
      if (rawName != null) {
        _recordGenre(
          byLower,
          '$rawName',
          slug: rawSlug == null ? null : '$rawSlug',
        );
      }
    }
  }
  final sorted = byLower.values.toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return List<ExtractedGenre>.unmodifiable(sorted);
}
