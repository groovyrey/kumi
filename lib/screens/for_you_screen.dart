import 'package:flutter/material.dart';

import '../services/tmdb_service.dart';
import '../theme/app_theme.dart';
import '../widgets/lazy_media_grid.dart';

/// Full paginated "For you" grid opened from the home feed.
class ForYouScreen extends StatelessWidget {
  const ForYouScreen({super.key, required this.fetch});

  final Future<MediaPage> Function(int page) fetch;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appBackground,
      appBar: AppBar(
        backgroundColor: context.appBackground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'For you',
          style: context.appTextTheme.titleLarge?.copyWith(
            color: context.appOnSurface,
          ),
        ),
      ),
      body: LazyMediaGrid(fetch: fetch),
    );
  }
}
