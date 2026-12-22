import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import 'resolver_service.dart';

/// Direct playback through the YFlix public stream API (playapi.cyou), the
/// upstream the original resolver integration was reverse engineered from.
/// It aggregates many providers and returns ready-to-play URLs.
class PlayapiService {
  PlayapiService({http.Client? client}) : _client = client ?? http.Client();

  static const providerName = 'yflix';
  static const providerLabel = 'YFlix';
  static const baseUrl = 'https://playapi.cyou';

  static const _headers = {
    'accept': 'application/json',
    'user-agent': AppConfig.webUserAgent,
    'referer': 'https://yflix.in/',
  };

  final http.Client _client;

  Uri _uri({
    required String type,
    required int id,
    int season = 1,
    int episode = 1,
  }) {
    final path = type == 'tv'
        ? '/api/streams/tv/$id'
        : '/api/streams/movie/$id';
    return Uri.parse('$baseUrl$path').replace(
      queryParameters: type == 'tv'
          ? {'season': '$season', 'episode': '$episode'}
          : null,
    );
  }

  /// Resolves the best direct stream for a title. Throws [ResolveFailure]
  /// when the API is unreachable or returns nothing playable.
  Future<ResolvedSource> resolve({
    required String type,
    required int id,
    int season = 1,
    int episode = 1,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            _uri(type: type, id: id, season: season, episode: episode),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      throw const ResolveFailure('Failed to reach YFlix.');
    }
    if (response.statusCode != 200) {
      throw ResolveFailure('YFlix error ${response.statusCode}.');
    }

    List<dynamic> streams;
    try {
      final data = jsonDecode(response.body);
      streams = data is Map<String, dynamic> && data['streams'] is List
          ? data['streams'] as List
          : const [];
    } catch (_) {
      streams = const [];
    }

    final candidates = _rankedStreams(streams);
    if (candidates.isEmpty) {
      throw const ResolveFailure('YFlix returned nothing playable.');
    }
    final best = candidates.first;
    final seenLabels = <String>{};
    final qualities = <QualityOption>[
      for (final candidate in candidates)
        if (seenLabels.add(candidate.label))
          QualityOption(label: candidate.label, url: candidate.url),
    ];
    return ResolvedSource(
      playUrl: best.url,
      quality: best.quality,
      provider: providerName,
      headers: const {
        'referer': 'https://yflix.in/',
        'user-agent': AppConfig.webUserAgent,
      },
      qualities: qualities,
    );
  }

  /// Direct streams ranked best first. Entries that point at download or
  /// redirect pages instead of media are skipped; HLS wins ties because it
  /// adapts to the connection.
  static List<_StreamCandidate> _rankedStreams(List<dynamic> streams) {
    final candidates = <_StreamCandidate>[
      for (final entry in streams)
        if (entry is Map)
          if (_StreamCandidate.from(entry.cast<String, dynamic>())
              case final candidate?)
            candidate,
    ];
    candidates.sort((a, b) => b.score.compareTo(a.score));
    if (kTvMode) {
      // Low-power TV chips decode 720p reliably; anything higher stutters
      // or runs out of memory. Keep the full order as a fallback.
      final light = [
        for (final c in candidates)
          if (c.pixels <= 720) c,
      ];
      if (light.isNotEmpty) {
        final rest = [
          for (final c in candidates)
            if (!light.contains(c)) c,
        ];
        return [...light, ...rest];
      }
    }
    return candidates;
  }

  static bool isWrapperHost(String host) {
    return host.endsWith('play4u.pages.dev') || host.endsWith('hubcloud.mov');
  }
}

class _StreamCandidate {
  const _StreamCandidate({
    required this.url,
    required this.quality,
    required this.provider,
    required this.score,
  });

  final String url;
  final String quality;
  final String provider;
  final int score;

  String get label => '$quality, $provider';

  int get pixels =>
      int.tryParse(quality.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  static final _filePattern = RegExp(r'\.(mp4|mkv)(\?|$)');

  static _StreamCandidate? from(Map<String, dynamic> entry) {
    final url = entry['url'];
    if (url is! String || url.isEmpty) return null;
    final host = Uri.tryParse(url)?.host ?? '';
    if (PlayapiService.isWrapperHost(host)) return null;
    final isHls = url.contains('.m3u8');
    if (!isHls && !_filePattern.hasMatch(url)) return null;
    final quality = entry['quality'] as String? ?? 'auto';
    final pixels = int.tryParse(quality.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    // Some providers expose short preview playlists; only prefer them when
    // nothing else is playable.
    final isPreview = url.toLowerCase().contains('preview');
    return _StreamCandidate(
      url: url,
      quality: quality,
      provider: entry['provider'] as String? ?? 'YFlix',
      score: pixels * 2 + (isHls ? 1 : 0) - (isPreview ? 5000 : 0),
    );
  }
}
