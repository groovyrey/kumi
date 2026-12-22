import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../models/media_item.dart';
import '../services/screen_time.dart';
import '../services/tmdb_service.dart';
import '../services/version_checker.dart';
import '../services/watch_history.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/focus_ring.dart';
import '../widgets/media_poster.dart';
import '../widgets/section_header.dart';
import '../widgets/trending_carousel.dart';
import '../widgets/web_controls.dart';
import 'detail_screen.dart';
import 'for_you_screen.dart';
import 'player_screen.dart';

/// Landing feed: a tab strip over a center-focused trending carousel, then
/// the For you grid, continue watching, watch history and screen time.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _tabs = ['Trending', 'New', 'Movies', 'Series', 'TV shows'];

  final WatchHistory _history = WatchHistory.instance;
  final TmdbService _tmdb = TmdbService();

  final Map<int, List<MediaItem>> _feeds = {};
  final Set<int> _loadingTabs = {};
  int _tab = 0;

  List<MediaItem> _forYou = [];

  VersionInfo? _update;

  @override
  void initState() {
    super.initState();
    _checkForUpdate();
    _loadTab(0);
    _loadForYou();
  }

  Future<void> _checkForUpdate() async {
    final app = context.read<AppState>();
    final update = await VersionChecker().check(
      includePrerelease: app.updateChannel == UpdateChannel.beta,
      enabled: app.autoCheckUpdates,
    );
    if (!mounted || update == null) return;
    setState(() => _update = update);
  }

  Future<void> _loadForYou() async {
    try {
      final page = await _tmdb.popularMoviesPage();
      if (!mounted) return;
      setState(() => _forYou = page.items.take(6).toList());
    } catch (_) {
      // The rest of the page still works without the For you grid.
    }
  }

  Future<List<MediaItem>> _fetchTab(int tab) async {
    switch (tab) {
      case 0:
        final pages = await Future.wait([
          _tmdb.popularMoviesPage(),
          _tmdb.popularSeriesPage(),
        ]);
        return _interleave(pages[0].items, pages[1].items);
      case 1:
        final pages = await Future.wait([
          _tmdb.nowPlayingMoviesPage(),
          _tmdb.onTheAirSeriesPage(),
        ]);
        return _interleave(pages[0].items, pages[1].items);
      case 2:
        return (await _tmdb.popularMoviesPage()).items;
      case 3:
        return (await _tmdb.popularSeriesPage()).items;
      default:
        return (await _tmdb.onTheAirSeriesPage()).items;
    }
  }

  List<MediaItem> _interleave(List<MediaItem> a, List<MediaItem> b) {
    final out = <MediaItem>[];
    for (var i = 0; i < a.length || i < b.length; i++) {
      if (i < a.length) out.add(a[i]);
      if (i < b.length) out.add(b[i]);
    }
    return out;
  }

  Future<void> _loadTab(int tab) async {
    if (_feeds.containsKey(tab) || _loadingTabs.contains(tab)) return;
    setState(() => _loadingTabs.add(tab));
    try {
      final items = await _fetchTab(tab);
      if (!mounted) return;
      setState(() => _feeds[tab] = items);
    } catch (_) {
      // Keep the spinner slot empty; tapping the tab again retries.
    } finally {
      if (mounted) setState(() => _loadingTabs.remove(tab));
    }
  }

  void _selectTab(int tab) {
    setState(() => _tab = tab);
    _loadTab(tab);
  }

  void _play(MediaItem item) {
    WatchHistory.instance.record(item);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          title: item.title,
          id: item.id,
          media: item.mediaType == 'tv' ? 'tvplay' : 'movie',
        ),
      ),
    );
  }

  void _moreInfo(MediaItem item) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DetailScreen(item: item)),
    );
  }

  Future<void> _openRelease(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  String _timeAgo(int epochMs) {
    if (epochMs <= 0) return '';
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(epochMs),
    );
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} hr ago';
    return '${diff.inDays} day ago';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_history, ScreenTime.instance]),
      builder: (context, _) {
        final entries = _history.entries;
        final feed = _feeds[_tab];
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_update case final VersionInfo update)
                _UpdateBanner(update: update, onOpen: _openRelease),
              _TabStrip(tabs: _tabs, selected: _tab, onSelect: _selectTab),
              const SizedBox(height: 14),
              if (feed != null && feed.isNotEmpty)
                TrendingCarousel(items: feed, onOpen: _moreInfo)
              else
                SizedBox(
                  height: 400,
                  child: Center(
                    child: _loadingTabs.contains(_tab)
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : TextButton(
                            onPressed: () => _loadTab(_tab),
                            child: const Text('Could not load titles, retry'),
                          ),
                  ),
                ),
              SectionHeader(
                title: 'For you',
                actionLabel: 'See all',
                onAction: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ForYouScreen(
                      fetch: (page) => _tmdb.popularMoviesPage(page: page),
                    ),
                  ),
                ),
              ),
              if (_forYou.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 14,
                          childAspectRatio: 2 / 3,
                        ),
                    itemCount: _forYou.length.clamp(0, 4),
                    itemBuilder: (context, i) => MediaPoster(
                      item: _forYou[i],
                      showTitle: false,
                      onTap: () => _moreInfo(_forYou[i]),
                    ),
                  ),
                ),
              if (entries.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
                  child: Text(
                    'CONTINUE WATCHING',
                    style: context.appTextTheme.labelSmall?.copyWith(
                      color: context.appAccent,
                    ),
                  ),
                ),
                SizedBox(
                  height: 200,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: entries.take(10).length,
                    itemBuilder: (context, i) {
                      final e = entries.take(10).toList()[i];
                      return Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: _ContinueCard(
                          entry: e,
                          onTap: () => _play(e.item),
                        ),
                      );
                    },
                  ),
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 4),
                  child: SurfaceCard(
                    child: Column(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: context.appAccentSoft,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            PhosphorIcons.playCircle(),
                            size: 28,
                            color: context.appAccent,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Nothing watched yet',
                          textAlign: TextAlign.center,
                          style: context.appTextTheme.titleMedium?.copyWith(
                            color: context.appOnSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Everything you watch shows up here, ready to continue.',
                          textAlign: TextAlign.center,
                          style: context.appTextTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              if (entries.isNotEmpty && !kTvMode) ...[
                SectionHeader(
                  title: 'Watch history',
                  actionLabel: 'Clear all',
                  onAction: () => _history.clear(),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: SurfaceCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final entry in entries) ...[
                          _HistoryTile(
                            entry: entry,
                            onTap: () => _play(entry.item),
                            onRemove: () => _history.remove(entry),
                            timeAgo: _timeAgo(entry.watchedAt),
                          ),
                          Container(height: 1, color: AppColors.cardBorder),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
              if (!kTvMode)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
                  child: _ScreenTimeCard(),
                ),
              const SizedBox(height: 28),
            ],
          ),
        );
      },
    );
  }
}

/// Horizontal category strip at the top of the home feed.
class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.tabs,
    required this.selected,
    required this.onSelect,
  });

  final List<String> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: tabs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 22),
        itemBuilder: (context, i) {
          final active = i == selected;
          final label = Center(
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 150),
              style: context.appTextTheme.titleMedium!.copyWith(
                fontSize: 16,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active
                    ? context.appOnSurface
                    : context.appOnSurfaceVariant,
              ),
              child: Text(tabs[i]),
            ),
          );
          return kTvMode
              ? FocusRing(radius: 999, onTap: () => onSelect(i), child: label)
              : GestureDetector(
                  onTap: () => onSelect(i),
                  behavior: HitTestBehavior.opaque,
                  child: label,
                );
        },
      ),
    );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({required this.update, required this.onOpen});

  final VersionInfo update;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(20, 14, 20, 2),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: context.appAccentSoft,
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: context.appAccent.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(PhosphorIcons.megaphone(), size: 20, color: context.appAccent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Kumi ${update.version} is out',
              style: context.appTextTheme.titleMedium?.copyWith(
                color: context.appOnSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: () => onOpen(update.url),
            child: Text('Update', style: TextStyle(color: context.appAccent)),
          ),
        ],
      ),
    );
  }
}

class _ScreenTimeCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final screenTime = ScreenTime.instance;
    final week = screenTime.last7;
    final today = screenTime.todaySeconds;
    final total = week.fold<int>(0, (sum, day) => sum + day.$2);
    final average = total ~/ 7;
    final maxDay = week.fold<int>(1, (max, day) => day.$2 > max ? day.$2 : max);
    final sections =
        screenTime.sections.entries.where((e) => e.value > 0).toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    final now = DateTime.now();

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(PhosphorIcons.timer(), size: 20, color: context.appAccent),
              const SizedBox(width: 8),
              Text(
                'Screen time',
                style: context.appTextTheme.titleMedium?.copyWith(
                  color: context.appOnSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _stat(context, 'Today', _fmt(today)),
              _stat(context, 'This week', _fmt(total)),
              _stat(context, 'Daily average', _fmt(average)),
            ],
          ),
          const SizedBox(height: 16),
          Container(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (day, seconds) in week)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _DayBar(
                      seconds: seconds,
                      max: maxDay,
                      isToday:
                          day.year == now.year &&
                          day.month == now.month &&
                          day.day == now.day,
                      label: _weekdayLetter(day),
                    ),
                  ),
                ),
            ],
          ),
          if (sections.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(height: 1, color: AppColors.cardBorder),
            const SizedBox(height: 14),
            Text(
              'TODAY BY SECTION',
              style: context.appTextTheme.labelSmall?.copyWith(
                color: context.appAccent,
                fontSize: 10,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in sections.take(6))
                  _SectionChip(label: entry.key, minutes: _fmt(entry.value)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _fmt(int seconds) {
    final m = seconds ~/ 60;
    if (m < 1) return '<1m';
    if (m < 60) return '${m}m';
    return '${m ~/ 60}h ${(m % 60)}m';
  }

  String _weekdayLetter(DateTime day) =>
      const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][day.weekday - 1];

  Widget _stat(
    BuildContext context,
    String label,
    String value, {
    bool accentValue = false,
  }) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: context.appTextTheme.labelSmall?.copyWith(
              fontSize: 10,
              color: accentValue
                  ? context.appAccent
                  : context.appOnSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: context.appTextTheme.titleMedium?.copyWith(
              color: accentValue ? context.appAccent : context.appOnSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayBar extends StatelessWidget {
  const _DayBar({
    required this.seconds,
    required this.max,
    required this.isToday,
    required this.label,
  });

  final int seconds;
  final int max;
  final bool isToday;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ratio = max <= 0 ? 0.04 : (seconds / max).clamp(0.04, 1.0).toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          height: 4 + 40 * ratio,
          decoration: BoxDecoration(
            color: isToday ? context.appAccent : context.appAccentSoft,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: context.appTextTheme.labelSmall?.copyWith(
            fontSize: 10,
            color: isToday ? context.appAccent : context.appOnSurfaceVariant,
            fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _SectionChip extends StatelessWidget {
  const _SectionChip({required this.label, required this.minutes});

  final String label;
  final String minutes;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: context.appSurfaceVariant,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$label, $minutes',
        style: context.appTextTheme.labelSmall?.copyWith(
          color: context.appOnSurface,
          fontSize: 11,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.entry, required this.onTap});

  static const width = 120.0;

  final WatchEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final height = width * 1.4;
    final item = entry.item;
    final card = SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: context.appSurface,
              borderRadius: BorderRadius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (item.posterUrl.isEmpty)
                  Center(
                    child: Icon(
                      PhosphorIcons.filmSlate(),
                      size: 30,
                      color: context.appOnSurfaceVariant,
                    ),
                  )
                else
                  Image.network(
                    item.posterUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Center(
                      child: Icon(
                        PhosphorIcons.filmSlate(),
                        size: 30,
                        color: context.appOnSurfaceVariant,
                      ),
                    ),
                  ),
                Positioned(
                  top: 6,
                  left: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      item.mediaType == 'tv' ? 'TV' : 'MOVIE',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      PhosphorIcons.play(PhosphorIconsStyle.fill),
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.appTextTheme.bodyMedium?.copyWith(
              color: context.appOnSurface,
            ),
          ),
        ],
      ),
    );
    return kTvMode
        ? FocusRing(onTap: onTap, child: card)
        : GestureDetector(onTap: onTap, child: card);
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.entry,
    required this.onTap,
    required this.onRemove,
    required this.timeAgo,
  });

  final WatchEntry entry;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final String timeAgo;

  @override
  Widget build(BuildContext context) {
    final item = entry.item;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 60,
              decoration: BoxDecoration(
                color: context.appSurface,
                borderRadius: BorderRadius.circular(8),
              ),
              clipBehavior: Clip.antiAlias,
              child: item.posterUrl.isEmpty
                  ? Icon(
                      PhosphorIcons.filmSlate(),
                      size: 18,
                      color: context.appOnSurfaceVariant,
                    )
                  : Image.network(
                      item.posterUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Icon(
                        PhosphorIcons.filmSlate(),
                        size: 18,
                        color: context.appOnSurfaceVariant,
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.appTextTheme.bodyLarge?.copyWith(
                      color: context.appOnSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${item.mediaType == 'tv' ? 'TV' : 'MOVIE'}'
                    '${timeAgo.isEmpty ? '' : ', $timeAgo'}',
                    style: context.appTextTheme.bodySmall?.copyWith(
                      color: context.appOnSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove from history',
              onPressed: onRemove,
              icon: Icon(
                PhosphorIcons.x(),
                size: 18,
                color: context.appOnSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
