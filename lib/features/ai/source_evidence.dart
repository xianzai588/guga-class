import 'session.dart' show Data;
import 'web_search.dart';

/// 消息中保留短证据，不把网页正文或用户检索词写入事件流。
/// 来源日期只是原文中的日历值，日期含义由上下文决定。
class SourceEvidence {
  String summary = '';
  String page = '';
  String located = '';
  Uri? address;
  bool get read => page.isNotEmpty;
  String get evidence => located.isNotEmpty
      ? located
      : read
      ? page
      : summary;

  static final _date = RegExp(
    r'(?<!\d)((?:19|20)\d{2})[./年-]\s*(\d{1,2})[./月-]\s*(\d{1,2})日?(?!\d)',
  );

  static List<String> datesIn(String text) {
    final dates = <String>{};
    for (final match in _date.allMatches(text)) {
      final year = int.parse(match[1]!);
      final month = int.parse(match[2]!);
      final day = int.parse(match[3]!);
      final value = DateTime.utc(year, month, day);
      if (value.year == year && value.month == month && value.day == day) {
        dates.add(match[0]!);
        if (dates.length == 8) break;
      }
    }
    return dates.toList();
  }

  Data record(SearchSource source, int id, String response) {
    final visible = response.replaceAll(
      RegExp(r'\x60{3}[\s\S]*?\x60{3}|\x60[^\x60\n]*\x60'),
      '',
    );
    final claims = visible
        .split(RegExp(r'(?<=[。！？\n])'))
        .where(
          (s) =>
              citationNumbers(s).contains(id) || s.contains('(${source.uri})'),
        );
    final claim = claims.take(2).join().trim();
    final clip = String.fromCharCodes(evidence.runes.take(480));
    final dates = datesIn(clip);
    return {
      ...source.toJson(),
      'pageRead': read,
      if (read && address != null && address != source.uri.removeFragment())
        'readUrl': address.toString(),
      if (clip.isNotEmpty) 'evidence': clip,
      if (claim.isNotEmpty)
        'claim': String.fromCharCodes(claim.runes.take(300)),
      if (dates.isNotEmpty) 'dates': dates,
    };
  }
}
