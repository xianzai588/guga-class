import 'dart:convert';

import 'source_evidence.dart';
import 'web_search.dart';

/// 标题与摘要可用于排除明显不符的来源，不能证明站点身份。
class NoticeReview {
  NoticeReview(this.question, this.year);

  final String question;
  final int year;
  final _candidates = <Uri>{};
  final _originals = <Uri, String>{};
  final _rejected = <Uri>{};
  final _deadlines = <Uri, String>{};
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
  bool get conflicting =>
      _candidates.map((s) => _deadlines[s]).nonNulls.toSet().length > 1;
  bool get missing => needsReview && (_candidates.isEmpty || conflicting);
  bool accepts(Uri uri) =>
      !needsReview || (!missing && _candidates.contains(uri));

  static Iterable<String> _subjects(String value) sync* {
    final quoted = RegExp(r'[《“「]([^》”」]{2,60})[》”」]').allMatches(value);
    if (quoted.isNotEmpty) {
      for (final m in quoted) {
        yield m[1]!;
      }
      return;
    }
    final terms = value
        .replaceAll(_year, ' ')
        .replaceAll(_edition, ' ')
        .replaceAll(_region, ' ')
        // 组合指令、时间修饰语和并列分句不属于赛事专名。
        .replaceAll(
          RegExp(r'参考|结合|根据|查询|搜索|查找|课表[和与]?|近期|最近|最新|本次|本届|这一届'),
          ' ',
        )
        .replaceAll(RegExp(r'^(?:请|帮我|帮忙|找|查|搜索|一下|今年|明年|年|\s)+'), '');
    for (final m in RegExp(
      r'[\p{L}\p{N}·\-]{2,36}(?:杯|挑战赛|邀请赛|锦标赛|大赛|联赛|竞赛)',
      unicode: true,
    ).allMatches(terms)) {
      yield m[0]!;
    }
  }

  // 首次确认补全条件；只有用户修改检索词时才可覆盖已经确定的范围。
  // 在请求之前更新，以免新的检索失败后仍用上次的通知锁定日期。
  late String? _expected = _explicitYear(question);
  late List<String> _editions = _matches(_edition, question);
  late List<String> _regions = _matches(_region, question, 1);
  late List<String> _events = _subjects(question).toList();

  List<String> _matches(RegExp pattern, String value, [int group = 0]) =>
      pattern.allMatches(value).map((m) => m[group]!).toSet().toList()..sort();

  String? _explicitYear(String value) =>
      _year.firstMatch(value)?[0] ??
      (value.contains('明年')
          ? '${year + 1}'
          : value.contains('今年')
          ? '$year'
          : null);

  void confirmQuery(String query, {required bool edited}) {
    final before = jsonEncode([_expected, _editions, _regions, _events]);
    List<String> update(List<String> old, List<String> next) =>
        next.isNotEmpty && (edited || old.isEmpty) ? next : old;
    if (edited || _expected == null) {
      _expected = _explicitYear(query) ?? _expected;
    }
    _editions = update(_editions, _matches(_edition, query));
    _regions = update(_regions, _matches(_region, query, 1));
    _events = update(_events, _subjects(query).toList());
    if (before != jsonEncode([_expected, _editions, _regions, _events])) {
      _candidates.clear();
      _rejected.clear();
      _deadlines.clear();
    }
  }

  void inspectPage(SearchSource source, String page, Uri? address) {
    _originals[source.uri] = page;
    final expected = _expected ?? '$year';
    final years = _matches(_year, page);
    final regions = _matches(_region, page, 1);
    final editions = _matches(_edition, page);
    if (_weak.hasMatch(page) ||
        (address != null && address.host != source.uri.host) ||
        (years.isNotEmpty && !years.contains(expected)) ||
        (regions.isNotEmpty && !_regions.every(regions.contains)) ||
        (editions.isNotEmpty && !_editions.every(editions.contains))) {
      _suspect = true;
      _candidates.remove(source.uri);
      _rejected.add(source.uri);
      return;
    }
    // 仅对明确的报名截止日期作矛盾检测，不将网页中的其他时间误用为截止日。
    final deadline = RegExp(
      r'(?:报名截止(?:日期|时间)?|registration deadline)\s*[:：为]?\s*(.{1,16})',
      caseSensitive: false,
    ).firstMatch(page);
    if (deadline != null) {
      final date = SourceEvidence.datesIn(deadline[1]!).firstOrNull;
      if (date != null) {
        _deadlines[source.uri] = RegExp(
          r'\d+',
        ).allMatches(date).map((n) => int.parse(n[0]!)).join('-');
      }
    }
  }

  void inspect(WebSearchResult result) {
    if (result.text.trim().isEmpty) return;
    final expected = _expected ?? '$year';
    for (final source in result.sources) {
      if (SearchSource.read(source.toJson()) == null ||
          _rejected.contains(source.uri)) {
        continue;
      }
      final title = source.title;
      final summary = result.excerpts.isEmpty
          ? result.text
          : result.excerpts[source.uri] ?? '';
      if (summary.trim().isEmpty) continue;
      final actual = _year.allMatches(title).map((m) => m[0]!).toSet();
      if (_weak.hasMatch(title) ||
          _weak.hasMatch(summary) ||
          !_events.every(
            (s) => title.toLowerCase().contains(s.toLowerCase()),
          ) ||
          (actual.isNotEmpty && !actual.contains(expected)) ||
          !_editions.every(title.contains) ||
          !_regions.every(title.contains)) {
        _suspect = true;
        _candidates.remove(source.uri);
        continue;
      }
      if (_primary.hasMatch(title) &&
          _notice.hasMatch(title) &&
          (actual.contains(expected) ||
              (actual.isEmpty && _editions.isNotEmpty))) {
        _candidates.add(source.uri);
        if (_originals[source.uri] case final String page) {
          inspectPage(source, page, null);
        }
      }
    }
  }

  static const insufficient = '未取得能对应本次要求的主办方通知，赛事日期和截止时间仍未知。未用这些日期安排计划。';
  String summary(List<SearchSource> sources) {
    if (conflicting) return '本轮来源的报名截止日期互相矛盾，未采用这些日期安排计划。请打开来源核对适用范围。';
    final ids = [
      for (final (i, source) in sources.indexed)
        if (_candidates.contains(source.uri)) '[${i + 1}]',
    ];
    if (ids.isEmpty) return insufficient;
    final read = [
      for (final (i, source) in sources.indexed)
        if (_candidates.contains(source.uri) &&
            _originals.containsKey(source.uri))
          '[${i + 1}]',
    ];
    if (read.isNotEmpty) {
      return '已读取候选通知 ${read.join(' ')} 的正文。请核对发布者身份、适用地区和日期。';
    }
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
