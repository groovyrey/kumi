import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kumi/models/media_item.dart';
import 'package:kumi/theme/app_theme.dart';
import 'package:kumi/widgets/info_chip.dart';
import 'package:kumi/widgets/trending_carousel.dart';

void main() {
  testWidgets('trending carousel shows the selected title and its chips',
      (tester) async {
    AppColors.setThemeBrightness(Brightness.dark);
    const items = [
      MediaItem(
        id: 1,
        title: 'First Title',
        overview: '',
        posterPath: '',
        rating: 7.2,
        releaseDate: '2025-04-04',
        genreIds: [14],
        mediaType: 'movie',
      ),
      MediaItem(
        id: 2,
        title: 'Second Title',
        overview: '',
        posterPath: '',
        rating: 6.0,
        releaseDate: '2024-01-01',
        genreIds: [28],
        mediaType: 'tv',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: TrendingCarousel(items: items, onOpen: (_) {}),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('First Title'), findsOneWidget);
    expect(find.text('Fantasy'), findsOneWidget);
    expect(find.text('2025'), findsOneWidget);
    expect(find.byType(InfoChip), findsWidgets);
  });

  testWidgets('rating chip renders the score with one decimal',
      (tester) async {
    AppColors.setThemeBrightness(Brightness.dark);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: const Scaffold(body: Center(child: RatingChip(rating: 6.25))),
      ),
    );
    expect(find.text('6.3'), findsOneWidget);
  });
}
