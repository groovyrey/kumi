import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../config.dart';
import '../models/media_item.dart';
import '../services/favorites.dart';
import '../theme/app_theme.dart';
import 'focus_ring.dart';

/// Rounded poster card. When [width] is null it fills the parent width, so the
/// same widget works inside rails and inside grid cells.
class MediaPoster extends StatelessWidget {
  const MediaPoster({
    super.key,
    required this.item,
    this.width,
    this.onTap,
    this.rank,
    this.showTitle = true,
    this.showFavorite = true,
  });

  final MediaItem item;
  final double? width;
  final VoidCallback? onTap;

  /// When set, a leaderboard-style "#N" badge is drawn on the poster.
  final int? rank;
  final bool showTitle;
  final bool showFavorite;

  @override
  Widget build(BuildContext context) {
    Widget poster = AspectRatio(
      aspectRatio: 2 / 3,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: BoxDecoration(
              color: context.appSurface,
              borderRadius: BorderRadius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: item.posterUrl.isEmpty
                ? _placeholder(context)
                : Image.network(
                    item.posterUrl,
                    fit: BoxFit.cover,
                    cacheWidth: kTvMode ? 342 : null,
                    errorBuilder: (_, __, ___) => _placeholder(context),
                  ),
          ),
          if (showFavorite)
            Positioned(
              top: 8,
              right: 8,
              child: ListenableBuilder(
                listenable: Favorites.instance,
                builder: (context, _) {
                  final saved = Favorites.instance.contains(item);
                  return _FavoriteButton(item: item, saved: saved);
                },
              ),
            ),
          if (rank != null)
            Positioned(left: 7, bottom: 7, child: _RankBadge(rank: rank!)),
        ],
      ),
    );

    if (width != null) {
      poster = SizedBox(width: width, child: poster);
    }
    if (kTvMode) {
      poster = FocusRing(onTap: onTap, child: poster);
    }

    return GestureDetector(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          poster,
          if (showTitle) ...[
            const SizedBox(height: 8),
            Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.appTextTheme.bodyMedium?.copyWith(
                color: context.appOnSurface,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _placeholder(BuildContext context) {
    return Center(
      child: Icon(
        PhosphorIcons.filmSlate(),
        size: 32,
        color: context.appOnSurfaceVariant,
      ),
    );
  }
}

/// Leaderboard-style "#N" rank badge drawn over a poster.
class _RankBadge extends StatelessWidget {
  const _RankBadge({required this.rank});

  final int rank;

  @override
  Widget build(BuildContext context) {
    final featured = rank <= 5;
    return Container(
      width: 34,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: featured
            ? context.appAccent
            : Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(
        '$rank',
        style: context.appTextTheme.labelSmall?.copyWith(
          color: featured ? context.appOnAccent : Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 15,
          height: 1,
        ),
      ),
    );
  }
}

class _FavoriteButton extends StatelessWidget {
  const _FavoriteButton({required this.item, required this.saved});

  final MediaItem item;
  final bool saved;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Favorites.instance.toggle(item),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          shape: BoxShape.circle,
        ),
        child: Icon(
          saved
              ? PhosphorIcons.heart(PhosphorIconsStyle.fill)
              : PhosphorIcons.heart(),
          size: 16,
          color: saved ? AppColors.star : Colors.white,
        ),
      ),
    );
  }
}
