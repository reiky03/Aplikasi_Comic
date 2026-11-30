import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/widgets.dart';
import '../../data/bookmarks_state.dart';
import '../../data/downloads_state.dart';
import '../../data/extension_runtime.dart';
import '../../data/history_state.dart';
import '../../data/library_state.dart';
import '../../data/models.dart';
import '../../data/repository_state.dart';
import '../../data/source_resolver.dart';
import '../../data/source_url.dart';
import '../../data/sources_state.dart';
import '../../data/vpn_state.dart';
import '../../sources/manga_source.dart';
import '../../sources/source_catalog.dart';
import '../browse/source_detail_screen.dart';
import '../browse/web_view_screen.dart';
import '../reader/reader_screen.dart';

/// Comic Detail — spek 12. Bila [comic] berasal dari sumber asli (lihat
/// lib/sources/, ditandai `sourceMangaUrl` non-null), deskripsi/genre/
/// status/daftar chapter diambil sungguhan lewat `MangaSource`; kalau
/// bukan (komik demo/lokal), tampilan prototipe apa adanya.
class ComicDetailScreen extends ConsumerStatefulWidget {
  const ComicDetailScreen({
    super.key,
    required this.comic,
    this.initialChapter,
  });

  /// Komik yang dibuka (bisa dari library, updates, history, discover).
  final Comic comic;

  /// Chapter relevan saat dibuka dari History/Updates.
  final int? initialChapter;

  @override
  ConsumerState<ComicDetailScreen> createState() => _ComicDetailScreenState();
}

class _ComicDetailScreenState extends ConsumerState<ComicDetailScreen> {
  SourceMangaDetails? _realDetails;
  List<SourceChapter>? _realChapters;
  bool _loading = false;
  String? _error;

  /// true = chapter terbaru (nomor besar) di atas, seperti sebelumnya.
  bool _sortDescending = true;

  ComicSource? get _comicSource {
    final sources = ref.read(sourcesProvider);
    for (final s in sources) {
      if (s.name == widget.comic.src ||
          s.id == widget.comic.src ||
          widget.comic.id.startsWith('src_${s.id}_')) {
        return s;
      }
    }
    final matched = _matchedSource;
    if (matched != null) {
      return ComicSource(
        id: widget.comic.src,
        name: widget.comic.src,
        url: matched.baseUrl,
        lang: 'all',
        hue: 200,
      );
    }
    return null;
  }

  MangaSource? get _matchedSource => resolveMangaSource(
    widget.comic.src,
    ref.read(sourcesProvider),
    ref.read(repositoriesProvider),
    sourceMangaUrl: widget.comic.sourceMangaUrl,
    comicId: widget.comic.id,
  );

  @override
  void initState() {
    super.initState();
    if (widget.comic.sourceMangaUrl != null) _loadReal();
  }

  Future<void> _loadReal({bool fromVpn = false}) async {
    var source = _matchedSource;
    final mangaUrl = widget.comic.sourceMangaUrl;
    if (mangaUrl == null) return;

    // Jika provider belum selesai sinkronisasi dari cloud, bangun parser otomatis
    // dari origin URL manga yang tersimpan agar chapter tetap bisa terbuka
    source ??= SourceCatalog.buildAutomatic(
      widget.comic.src,
      SourceCatalog.originFromUrl(mangaUrl),
    );

    // Cek apakah repository sudah memiliki baseUrl baru yang lebih mutakhir
    final repos = ref.read(repositoriesProvider);
    final repoMatch = findRepoSource(
      repositories: repos,
      rawUrl: source.baseUrl,
      name: widget.comic.src,
      urlAliases: [source.baseUrl, mangaUrl, ...?_comicSource?.urlAliases],
    );
    if (repoMatch != null && repoMatch.source.baseUrl != null) {
      final repoBaseUrl = repoMatch.source.baseUrl!.trim();
      final currentOrigin = SourceCatalog.originFromUrl(source.baseUrl);
      final repoOrigin = SourceCatalog.originFromUrl(repoBaseUrl);
      if (normalizeSourceBaseUrl(currentOrigin) != normalizeSourceBaseUrl(repoOrigin)) {
        source = SourceCatalog.buildAutomatic(
          widget.comic.src,
          repoBaseUrl,
          preferredKind: repoMatch.source.parserKind ?? _comicSource?.parserKind,
          fallbackBaseUrls: [
            currentOrigin,
            ...repoMatch.source.baseUrlAliases,
            ...?_comicSource?.urlAliases,
          ],
        );
        final matchedSource = ref.read(sourcesProvider).where(
          (s) => s.matchesName(widget.comic.src) || s.id == widget.comic.src,
        ).firstOrNull;
        if (matchedSource != null &&
            normalizeSourceBaseUrl(matchedSource.url) !=
                normalizeSourceBaseUrl(repoBaseUrl)) {
          unawaited(ref.read(sourcesProvider.notifier).updateSourceUrl(matchedSource.id, repoBaseUrl));
        }
      }
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final activeMangaUrl = rebaseSourceUrl(mangaUrl, source.baseUrl);
      List<SourceChapter> chapters = const [];
      SourceMangaDetails? details;

      // Muat daftar chapter terlebih dahulu secara tangguh
      try {
        chapters = await source.fetchChapterList(activeMangaUrl);
      } catch (chapterErr) {
        if (activeMangaUrl != mangaUrl) {
          try {
            chapters = await source.fetchChapterList(mangaUrl);
          } catch (_) {
            rethrow;
          }
        } else {
          rethrow;
        }
      }

      // Metadata deskripsi bersifat pelengkap, jangan gagalkan tampilan chapter jika error
      try {
        details = await source.fetchMangaDetails(activeMangaUrl);
      } catch (_) {
        if (activeMangaUrl != mangaUrl) {
          try {
            details = await source.fetchMangaDetails(mangaUrl);
          } catch (_) {}
        }
      }

      if (!mounted) return;
      setState(() {
        _realDetails = details;
        _realChapters = chapters;
        _loading = false;
      });
      if (fromVpn) {
        AppToast.show(
          context,
          '🛡️ VPN telah diaktifkan · Komik berhasil diperbarui',
        );
      }
      if (activeMangaUrl != mangaUrl) {
        unawaited(
          ref
              .read(libraryProvider.notifier)
              .updateSourceMangaUrl(widget.comic.id, activeMangaUrl)
              .catchError(
                (Object error) => debugPrint(
                  'Gagal simpan domain baru ${widget.comic.title}: $error',
                ),
              ),
        );
      }
      if (mounted) {
        final inLib = ref.read(libraryProvider).where((c) => c.id == widget.comic.id).firstOrNull;
        if (inLib != null && chapters.isNotEmpty && (chapters.length != inLib.ch || inLib.lastChapterUrl != chapters.first.url)) {
          unawaited(
            ref.read(libraryProvider.notifier).applyNewChapters(
              widget.comic.id,
              newTotal: chapters.length,
              deltaUnread: 0,
              lastChapterUrl: chapters.first.url,
            ),
          );
        }
      }
    } catch (e) {
      // 1. Coba pulihkan dari repository atau mirror kanonis jika domain utama tidak bisa diakses
      final candidateBaseUrls = <String>{
        if (repoMatch?.source.baseUrl != null) repoMatch!.source.baseUrl!,
        for (final r in repos)
          for (final rs in r.sources)
            if (rs.matchesName(widget.comic.src) && rs.baseUrl != null)
              rs.baseUrl!,
        ...?_comicSource?.urlAliases,
        ...SourceCatalog.sources
            .where((s) => s.name.toLowerCase() == widget.comic.src.toLowerCase())
            .map((s) => s.baseUrl),
      }.take(3);

      for (final candidate in candidateBaseUrls) {
        final normCand = normalizeSourceBaseUrl(candidate);
        if (normCand.isEmpty || normCand == normalizeSourceBaseUrl(source.baseUrl)) continue;
        try {
          final candidateSource = SourceCatalog.buildAutomatic(
            widget.comic.src,
            normCand,
            preferredKind: _comicSource?.parserKind,
          );
          final candidateMangaUrl = rebaseSourceUrl(mangaUrl, normCand);
          final healedChapters = await candidateSource
              .fetchChapterList(candidateMangaUrl)
              .timeout(const Duration(seconds: 4));
          if (healedChapters.isNotEmpty) {
            final matchedComicSource = ref
                .read(sourcesProvider)
                .where(
                  (s) =>
                      s.matchesName(widget.comic.src) ||
                      s.id == widget.comic.src,
                )
                .firstOrNull;
            if (matchedComicSource != null &&
                normalizeSourceBaseUrl(matchedComicSource.url) != normCand) {
              await ref
                  .read(sourcesProvider.notifier)
                  .updateSourceUrl(matchedComicSource.id, normCand);
            }
            if (mounted) {
              setState(() {
                _realChapters = healedChapters;
                _loading = false;
                _error = null;
              });
              unawaited(
                ref
                    .read(libraryProvider.notifier)
                    .updateSourceMangaUrl(widget.comic.id, candidateMangaUrl),
              );
              final inLib = ref.read(libraryProvider).where((c) => c.id == widget.comic.id).firstOrNull;
              if (inLib != null && healedChapters.isNotEmpty && (healedChapters.length != inLib.ch || inLib.lastChapterUrl != healedChapters.first.url)) {
                unawaited(
                  ref.read(libraryProvider.notifier).applyNewChapters(
                    widget.comic.id,
                    newTotal: healedChapters.length,
                    deltaUnread: 0,
                    lastChapterUrl: healedChapters.first.url,
                  ),
                );
              }
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  AppToast.show(
                    context,
                    '🌐 Domain otomatis dialihkan ke ${Uri.tryParse(normCand)?.host ?? normCand}',
                    icon: AppIcons.globe,
                    iconColor: AppColors.accent,
                  );
                }
              });
              return;
            }
          }
        } catch (_) {}
      }

      // 2. Jika request gagal, probe apakah situs melakukan 301/302 redirect
      try {
        final probe = await const ExtensionRuntimeBridge().probeUrl(source.baseUrl);
        final finalUrl = probe.finalUrl;
        if (finalUrl.isNotEmpty) {
          final newUri = Uri.tryParse(finalUrl);
          final oldUri = Uri.tryParse(source.baseUrl);
          if (newUri != null &&
              oldUri != null &&
              newUri.host.isNotEmpty &&
              oldUri.host != newUri.host &&
              !newUri.host.contains('turnstile') &&
              !newUri.host.contains('challenges.cloudflare') &&
              !newUri.host.contains('internetpositif')) {
            final newBaseUrl = '${newUri.scheme}://${newUri.host}';
            final matchedComicSource = ref
                .read(sourcesProvider)
                .where(
                  (s) =>
                      s.matchesName(widget.comic.src) ||
                      s.url.contains(oldUri.host),
                )
                .firstOrNull;
            if (matchedComicSource != null) {
              await ref
                  .read(sourcesProvider.notifier)
                  .updateSourceUrl(matchedComicSource.id, newBaseUrl);
            }
            final newActiveMangaUrl = rebaseSourceUrl(mangaUrl, newBaseUrl);
            final newSource = SourceCatalog.buildAutomatic(
              widget.comic.src,
              newBaseUrl,
            );
            final healedChapters = await newSource.fetchChapterList(
              newActiveMangaUrl,
            );
            if (mounted) {
              setState(() {
                _realChapters = healedChapters;
                _loading = false;
                _error = null;
              });
              unawaited(
                ref
                    .read(libraryProvider.notifier)
                    .updateSourceMangaUrl(widget.comic.id, newActiveMangaUrl),
              );
              final inLib = ref.read(libraryProvider).where((c) => c.id == widget.comic.id).firstOrNull;
              if (inLib != null && healedChapters.isNotEmpty && (healedChapters.length != inLib.ch || inLib.lastChapterUrl != healedChapters.first.url)) {
                unawaited(
                  ref.read(libraryProvider.notifier).applyNewChapters(
                    widget.comic.id,
                    newTotal: healedChapters.length,
                    deltaUnread: 0,
                    lastChapterUrl: healedChapters.first.url,
                  ),
                );
              }
              return;
            }
          }
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
      if (fromVpn) {
        AppToast.show(
          context,
          '🛡️ VPN telah diaktifkan · Web masih diblokir (coba WebView)',
        );
      }
    }
  }

  Future<void> _toggleVpnAndReload() async {
    await ref.read(vpnProvider.notifier).toggle();
    if (!mounted) return;
    AppToast.show(
      context,
      '🛡️ VPN telah diaktifkan · Memuat ulang komik...',
    );
    _loadReal(fromVpn: true);
  }

  /// Versi terkini dari library bila ada (progress bisa berubah).
  Comic _current(WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    for (final c in library) {
      if (c.id == widget.comic.id) return c;
    }
    return widget.comic;
  }

  @override
  Widget build(BuildContext context) {
    // Dengarkan perubahan sources dan repositories dari Firestore: jika chapter
    // belum termuat karena saat initState data belum selesai sync, muat ulang otomatis.
    ref.listen(sourcesProvider, (prev, next) {
      if (_realChapters == null &&
          widget.comic.sourceMangaUrl != null &&
          !_loading &&
          _error == null) {
        _loadReal();
      }
    });
    ref.listen(repositoriesProvider, (prev, next) {
      if (_realChapters == null &&
          widget.comic.sourceMangaUrl != null &&
          !_loading &&
          _error == null) {
        _loadReal();
      }
    });

    final current = _current(ref);
    final library = ref.watch(libraryProvider);
    final inLibrary = library.any((c) => c.id == current.id);
    final chapters = _chaptersToShow(current);
    final readCount = chapters.where((c) => c.read).length;
    final totalChapters = _realChapters?.length ?? current.ch;
    final orderedChapters = _sortDescending
        ? chapters
        : chapters.reversed.toList();

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: _loading
          ? _buildLoading(context)
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: _buildHeaderSection(
                    context,
                    ref,
                    current,
                    inLibrary,
                    chapters,
                    readCount,
                    totalChapters,
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  sliver: SliverList(
                    // Lazy: cuma chapter dekat viewport yang di-build —
                    // penting untuk komik dengan ratusan chapter.
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => _ChapterRow(
                        key: ValueKey(
                          orderedChapters[i].sourceUrl ??
                              orderedChapters[i].num,
                        ),
                        comic: current,
                        chapter: orderedChapters[i],
                        onTap: () => _openReader(
                          context,
                          current,
                          orderedChapters[i].num,
                          orderedChapters[i].sourceUrl,
                        ),
                      ),
                      childCount: orderedChapters.length,
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            ),
    );
  }

  Widget _buildHeaderSection(
    BuildContext context,
    WidgetRef ref,
    Comic current,
    bool inLibrary,
    List<_Chapter> chapters,
    int readCount,
    int totalChapters,
  ) {
    return Column(
      children: [
        _buildHero(context, current),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text(
            _realDetails?.description ??
                (widget.comic.sourceMangaUrl != null
                    ? (_error != null ? 'Gagal memuat deskripsi.' : '')
                    : 'Ketika langit di atas kota retak dan '
                          'menumpahkan cahaya asing, seorang kurir '
                          'muda menemukan bahwa ingatannya adalah '
                          'kunci untuk menutup celah antar-dunia. '
                          'Perjalanan melintasi reruntuhan yang indah '
                          'dan berbahaya pun dimulai.'),
            style: AppTypography.jakarta(
              size: 13.5,
              weight: FontWeight.w400,
              height: 1.6,
              color: const Color(0xFFB9B9C6),
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: (_error!.contains('Cloudflare') ||
                    _error!.contains('403') ||
                    _error!.contains('Turnstile'))
                ? InkWell(
                    onTap: () {
                      final url = widget.comic.sourceMangaUrl ??
                          _matchedSource?.baseUrl ??
                          '';
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => WebViewScreen(
                            sourceId: widget.comic.src,
                            fallbackSource: _comicSource,
                            initialUrl: url,
                          ),
                        ),
                      ).then((_) {
                        if (mounted) _loadReal();
                      });
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF10B981).withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            LucideIcons.shieldAlert,
                            size: 16,
                            color: Color(0xFF10B981),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Selesaikan Verifikasi Cloudflare di Browser',
                            style: AppTypography.jakarta(
                              size: 12.5,
                              weight: FontWeight.w700,
                              color: const Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!ref.watch(vpnProvider).isEnabled) ...[
                        InkWell(
                          onTap: _toggleVpnAndReload,
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            height: 40,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFF10B981).withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  LucideIcons.shieldCheck,
                                  size: 16,
                                  color: Color(0xFF10B981),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Nyalakan VPN & Muat Ulang Chapter',
                                  style: AppTypography.jakarta(
                                    size: 12.5,
                                    weight: FontWeight.w700,
                                    color: const Color(0xFF10B981),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      InkWell(
                        onTap: _loadReal,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          height: 38,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.borderStrong),
                          ),
                          child: Text(
                            'Gagal memuat chapter — Coba Lagi',
                            style: AppTypography.jakarta(
                              size: 12.5,
                              weight: FontWeight.w700,
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        // Action row
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
          child: Row(
            children: [
              InkWell(
                onTap: () => _openCollectionPicker(context, ref, current),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: inLibrary ? const Color(0x291E88C8) : null,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: inLibrary
                          ? const Color(0x801E88C8)
                          : AppColors.borderStrong,
                    ),
                  ),
                  child: Icon(
                    inLibrary ? Icons.bookmark : AppIcons.bookmark,
                    size: 22,
                    color: inLibrary
                        ? AppColors.accentText
                        : AppColors.menuIcon,
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: InkWell(
                  onTap: chapters.isEmpty
                      ? null
                      : () => _openReader(
                          context,
                          current,
                          current.read > 0 ? current.read + 1 : 1,
                        ),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    height: 52,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.play_arrow_rounded,
                          size: 22,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          current.read > 0 ? 'Lanjut Baca' : 'Mulai Baca',
                          style: AppTypography.jakarta(
                            size: 15,
                            weight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // Chapter list header
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: 'Chapter ',
                    style: AppTypography.jakarta(
                      size: 15,
                      weight: FontWeight.w800,
                    ),
                    children: [
                      TextSpan(
                        text: '($totalChapters)',
                        style: AppTypography.jakarta(
                          size: 15,
                          weight: FontWeight.w600,
                          color: AppColors.textFaint,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Text(
                '$readCount dibaca',
                style: AppTypography.jakarta(
                  size: 12,
                  weight: FontWeight.w400,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(width: 10),
              InkWell(
                onTap: () => setState(() => _sortDescending = !_sortDescending),
                borderRadius: BorderRadius.circular(9),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AppColors.sheetTopBorder),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    _sortDescending
                        ? Icons.arrow_downward_rounded
                        : Icons.arrow_upward_rounded,
                    size: 15,
                    color: AppColors.menuIcon,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLoading(BuildContext context) {
    return Stack(
      children: [
        _buildHero(context, widget.comic),
        const Positioned(
          left: 0,
          right: 0,
          bottom: 40,
          child: Center(child: AppSpinner(size: 26, strokeWidth: 2.5)),
        ),
      ],
    );
  }

  Widget _buildHero(BuildContext context, Comic current) {
    final cover = comicCover(current.hue);
    return Stack(
      children: [
        Positioned.fill(
          child: Column(
            children: [
              Container(
                height: 230,
                decoration: BoxDecoration(gradient: cover),
                foregroundDecoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x590E0E13), AppColors.bg],
                  ),
                ),
                child: current.coverUrl == null
                    ? null
                    : (kIsWeb
                        ? Image.network(
                            current.coverUrl!,
                            fit: BoxFit.cover,
                            cacheWidth: (MediaQuery.sizeOf(context).width *
                                    MediaQuery.devicePixelRatioOf(context))
                                .round(),
                            errorBuilder: (_, _, _) => const SizedBox(),
                          )
                        : CachedNetworkImage(
                            imageUrl: current.coverUrl!,
                            fit: BoxFit.cover,
                            memCacheWidth: (MediaQuery.sizeOf(context).width *
                                    MediaQuery.devicePixelRatioOf(context))
                                .round(),
                            fadeInDuration: const Duration(milliseconds: 150),
                            errorWidget: (_, _, _) => const SizedBox(),
                          )),
              ),
              const Expanded(child: ColoredBox(color: AppColors.bg)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  MediaQuery.paddingOf(context).top + 4,
                  16,
                  0,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                        child: InkWell(
                          onTap: () => Navigator.of(context).pop(),
                          child: Container(
                            width: 40,
                            height: 40,
                            color: Colors.black.withValues(alpha: 0.4),
                            child: const Icon(
                              AppIcons.back,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        KizenVpnQuickButton(
                          compact: true,
                          onToggled: (enabled) {
                            if (enabled) _loadReal(fromVpn: true);
                          },
                        ),
                        if (widget.comic.sourceMangaUrl != null) ...[
                          const SizedBox(width: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                              child: InkWell(
                                onTap: () {
                                  final url = widget.comic.sourceMangaUrl!;
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => WebViewScreen(
                                        sourceId: widget.comic.src,
                                        initialUrl: url,
                                        fallbackSource: _comicSource,
                                      ),
                                    ),
                                  ).then((_) {
                                    if (mounted) _loadReal();
                                  });
                                },
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  color: Colors.black.withValues(alpha: 0.4),
                                  child: const Icon(
                                    LucideIcons.globe,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 26),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 108,
                      height: 150,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        gradient: cover,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0xCC000000),
                            offset: Offset(0, 14),
                            blurRadius: 30,
                            spreadRadius: -10,
                          ),
                        ],
                      ),
                      child: comicCoverContent(
                        coverUrl: current.coverUrl,
                        headers: current.coverHeaders,
                        initial: current.initial,
                        fontSize: 46,
                        cacheWidth:
                            (108 * MediaQuery.devicePixelRatioOf(context))
                                .round(),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              current.title,
                              style: AppTypography.jakarta(
                                size: 20,
                                weight: FontWeight.w800,
                                height: 1.2,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () {
                                final src = _comicSource;
                                if (src != null) {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => SourceDetailScreen(
                                        sourceId: src.id,
                                        fallbackSource: src,
                                      ),
                                    ),
                                  );
                                }
                              },
                              borderRadius: BorderRadius.circular(4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    current.src,
                                    style: AppTypography.jakarta(
                                      size: 13,
                                      weight: FontWeight.w600,
                                      color: AppColors.accentText,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    LucideIcons.chevronRight,
                                    size: 13,
                                    color: AppColors.accentText.withValues(alpha: 0.6),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _subtitleLine(),
                              style: AppTypography.jakarta(
                                size: 12.5,
                                weight: FontWeight.w400,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final genre in _genresToShow())
                                  _buildGenreChip(genre),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<String> _genresToShow() {
    final real = _realDetails;
    if (real != null) return real.genres;
    if (widget.comic.sourceMangaUrl != null) return const [];
    return const ['Action', 'Fantasy', 'Drama'];
  }

  void _onGenreTap(String genre) {
    final source = _comicSource;
    if (source != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SourceDetailScreen(
            sourceId: source.id,
            fallbackSource: source,
            initialGenre: genre,
            initialTab: SourceDiscoverTab.search,
          ),
        ),
      );
    } else {
      AppToast.show(context, 'Mencari komik bergenre $genre...');
    }
  }

  void _onGenreLongPress(String genre) {
    final source = _comicSource;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    const Icon(LucideIcons.tag, size: 16, color: AppColors.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Genre: $genre',
                        style: AppTypography.jakarta(
                          size: 14,
                          weight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.border),
              if (source != null)
                ListTile(
                  leading: const Icon(LucideIcons.search, size: 18, color: AppColors.accentText),
                  title: Text(
                    'Cari genre ini di ${source.name}',
                    style: AppTypography.jakarta(
                      size: 13,
                      weight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _onGenreTap(genre);
                  },
                ),
              ListTile(
                leading: const Icon(LucideIcons.copy, size: 18, color: AppColors.textMuted),
                title: Text(
                  'Salin nama genre',
                  style: AppTypography.jakarta(
                    size: 13,
                    weight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  Clipboard.setData(ClipboardData(text: genre));
                  AppToast.show(context, 'Nama genre "$genre" disalin');
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGenreChip(String genre) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _onGenreTap(genre),
        onLongPress: () => _onGenreLongPress(genre),
        borderRadius: BorderRadius.circular(8),
        child: Ink(
          padding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 4,
          ),
          decoration: BoxDecoration(
            color: AppColors.surfaceSunken,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: AppColors.accent.withValues(alpha: 0.22),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.tag,
                size: 9.5,
                color: AppColors.accentText.withValues(alpha: 0.85),
              ),
              const SizedBox(width: 4),
              Text(
                genre,
                style: AppTypography.jakarta(
                  size: 10.5,
                  weight: FontWeight.w600,
                  color: AppColors.accentText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _subtitleLine() {
    final real = _realDetails;
    if (real == null) {
      return widget.comic.sourceMangaUrl != null
          ? ''
          : 'Kaze Aoyama · Berlangsung';
    }
    final parts = [
      if (real.author != null && real.author!.isNotEmpty) real.author!,
      _statusLabel(real.status),
    ].where((s) => s.isNotEmpty);
    return parts.join(' · ');
  }

  String _statusLabel(SourceMangaStatus status) => switch (status) {
    SourceMangaStatus.ongoing => 'Berlangsung',
    SourceMangaStatus.completed => 'Tamat',
    SourceMangaStatus.hiatus => 'Hiatus',
    SourceMangaStatus.cancelled => 'Dihentikan',
    SourceMangaStatus.unknown => '',
  };

  /// Chapter list top-down dari total ke 1. Pakai data asli kalau ada
  /// (lihat [_realChapters]), kalau tidak pakai demo prototipe. Progres
  /// baca per-chapter (lihat [_Chapter.progressLabel]) diambil dari
  /// `Comic.chapterProgress`; `history` tetap dipakai sebagai fallback/
  /// posisi terakhir biar "Lanjut Baca" tetap cepat.
  List<_Chapter> _chaptersToShow(Comic comic) {
    final progress = _inProgressEntry(comic);
    final bookmarked = ref
        .watch(bookmarksProvider)
        .where((b) => b.comicId == comic.id)
        .toList();
    final real = _realChapters;
    if (real == null) return _makeDemoChapters(comic, progress, bookmarked);
    final total = real.length;
    return [
      for (var i = 0; i < real.length; i++)
        _buildChapter(
          num: total - i,
          title: real[i].name,
          date: _relativeDate(real[i].dateUpload),
          chapterUrl: real[i].url,
          comic: comic,
          progress: progress,
          bookmarked: bookmarked,
        ),
    ];
  }

  /// Entri history untuk komik ini (posisi baca terakhir), kalau ada.
  HistoryEntry? _inProgressEntry(Comic comic) {
    return ref.watch(
      historyProvider.select(
        (list) => list.where((h) => h.comicId == comic.id).firstOrNull,
      ),
    );
  }

  _Chapter _buildChapter({
    required int num,
    required String title,
    required String date,
    String? chapterUrl,
    required Comic comic,
    required HistoryEntry? progress,
    required List<BookmarkEntry> bookmarked,
  }) {
    final isCurrent =
        progress != null &&
        (chapterUrl != null && progress.chapterUrl != null
            ? sameChapterIdentity(progress.chapterUrl, chapterUrl)
            : progress.chNum == num);
    final savedProgress = comic.progressForChapter(num, chapterUrl: chapterUrl);
    final effectiveProgress = isCurrent
        ? ChapterProgress(
            page: progress.page,
            pages: progress.pages,
            chapterUrl: progress.chapterUrl,
            chapterLabel: progress.chapterLabel,
          )
        : savedProgress;
    // Bukan `num < comic.read` (chapter terjauh yang pernah dibuka) — itu
    // salah nandain chapter LAMA sebagai "sudah dibaca" kalau user baru
    // baca satu chapter TERBARU (nomor besar) duluan, padahal belum pernah
    // buka yang lama sama sekali. Pakai [Comic.readChapters] (per-chapter,
    // ditandai saat halaman terakhirnya benar-benar tercapai).
    final fullyRead =
        comic.isChapterRead(num, chapterUrl: chapterUrl) ||
        (effectiveProgress != null &&
            effectiveProgress.pages > 0 &&
            effectiveProgress.page >= effectiveProgress.pages);
    return _Chapter(
      num: num,
      title: title,
      date: date,
      sourceUrl: chapterUrl,
      read: fullyRead,
      progressLabel:
          (effectiveProgress != null &&
              !fullyRead &&
              effectiveProgress.page > 0 &&
              effectiveProgress.pages > 0)
          ? 'Hal ${effectiveProgress.page}/${effectiveProgress.pages}'
          : null,
      hasBookmark: bookmarked.any(
        (entry) => BookmarksNotifier.matchesChapter(
          entry,
          comicId: comic.id,
          chapterNum: num,
          chapterUrl: chapterUrl,
        ),
      ),
    );
  }

  String _relativeDate(DateTime? date) {
    if (date == null) return '';
    final diff = DateTime.now().difference(date);
    if (diff.inHours < 24) return 'Hari ini';
    if (diff.inDays < 2) return 'Kemarin';
    if (diff.inDays < 7) return '${diff.inDays} hari lalu';
    if (diff.inDays < 30) return '${(diff.inDays / 7).floor()} minggu lalu';
    return '${(diff.inDays / 30).floor()} bulan lalu';
  }

  List<_Chapter> _makeDemoChapters(
    Comic comic,
    HistoryEntry? progress,
    List<BookmarkEntry> bookmarked,
  ) {
    final total = comic.ch;
    return [
      for (var i = total; i >= 1; i--)
        _buildChapter(
          num: i,
          title: 'Chapter $i',
          date: i > total - 4
              ? '2 hari lalu'
              : i > total - 8
              ? '1 minggu lalu'
              : '${total - i} minggu lalu',
          comic: comic,
          progress: progress,
          bookmarked: bookmarked,
        ),
    ];
  }

  void _openReader(
    BuildContext context,
    Comic comic,
    int chapter, [
    String? chapterUrl,
  ]) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderScreen(
          comic: comic,
          chapter: chapter,
          fromDetail: true,
          sourceChapters: _realChapters,
          initialChapterUrl: chapterUrl ?? _urlForChapterNum(chapter),
        ),
      ),
    );
  }

  String? _urlForChapterNum(int chapter) {
    final chapters = _realChapters;
    if (chapters == null) return null;
    final index = chapters.length - chapter;
    if (index < 0 || index >= chapters.length) return null;
    return chapters[index].url;
  }

  Future<void> _openCollectionPicker(
    BuildContext context,
    WidgetRef ref,
    Comic current,
  ) async {
    final collections = ref.read(collectionsProvider);
    final library = ref.read(libraryProvider);
    final inLibrary = library.any((c) => c.id == current.id);
    final duplicates = inLibrary
        ? const <Comic>[]
        : library
              .where(
                (saved) =>
                    saved.id != current.id &&
                    sameLibraryTitle(saved.title, current.title),
              )
              .toList();
    var duplicateAction = DuplicateComicAction.keepBoth;
    if (duplicates.isNotEmpty) {
      duplicateAction = await showDuplicateComicSheet(
        context,
        title: current.title,
        duplicateSources: duplicates.map((comic) => comic.src).toSet().toList(),
      );
      if (!context.mounted || duplicateAction == DuplicateComicAction.cancel) {
        return;
      }
    }

    Future<void> assign(String collectionId, String collectionName) async {
      if (inLibrary) {
        await ref
            .read(libraryProvider.notifier)
            .moveToCollection(current.id, collectionId);
        if (context.mounted) AppToast.show(context, 'Dipindahkan koleksi');
      } else {
        // Isi total chapter sungguhan (comic dari discover awalnya ch: 0
        // karena belum ada info sampai fetchChapterList selesai). Isi juga
        // lastChapterUrl (chapter terbaru saat ini, list newest-first) —
        // baseline buat UpdatesNotifier deteksi chapter baru nanti.
        final chapters = _realChapters;
        final toSave = chapters == null
            ? current
            : Comic(
                id: current.id,
                title: current.title,
                src: current.src,
                hue: current.hue,
                ch: chapters.length,
                unread: current.unread,
                read: current.read,
                coverUrl: current.coverUrl,
                coverHeaders: current.coverHeaders,
                sourceMangaUrl: current.sourceMangaUrl,
                lastChapterUrl: chapters.isNotEmpty ? chapters.first.url : null,
              );
        final notifier = ref.read(libraryProvider.notifier);
        if (duplicateAction == DuplicateComicAction.replaceExisting) {
          await notifier.replaceByTitle(toSave, collectionId: collectionId);
          if (context.mounted) {
            AppToast.show(context, 'Versi lama diganti di $collectionName');
          }
        } else {
          await notifier.add(toSave, collectionId: collectionId);
          if (context.mounted) {
            AppToast.show(context, 'Ditambahkan ke $collectionName');
          }
        }
      }
    }

    await showCollectionPickerSheet(
      context,
      title: inLibrary ? 'Pindahkan ke koleksi' : 'Simpan ke koleksi',
      collections: [
        for (final col in collections)
          SheetCollection(
            id: col.id,
            name: col.name,
            count: library.where((c) => c.col == col.id).length,
            selected: inLibrary && current.col == col.id,
          ),
      ],
      onPick: (id) async {
        final col = collections.firstWhere((c) => c.id == id);
        await assign(col.id, col.name);
      },
      onCreateAndPick: (name) async {
        final id = await ref.read(collectionsProvider.notifier).create(name);
        await assign(id, name);
      },
      onRemove: inLibrary
          ? () async {
              await ref.read(libraryProvider.notifier).remove(current.id);
              if (context.mounted) {
                AppToast.show(context, 'Penyimpanan komik dibatalkan');
              }
            }
          : null,
    );
  }
}

class _Chapter {
  const _Chapter({
    required this.num,
    required this.title,
    required this.date,
    required this.read,
    required this.hasBookmark,
    this.sourceUrl,
    this.progressLabel,
  });

  final int num;
  final String title;
  final String date;
  final String? sourceUrl;
  final bool read;

  /// Progres baca yang belum tuntas, mis. "Hal 10/40" — null kalau sudah
  /// tuntas dibaca ([read] true) atau belum pernah disentuh.
  final String? progressLabel;

  /// true kalau ada bookmark ("momen epic") di chapter ini — lihat
  /// lib/data/bookmarks_state.dart.
  final bool hasBookmark;
}

class _ChapterRow extends ConsumerWidget {
  const _ChapterRow({
    super.key,
    required this.comic,
    required this.chapter,
    required this.onTap,
  });

  final Comic comic;
  final _Chapter chapter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloaded = ref.watch(
      downloadsProvider.select(
        (set) => set.contains('${comic.id}-${chapter.num}'),
      ),
    );

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      highlightColor: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          chapter.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.jakarta(
                            size: 14,
                            weight: FontWeight.w600,
                            color: chapter.read
                                ? AppColors.textFaint
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (chapter.hasBookmark) ...[
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.bookmark_rounded,
                          size: 13,
                          color: AppColors.accentText,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    chapter.date,
                    style: AppTypography.jakarta(
                      size: 11.5,
                      weight: FontWeight.w400,
                      color: AppColors.textFaint,
                    ),
                  ),
                ],
              ),
            ),
            if (chapter.read) ...[
              Text(
                'Dibaca',
                style: AppTypography.jakarta(
                  size: 10.5,
                  weight: FontWeight.w600,
                  color: const Color(0xFF5A5A6A),
                ),
              ),
              const SizedBox(width: 12),
            ] else if (chapter.progressLabel != null) ...[
              Text(
                chapter.progressLabel!,
                style: AppTypography.jakarta(
                  size: 10.5,
                  weight: FontWeight.w700,
                  color: AppColors.accentText,
                ),
              ),
              const SizedBox(width: 12),
            ],
            InkWell(
              onTap: () {
                final nowDownloaded = ref
                    .read(downloadsProvider.notifier)
                    .toggle(comic.id, chapter.num);
                AppToast.show(
                  context,
                  nowDownloaded ? 'Chapter diunduh' : 'Unduhan dihapus',
                );
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: downloaded
                        ? const Color(0x801E88C8)
                        : AppColors.borderStrong,
                  ),
                ),
                child: Icon(
                  downloaded ? AppIcons.downloaded : AppIcons.download,
                  size: 15,
                  color: downloaded ? AppColors.accent : AppColors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
