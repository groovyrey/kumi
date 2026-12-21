const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// "2025-04-04" becomes "April 4, 2025". Empty or unparsable input is
/// returned untouched.
String formatReleaseDate(String isoDate) {
  final date = DateTime.tryParse(isoDate);
  if (date == null) return isoDate;
  return '${_months[date.month - 1]} ${date.day}, ${date.year}';
}

/// "2025-04-04" becomes "2025" (empty when there is no date).
String releaseYear(String isoDate) =>
    isoDate.length >= 4 ? isoDate.substring(0, 4) : isoDate;

/// 60983 becomes "61K", 950 stays "950".
String compactCount(int value) {
  if (value < 1000) return '$value';
  if (value < 1000000) {
    final thousands = value / 1000;
    return thousands >= 100
        ? '${thousands.round()}K'
        : '${thousands.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')}K';
  }
  return '${(value / 1000000).toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '')}M';
}
