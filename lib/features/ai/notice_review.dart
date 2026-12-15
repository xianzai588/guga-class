import 'dart:convert';

import 'web_search.dart';

/// 标题与摘要可用于排除明显不符的来源，不能证明站点身份。
class NoticeReview {
  NoticeReview(this.question, this.year);

  final String question;
  final int year;
  final _candidates = <Uri>{};
  bool _suspect = false;
  static final _year = RegExp(r'(?:19|20)\d{2}');
  static final _edition = RegExp(r'第[一二三四五六七八九十百零〇两\d]+届');
  static final _region = RegExp(r'([\u4e00-\u9fff]{2})(?:省|市|赛区|地区|自治区)');
  static final _weak = RegExp(
    r'转载|转发|往届|上届|上一届|历史回顾|非官方|未经核实|未找到.{0,12}(?:官方|主办方)|没有.{0,8}官方|地区不符|非本赛区|repost|unofficial|previous edition',
    caseSensitive: false,
  );
  static final _primary = RegExp(
    r'官方|官网|主办|组委会|委员会|organizer|official\b',
    caseSensitive: false,
  );
  static final _notice = RegExp(
    r'通知|公告|报名|赛程|规程|简章|announcement|registration',
    caseSensitive: false,
  );

  bool get requested =>
      (_primary.hasMatch(question) && _notice.hasMatch(question)) ||
      RegExp(r'(?:比赛|竞赛|大赛|赛事|赛区).{0,12}(?:日期|截止|时间|报名|赛程)').hasMatch(question);
  bool get needsReview => requested || (_suspect && _notice.hasMatch(question));
  bool get missing => needsReview && _candidates.isEmpty;
  bool accepts(Uri uri) => !needsReview || _candidates.contains(uri);

  void inspect(WebSearchResult result) {
    final years = _year.allMatches(question).map((m) => m[0]!).toSet();
    final expected =
        years.firstOrNull ?? '${question.contains('明年') ? year + 1 : year}';
    final editions = _edition.allMatches(question).map((m) => m[0]!);
    final regions = _region.allMatches(question).map((m) => m[1]!);
    for (final source in result.sources) {
      final title = source.title;
      final summary = result.excerpts[source.uri] ?? result.text;
      final actual = _year.allMatches(title).map((m) => m[0]!).toSet();
      if (_weak.hasMatch(title) ||
          _weak.hasMatch(summary) ||
          (actual.isNotEmpty && !actual.contains(expected)) ||
          !editions.every(title.contains) ||
          !regions.every(title.contains)) {
        _suspect = true;
        continue;
      }
      if (_primary.hasMatch(title) &&
          _notice.hasMatch(title) &&
          (actual.contains(expected) ||
              (actual.isEmpty && editions.isNotEmpty))) {
        _candidates.add(source.uri);
      }
    }
  }

  static const insufficient = '未取得能对应本次要求的主办方通知，赛事日期和截止时间仍未知。未用这些日期安排计划。';
  String summary(List<SearchSource> sources) {
    final ids = [
      for (final (i, source) in sources.indexed)
        if (_candidates.contains(source.uri)) '[${i + 1}]',
    ];
    if (ids.isEmpty) return insufficient;
    return '检索到可能相关的通知 ${ids.join(' ')}。请打开来源确认主办方、适用地区和日期。当前未核验原文。';
  }
}

/// 只消费本轮已执行的空档查询。证据不足时不再派发工具。
class SessionAvailability {
  final _slots = <String, List<String>>{};
  ({String from, String to})? lastRange;
  bool get queried => _slots.isNotEmpty;
  void observe(String observation) {
    final raw = jsonDecode(observation);
    if (raw is! Map || raw.containsKey('error') || raw.isEmpty) return;
    final days = raw.keys.cast<String>().toList()..sort();
    final first = DateTime.tryParse('${days.first}T00:00:00Z');
    if (first == null || days.length > 31) return;
    for (final (i, day) in days.indexed) {
      if (raw[day] is! List ||
          first.add(Duration(days: i)).toIso8601String().split('T').first !=
              day) {
        return;
      }
    }
    lastRange = (from: days.first, to: days.last);
    for (final entry in raw.entries) {
      if (entry.value is List) {
        _slots[entry.key] = (entry.value as List).whereType<String>().toList();
      }
    }
  }

  String get localReport {
    if (!queried) return '本轮也没有取得可用的本机空档。';
    return [
      '以下仅列出本轮按本机课程和考试计算的空档（08:00–22:00）。',
      for (final day in _slots.entries)
        '${day.key}　${day.value.isEmpty ? '没有空档' : day.value.join('、')}',
    ].join('\n');
  }

  /// 日期和时段必须落在实际查到的空档里。
  String preview(String text) {
    final match = RegExp(
      r'^\x60{3}guga-card\s*\n([\s\S]*?)\n\x60{3}\s*$',
      multiLine: true,
    ).allMatches(text);
    for (final block in match) {
      try {
        final raw = jsonDecode(block[1]!);
        if (raw is! Map || raw['type'] != 'study_plan' || raw['data'] is! Map) {
          continue;
        }
        final items = raw['data']['items'];
        if (items is! List || items.isEmpty || !items.every(_fits)) continue;
        return block[0]!.trim();
      } on FormatException {
        continue;
      }
    }
    return localReport;
  }

  bool _fits(Object? item) {
    if (item is! Map) return false;
    final start = item['start'], end = item['end'];
    final slots = _slots[item['date']];
    if (start is! String || end is! String || slots == null) return false;
    final clock = RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$');
    if (!clock.hasMatch(start) ||
        !clock.hasMatch(end) ||
        start.compareTo(end) >= 0) {
      return false;
    }
    return slots.any((slot) {
      final parts = slot.split('–');
      return parts.length == 2 &&
          start.compareTo(parts.first) >= 0 &&
          end.compareTo(parts.last) <= 0;
    });
  }
}
