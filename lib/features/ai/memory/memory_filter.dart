import 'memory_model.dart';

/// 本地敏感内容过滤：命中密码、API Key、学号、身份证号、手机号、具体住址直接丢弃。
final List<RegExp> _forbiddenPatterns = [
  // 密码 / 口令
  RegExp(
    r'(?:密码|口令|解锁码|pin码|password|passwd|pwd)\s*(?:是|为|:|：|=)?\s*\S{3,}',
    caseSensitive: false,
  ),
  // API Key / Bearer Token / 常见密钥前缀
  RegExp(r'\b(?:sk|pk|rk|ak|ghp|gho|ghu|glpat)-[A-Za-z0-9_-]{10,}\b'),
  RegExp(r'\bAIza[A-Za-z0-9_-]{20,}\b'),
  RegExp(r'\bBearer\s+[A-Za-z0-9._-]{12,}\b', caseSensitive: false),
  RegExp(
    r'(?:api[\s_-]?key|access[\s_-]?token|secret[\s_-]?key|私钥|密钥)\s*(?:是|为|:|：|=)?\s*[A-Za-z0-9._-]{6,}',
    caseSensitive: false,
  ),
  // 学号
  RegExp(r'(?:学号|学生证号|student[\s_-]?id)\s*(?:是|为|:|：|=)?\s*[A-Za-z0-9]{5,}', caseSensitive: false),
  // 中国居民身份证号（18 位）或明确标注身份证
  RegExp(r'(?<!\d)[1-9]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx](?!\d)'),
  RegExp(r'身份证(?:号|号码)?\s*(?:是|为|:|：|=)?\s*\d{15,18}[\dXx]?'),
  // 中国大陆 11 位手机号或明确标注手机号
  RegExp(r'(?<!\d)1[3-9]\d{9}(?!\d)'),
  RegExp(r'(?:手机号|手机号码|联系电话|电话号码)\s*(?:是|为|:|：|=)?\s*\d{7,}'),
  // 具体住址（门牌/宿舍号/省市区+路街小区楼室）
  RegExp(r'(?:家庭住址|具体住址|详细地址|居住地址|收货地址|现住址|门牌号|宿舍号)\s*(?:是|为|:|：|=)?\s*\S{2,}'),
  RegExp(
    r'[\u4e00-\u9fa5]{2,}(?:省|市|区|县)[\u4e00-\u9fa50-9A-Za-z\-]{2,}(?:路|街|道|巷|弄|小区|花园|公寓|大厦|号院|栋|幢|单元|室|号楼)',
  ),
];

bool containsForbiddenMemory(String text) {
  final s = text.trim();
  if (s.isEmpty || s.length > 240) return true;
  for (final pattern in _forbiddenPatterns) {
    if (pattern.hasMatch(s)) return true;
  }
  return false;
}

String normalizeMemoryText(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'''[\s，。！？、；：""''（）()\[\]【】,.!?;:\-—~·]+'''), '');

Set<String> memoryTokens(String text) {
  final norm = normalizeMemoryText(text);
  final tokens = <String>{};
  for (final m in RegExp(r'[a-z0-9]+').allMatches(norm)) {
    tokens.add(m.group(0)!);
  }
  final cjk = norm.replaceAll(RegExp(r'[^\u4e00-\u9fa5]'), '');
  if (cjk.length == 1) {
    tokens.add(cjk);
  } else {
    for (var i = 0; i < cjk.length - 1; i++) {
      tokens.add(cjk.substring(i, i + 2));
    }
  }
  return tokens;
}

double memorySimilarity(String a, String b) {
  final na = normalizeMemoryText(a);
  final nb = normalizeMemoryText(b);
  if (na.isEmpty || nb.isEmpty) return 0;
  if (na == nb) return 1;
  if (na.contains(nb) || nb.contains(na)) {
    final shorter = na.length < nb.length ? na.length : nb.length;
    final longer = na.length > nb.length ? na.length : nb.length;
    return (shorter / longer).clamp(0.75, 0.99);
  }
  final ta = memoryTokens(a);
  final tb = memoryTokens(b);
  if (ta.isEmpty || tb.isEmpty) return 0;
  final common = ta.intersection(tb).length;
  return (2 * common) / (ta.length + tb.length);
}

final List<(String, RegExp)> _topicPatterns = [
  ('wake_up', RegExp(r'起床|早起|醒来')),
  ('sleep', RegExp(r'睡觉|入睡|熬夜|晚睡|熄灯')),
  ('nap', RegExp(r'午休|午睡')),
  ('early_class', RegExp(r'早八|早课|上午第一节')),
  ('major', RegExp(r'专业|学院|主修')),
  ('grade', RegExp(r'大一|大二|大三|大四|研一|研二|研三|年级')),
  ('study_period', RegExp(r'(?:早上|上午|下午|晚上|夜间|深夜).{0,4}(?:复习|学习|自习|效率|专注)')),
  ('grad_goal', RegExp(r'考研|保研|留学|出国|秋招|春招|找工作|实习|考公|考编')),
  ('reply_style', RegExp(r'回答.{0,4}(?:简短|简洁|详细|表格|列表)|用英文|用中文')),
];

String? _topicKey(String text) {
  for (final (key, pattern) in _topicPatterns) {
    if (pattern.hasMatch(text)) return key;
  }
  return null;
}

bool _isContradictionUpdate(MemoryItem existing, MemoryDraft draft) {
  if (existing.category != draft.category) return false;
  if (draft.replaces != null && draft.replaces!.trim().isNotEmpty) {
    final r = normalizeMemoryText(draft.replaces!);
    if (r.isNotEmpty && normalizeMemoryText(existing.text).contains(r)) {
      return true;
    }
  }
  final existingTopic = _topicKey(existing.text);
  final draftTopic = _topicKey(draft.text);
  if (existingTopic != null && existingTopic == draftTopic) return true;

  // 否定极性翻转或明显纠正：同类目下共享核心主题词且相似度达到中等
  final neg = RegExp(r'不|别|不要|讨厌|避免|改成|改为|换成|不再|其实|现在');
  final hasPolarityDiff =
      neg.hasMatch(existing.text) != neg.hasMatch(draft.text) ||
      RegExp(r'改成|改为|换成|不再|更新为').hasMatch(draft.text);
  if (hasPolarityDiff && memorySimilarity(existing.text, draft.text) >= 0.38) {
    return true;
  }
  return false;
}

class MemoryConsolidationResult {
  const MemoryConsolidationResult({
    required this.items,
    this.saved,
    this.previous,
    this.updatedExisting = false,
    this.rejected = false,
  });

  final List<MemoryItem> items;
  final MemoryItem? saved;
  final MemoryItem? previous;
  final bool updatedExisting;
  final bool rejected;
}

/// 将一条新记忆提案合并进现有列表：
/// 1) 过滤禁存内容；2) 清理过期临时任务；3) 合并重复或更新矛盾旧记忆；4) 否则新增。
MemoryConsolidationResult consolidateMemory(
  List<MemoryItem> current,
  MemoryDraft draft, {
  String? sessionId,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final active = [
    for (final item in current)
      if (!item.isExpired(clock)) item,
  ];
  final cleanText = draft.text.trim();
  if (containsForbiddenMemory(cleanText)) {
    return MemoryConsolidationResult(items: active, rejected: true);
  }
  final ts = clock.millisecondsSinceEpoch;
  final expires = draft.category == MemoryCategory.task
      ? clock
            .add(Duration(days: (draft.days ?? 7).clamp(1, 90)))
            .millisecondsSinceEpoch
      : null;

  // 1. 先查高度相似/重复项
  var bestIndex = -1;
  var bestSim = 0.0;
  for (var i = 0; i < active.length; i++) {
    final sim = memorySimilarity(active[i].text, cleanText);
    final threshold = active[i].category == draft.category ? 0.72 : 0.86;
    if (sim >= threshold && sim > bestSim) {
      bestSim = sim;
      bestIndex = i;
    }
  }
  if (bestIndex >= 0) {
    final prev = active[bestIndex];
    final nextText =
        draft.source == MemorySource.manual ||
            cleanText.length > prev.text.length
        ? cleanText
        : prev.text;
    final merged = prev.copyWith(
      text: nextText,
      source: draft.source == MemorySource.manual
          ? MemorySource.manual
          : prev.source,
      sessionId: sessionId ?? prev.sessionId,
      updated: ts,
      expires: expires ?? prev.expires,
    );
    active[bestIndex] = merged;
    return MemoryConsolidationResult(
      items: active,
      saved: merged,
      previous: prev,
      updatedExisting: true,
    );
  }

  // 2. 查同类目矛盾/纠正项
  for (var i = 0; i < active.length; i++) {
    if (_isContradictionUpdate(active[i], draft)) {
      final prev = active[i];
      final replaced = prev.copyWith(
        text: cleanText,
        source: draft.source,
        sessionId: sessionId ?? prev.sessionId,
        updated: ts,
        expires: expires,
      );
      active[i] = replaced;
      return MemoryConsolidationResult(
        items: active,
        saved: replaced,
        previous: prev,
        updatedExisting: true,
      );
    }
  }

  // 3. 新增
  final created = MemoryItem.create(
    category: draft.category,
    text: cleanText,
    source: draft.source,
    sessionId: sessionId,
    now: clock,
    expires: expires,
  );
  active.add(created);
  return MemoryConsolidationResult(items: active, saved: created);
}
