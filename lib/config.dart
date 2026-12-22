/// True for the TV build (`--dart-define=KUMI_TV=true`): remote-first
/// navigation, lighter images and fewer heavy sections.
const bool kTvMode = bool.fromEnvironment('KUMI_TV');

class AppConfig {
  AppConfig._();

  static const tmdbApiKey = '3fd2be6f0c70a2a598f084ddfb75487c';
  static const tmdbBaseUrl = 'https://api.themoviedb.org/3';

  /// TVs get smaller images: less network, less decode memory, which matters
  /// on 1 GB devices.
  static String get tmdbImageBase => kTvMode
      ? 'https://image.tmdb.org/t/p/w342'
      : 'https://image.tmdb.org/t/p/w500';

  /// Resolver/proxy worker that returns native playable (MP4 / HLS) URLs for
  /// the direct-file providers. See worker8652 `/api/kumi/resolve`.
  static const resolverBase =
      'https://worker8652.appleflux.workers.dev/api/kumi';

  /// Optional user-supplied resolver base set from Settings; when non-empty it
  /// shadows [resolverBase]. Kept in [AppState], mutated before resolve calls.
  static String resolverBaseOverride = '';

  /// Browser-like user agent used for providers that reject unknown clients.
  static const webUserAgent =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36';
}

/// Native direct-file sources. These resolve to a playable MP4 or proxied HLS
/// URL through the resolver worker and are played with the media_kit player
/// (libmpv, with software decode fallback) — no WebView, no in-page ads.
class NativeSources {
  NativeSources._();

  static const providerNames = ['yflix', 'vidlink', 'vidlove'];
  static const providerLabels = {
    'yflix': 'YFlix',
    'vidlink': 'VidLink',
    'vidlove': '111Movies',
  };

  static List<({String name, String label})> get providers => [
    for (final n in providerNames) (name: n, label: providerLabels[n]!),
  ];
}

/// Embed/web sources. These are played inside the WebView with the ad layer
/// stripped by `EmbedAdGuard`; used as a fallback when no native source
/// resolves for a title.
class EmbedSources {
  EmbedSources._();

  static final List<
    (
      String name,
      String Function({
        required int id,
        required String media,
        int season,
        int episode,
      }),
    )
  >
  sources = [
    (
      'CineSrc',
      ({required id, required media, season = 1, episode = 1}) {
        final kind = media == 'tvplay' ? 'tv' : 'movie';
        final base = 'https://cinesrc.st/embed/$kind/$id';
        return media == 'tvplay' ? '$base/$season/$episode' : base;
      },
    ),
  ];
}
