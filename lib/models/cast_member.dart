import 'package:kumi/config.dart';

/// One actor from a TMDB credits response.
class CastMember {
  const CastMember({
    required this.name,
    required this.character,
    required this.profilePath,
  });

  final String name;
  final String character;
  final String profilePath;

  String get profileUrl =>
      profilePath.isEmpty ? '' : '${AppConfig.tmdbImageBase}$profilePath';

  factory CastMember.fromJson(Map<String, dynamic> json) {
    return CastMember(
      name: json['name'] as String? ?? '',
      character: json['character'] as String? ?? '',
      profilePath: json['profile_path'] as String? ?? '',
    );
  }
}
