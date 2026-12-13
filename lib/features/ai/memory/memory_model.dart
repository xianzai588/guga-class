import 'package:uuid/uuid.dart';

/// 长期记忆分类。课表和考试安排一律实时查询，不进入记忆。
enum MemoryCategory {
  profile('个人信息', '年级、专业、称呼等长期背景'),
  preference('学习偏好', '复习方式、学科强弱、输出风格等'),
  routine('作息习惯', '起床睡觉、午休、空档偏好等'),
  goal('学习目标', '考试目标、绩点计划、备考方向等'),
  task('临时任务', '短期提醒，到期后自动失效');

  const MemoryCategory(this.title, this.hint);
  final String title, hint;

  static MemoryCategory? byName(String? raw) {
    if (raw == null) return null;
    final key = raw.trim().toLowerCase();
    for (final c in values) {
      if (c.name == key || c.title == raw.trim()) return c;
    }
    return null;
  }
}

enum MemorySource {
  manual('手动'),
  auto('自动');

  const MemorySource(this.label);
  final String label;

  static MemorySource byName(String? raw) =>
      raw == 'auto' ? MemorySource.auto : MemorySource.manual;
}

class MemoryItem {
  const MemoryItem({
    required this.id,
    required this.category,
    required this.text,
    required this.source,
    this.sessionId,
    required this.created,
    required this.updated,
    this.expires,
    this.pinned = false,
  });

  factory MemoryItem.create({
    required MemoryCategory category,
    required String text,
    required MemorySource source,
    String? sessionId,
    DateTime? now,
    int? expires,
    bool pinned = false,
  }) {
    final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return MemoryItem(
      id: const Uuid().v4(),
      category: category,
      text: text.trim(),
      source: source,
      sessionId: sessionId,
      created: ts,
      updated: ts,
      expires: category == MemoryCategory.task ? expires : null,
      pinned: pinned,
    );
  }

  factory MemoryItem.fromJson(Map<String, dynamic> data) {
    final category =
        MemoryCategory.byName(data['category'] as String?) ??
        MemoryCategory.preference;
    final source = MemorySource.byName(data['source'] as String?);
    return MemoryItem(
      id: '${data['id'] ?? ''}',
      category: category,
      text: '${data['text'] ?? ''}'.trim(),
      source: source,
      sessionId: data['sessionId'] is String
          ? data['sessionId'] as String
          : null,
      created: (data['created'] as num?)?.toInt() ?? 0,
      updated: (data['updated'] as num?)?.toInt() ?? 0,
      expires: category == MemoryCategory.task
          ? (data['expires'] as num?)?.toInt()
          : null,
      pinned: data['pinned'] == true,
    );
  }

  final String id;
  final MemoryCategory category;
  final String text;
  final MemorySource source;
  final String? sessionId;
  final int created;
  final int updated;
  final int? expires;
  final bool pinned;

  bool isExpired([DateTime? now]) {
    if (expires == null) return false;
    return (now ?? DateTime.now()).millisecondsSinceEpoch >= expires!;
  }

  MemoryItem copyWith({
    MemoryCategory? category,
    String? text,
    MemorySource? source,
    String? sessionId,
    int? created,
    int? updated,
    int? expires,
    bool clearExpires = false,
    bool? pinned,
  }) {
    final nextCategory = category ?? this.category;
    return MemoryItem(
      id: id,
      category: nextCategory,
      text: (text ?? this.text).trim(),
      source: source ?? this.source,
      sessionId: sessionId ?? this.sessionId,
      created: created ?? this.created,
      updated: updated ?? this.updated,
      expires: clearExpires || nextCategory != MemoryCategory.task
          ? null
          : (expires ?? this.expires),
      pinned: pinned ?? this.pinned,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'category': category.name,
    'text': text,
    'source': source.name,
    if (sessionId != null && sessionId!.isNotEmpty) 'sessionId': sessionId,
    'created': created,
    'updated': updated,
    if (expires != null && category == MemoryCategory.task) 'expires': expires,
    if (pinned) 'pinned': true,
  };
}

class MemoryDraft {
  const MemoryDraft({
    required this.category,
    required this.text,
    required this.source,
    this.days,
    this.replaces,
  });

  final MemoryCategory category;
  final String text;
  final MemorySource source;
  final int? days;
  final String? replaces;
}
