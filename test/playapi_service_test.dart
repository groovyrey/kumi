import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kumi/services/playapi_service.dart';
import 'package:kumi/services/resolver_service.dart';

void main() {
  const streamsBody = {
    'success': true,
    'streams': [
      {
        'url': 'https://play4u.pages.dev/?u=abc',
        'quality': '1080p',
        'provider': 'wrapper',
      },
      {
        'url': 'https://example.com/movie.mp4',
        'quality': '720p',
        'provider': 'file',
      },
      {
        'url': 'https://img1.hscow.com/a/index.m3u8?Expires=1',
        'quality': '1080p',
        'provider': 'hls',
      },
      {
        'url': 'https://example.com/low.mp4',
        'quality': '360p',
        'provider': 'file',
      },
    ],
  };

  test('picks the best direct stream and skips wrapper pages', () async {
    final service = PlayapiService(
      client: MockClient((request) async {
        expect(
          request.url.toString(),
          'https://playapi.cyou/api/streams/movie/550',
        );
        return http.Response(jsonEncode(streamsBody), 200);
      }),
    );

    final source = await service.resolve(type: 'movie', id: 550);

    expect(source.playUrl, 'https://img1.hscow.com/a/index.m3u8?Expires=1');
    expect(source.quality, '1080p');
    expect(source.provider, 'yflix');
    expect(source.headers['referer'], 'https://yflix.in/');
    expect(source.qualities.first.label, '1080p, hls');
    expect(source.qualities.length, 3);
  });

  test('prefers a full file over a higher-quality preview playlist',
      () async {
    final service = PlayapiService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'streams': [
              {
                'url': 'https://img1.hscow.com/a/index_preview_1.m3u8',
                'quality': '1080p',
              },
              {
                'url': 'https://example.com/full.mkv',
                'quality': '720p',
              },
            ],
          }),
          200,
        ),
      ),
    );

    final source = await service.resolve(type: 'movie', id: 1);

    expect(source.playUrl, 'https://example.com/full.mkv');
  });

  test('passes season and episode for series', () async {
    final service = PlayapiService(
      client: MockClient((request) async {
        expect(request.url.path, '/api/streams/tv/1399');
        expect(request.url.queryParameters, {
          'season': '2',
          'episode': '5',
        });
        return http.Response(jsonEncode(streamsBody), 200);
      }),
    );

    await service.resolve(type: 'tv', id: 1399, season: 2, episode: 5);
  });

  test('throws ResolveFailure when nothing is playable', () async {
    final service = PlayapiService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'streams': [
              {'url': 'https://hubcloud.mov/drive/x'},
            ],
          }),
          200,
        ),
      ),
    );

    expect(
      () => service.resolve(type: 'movie', id: 1),
      throwsA(isA<ResolveFailure>()),
    );
  });
}
