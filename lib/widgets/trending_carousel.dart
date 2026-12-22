import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../config.dart';
import '../models/genre.dart';
import '../models/media_item.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'focus_ring.dart';
import 'info_chip.dart';

/// Center-focused poster carousel with the selected title's year, name,
/// pills and pagination dots underneath.
class TrendingCarousel extends StatefulWidget {
  const TrendingCarousel({
    super.key,
    required this.items,
    required this.onOpen,
  });

  final List<MediaItem> items;
  final ValueChanged<MediaItem> onOpen;

  @override
  State<TrendingCarousel> createState() => _TrendingCarouselState();
}

class _TrendingCarouselState extends State<TrendingCarousel> {
  static const _dots = 5;

  final PageController _controller = PageController(
    viewportFraction: 0.6,
    initialPage: 0,
  );
  int _index = 0;

  @override
  void didUpdateWidget(TrendingCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items)) {
      _index = 0;
      if (_controller.hasClients) _controller.jumpToPage(0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final selected = items[_index.clamp(0, items.length - 1)];
    String? genre;
    for (final id in selected.genreIds) {
      genre = Genre.nameFor(id);
      if (genre != null) break;
    }

    return Column(
      children: [
        SizedBox(
          height: 400,
          child: PageView.builder(
            controller: _controller,
            itemCount: items.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) {
              if (kTvMode) {
                return _card(context, i);
              }
              return AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final page =
                      _controller.hasClients &&
                          _controller.position.haveDimensions
                      ? _controller.page ?? _index.toDouble()
                      : _index.toDouble();
                  final distance = (page - i).abs().clamp(0.0, 1.0);
                  final scale = 1 - 0.14 * distance;
                  final opacity = 1 - 0.45 * distance;
                  return Transform.scale(
                    scale: scale,
                    child: Opacity(opacity: opacity, child: child),
                  );
                },
                child: _card(context, i),
              );
            },
          ),
        ),
        const SizedBox(height: 18),
        Text(
          releaseYear(selected.releaseDate),
          style: context.appTextTheme.bodySmall?.copyWith(
            color: context.appOnSurfaceVariant,
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            selected.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: context.appTextTheme.headlineMedium?.copyWith(
              color: context.appOnSurface,
              fontSize: 26,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (genre != null) InfoChip(label: genre),
            InfoChip(label: selected.mediaType == 'tv' ? 'Series' : 'Movie'),
            RatingChip(rating: selected.rating),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < _dots; i++)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _index % _dots
                      ? context.appOnSurface
                      : context.appOnSurface.withValues(alpha: 0.22),
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// One poster in the carousel, focusable with a TV remote.
  Widget _card(BuildContext context, int i) {
    final items = widget.items;
    void tap() => i == _index
        ? widget.onOpen(items[i])
        : _controller.animateToPage(
            i,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
          );
    final poster = Center(
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: items[i].posterUrl.isEmpty
              ? _placeholder(context)
              : Image.network(
                  items[i].posterUrl,
                  fit: BoxFit.cover,
                  cacheWidth: kTvMode ? 342 : null,
                  errorBuilder: (_, __, ___) => _placeholder(context),
                ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: kTvMode
          ? FocusRing(radius: 20, onTap: tap, child: poster)
          : GestureDetector(onTap: tap, child: poster),
    );
  }

  Widget _placeholder(BuildContext context) {
    return Container(
      color: context.appSurfaceVariant,
      child: Center(
        child: Icon(
          PhosphorIcons.filmSlate(),
          size: 48,
          color: context.appOnSurfaceVariant,
        ),
      ),
    );
  }
}
