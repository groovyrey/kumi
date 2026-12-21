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
    final path =
        type == 'tv' ? '/api/streams/tv/$id' : '/api/streams/movie/$id';
    return Uri.parse('$baseUrl$path').replace(
      queryParameters:
          type == 'tv' ? {'season': '$season', 'episode': '$episode'} : null,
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
          .get(_uri(type: type, id: id, season: season, episode: episode),
              headers: _headers)
          .timeout(const Duration(seconds: 20));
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

    final best = _bestStream(streams);
    if (best == null) {
      throw const ResolveFailure('YFlix returned nothing playable.');
    }
    return ResolvedSource(
      playUrl: best.url,
      quality: best.quality,
      provider: providerName,
      headers: const {
        'referer': 'https://yflix.in/',
        'user-agent': AppConfig.webUserAgent,
      },
    );
  }

  /// Picks the highest-quality direct stream. Entries that point at download
  /// or redirect pages instead of media are skipped; HLS wins ties because
  /// it adapts to the connection.
  static _StreamCandidate? _bestStream(List<dynamic> streams) {
    _StreamCandidate? best;
    for (final entry in streams) {
      if (entry is! Map) continue;
      final candidate = _StreamCandidate.from(entry.cast<String, dynamic>());
      if (candidate == null) continue;
      if (best == null || candidate.score > best.score) best = candidate;
    }
    return best;
  }

  static bool isWrapperHost(String host) {
    return host.endsWith('play4u.pages.dev') ||
        host.endsWith('hubcloud.mov');
  }
}

class _StreamCandidate {
  const _StreamCandidate({
    required this.url,
    required this.quality,
    required this.score,
  });

  final String url;
  final String quality;
  final int score;

  static final _filePattern = RegExp(r'\.(mp4|mkv)(\?|$)');

  static _StreamCandidate? from(Map<String, dynamic> entry) {
    final url = entry['url'];
    if (url is! String || url.isEmpty) return null;
    final host = Uri.tryParse(url)?.host ?? '';
    if (PlayapiService.isWrapperHost(host)) return null;
    final isHls = url.contains('.m3u8');
    if (!isHls && !_filePattern.hasMatch(url)) return null;
    final quality = entry['quality'] as String? ?? 'auto';
    final pixels =
        int.tryParse(quality.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    // Some providers expose short preview playlists; only prefer them when
    // nothing else is playable.
    final isPreview = url.toLowerCase().contains('preview');
    return _StreamCandidate(
      url: url,
      quality: quality,
      score: pixels * 2 + (isHls ? 1 : 0) - (isPreview ? 5000 : 0),
    );
  }
}
