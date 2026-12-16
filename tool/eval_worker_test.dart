// 由 eval_run.dart 启动。每题独立空白学期与会话，不连接用户记忆或搜索服务。
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart'
    show MediaQueryData, Size, Brightness, Colors;

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/agent.dart';
import 'package:guga_schedule/features/ai/agent_budget.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/agent_run.dart';
import 'package:guga_schedule/features/ai/model_adapter.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/repair.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/render_probe.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/reply_blocks.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';
import 'package:guga_schedule/features/ai/generative_ui/state.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/security/memory_policy.dart';
import 'package:guga_schedule/features/ai/security/repair_privacy.dart';
import 'package:guga_schedule/features/ai/skills.dart';
import 'package:guga_schedule/features/ai/turn_decision.dart';
import 'package:guga_schedule/features/ai/turn_history.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

import 'lang_capture.dart';
import 'eval_csv.dart';

class _Http extends HttpOverrides {}

// 允许引号中的逗号、换行和双写引号。所有行先通过检查，之后才开始请求。

Map<String, List<String>> _questions(
  File input,
  Map<String, String> expectations,
) {
  final data = evalCsvRows(
    input.readAsStringSync().replaceFirst(RegExp('^\uFEFF'), ''),
  ).toList();
  if (data.isEmpty) throw const FormatException('CSV 为空');
  final header = data.first;
  final id = header.indexOf('id'), question = header.indexOf('question');
  final prior = header.indexOf('前置问题');
  final visual = header.indexOf('expect_visual');
  if (id < 0 || question < 0) {
    throw const FormatException('必须包含 id 和 question 列');
  }
  final result = <String, List<String>>{};
  final seen = <String>{};
  for (final row in data.skip(1)) {
    final key = row.elementAtOrNull(id) ?? '';
    final q = row.elementAtOrNull(question) ?? '';
    if (!RegExp(
          r'^[\p{L}\p{N}_-][\p{L}\p{N}_.-]{0,95}$',
          unicode: true,
        ).hasMatch(key) ||
        !seen.add(key.toLowerCase()) ||
        q.isEmpty) {
      throw FormatException('第 ${result.length + 2} 行 id 无效、重复或缺少问题');
    }
    if (visual >= 0) {
      final expectation = (row.elementAtOrNull(visual) ?? '').toLowerCase();
      if (!{'yes', 'maybe', 'no'}.contains(expectation)) {
        throw FormatException(
          '第 ${result.length + 2} 行 expect_visual 必须为 yes、maybe 或 no',
        );
      }
      expectations[key] = expectation;
    }
    result[key] = [
      if (prior >= 0)
        for (final item in (row.elementAtOrNull(prior) ?? '').split('|'))
          if (item.trim().isNotEmpty) item.trim(),
      q,
    ];
  }
  return result;
}

typedef _Answer = ({String original, String body, GugaReplyAudit? audit});

Future<_Answer> _finish(
  AgentReply reply,
  Completion result,
  String question, {
  ChatSession? session,
  HttpClient? client,
  AiEndpoint? endpoint,
}) async {
  final audit = GugaReplyAudit();
  final view =
      TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
  final media = MediaQueryData.fromView(view);
  reply.renderCheck = GugaRenderProbe(
    view: view,
    width: media.size.width - 32,
    media: media,
    theme: previewTheme(Brightness.light),
  ).check;
  final offline = client == null || endpoint == null || session == null;
  Object? repairFailure;
  final body = await reply.finalize(
    result,
    question: question,
    budget: 64000,
    audit: audit,
    repair: (prompt) async {
      if (offline) return '';
      try {
        return await repairUiCompletion(
          client,
          endpoint,
          prompt,
          reply.active,
          privacy: RepairPrivacy(
            endpoint: endpoint,
            adapter: reply.run.modelFor(endpoint),
            prompt: prompt,
            workspace: session.term,
            session: session.id,
            sources: reply.repairSources,
            history: session.messages
                .take(session.messages.length - 1)
                .map((row) => row['content'])
                .whereType<String>(),
            current: () => reply.active()
                ? MemoryPolicy(
                    providerUrl: endpoint.url,
                    activeWorkspaceId: session.term,
                    activeSessionId: session.id,
                  )
                : null,
          ),
          budget: reply.run.budget,
          singleRequest: true,
          maxTokens: repairOutputLimit(prompt, 64000),
        );
      } on RepairDenied {
        rethrow;
      } on Object catch (e) {
        repairFailure = e;
        rethrow;
      }
    },
  );
  if (repairFailure != null) {
    throw repairFailure!;
  }
  return (original: result.text, body: body, audit: audit);
}

Future<_Answer> _replay(File file) async {
  final run = AgentRun('offline')..start();
  final reply = AgentReply(run: run, active: () => true, publish: (_) {})
    ..configure(question: '');
  try {
    return await _finish(
      reply,
      Completion()..text = file.readAsStringSync(),
      '',
    );
  } finally {
    reply.close();
    run.finish();
  }
}

Future<_Answer> _ask(
  AiEndpoint endpoint,
  Map<String, Object> observations,
  List<String> questions,
  File file,
  Duration? modelTimeout,
) async {
  final term = LocalTerm.create('空白学期');
  final session = ChatSession(term.id);
  final client = HttpOverrides.runWithHttpOverrides(HttpClient.new, _Http());
  final figures = GugaUiStateRegistry();
  late _Answer answer;
  try {
    for (final (i, q) in questions.indexed) {
      final decision = TurnDecision.resolve(
        text: q,
        skill: AiSkill.route(q),
        scene: ConversationScene.resolve(session, q),
      );
      session.record('user', q);
      final history = TurnHistory.prepare(
        session: session,
        decision: decision,
        term: term,
        question: q,
        content: q,
        contextualInput: false,
        figures: figures,
        cards: () => null,
        allowAvailability: false,
      );
      final run = AgentRun(
        'eval',
        budget: modelTimeout == null
            ? null
            : AgentBudget(deadline: modelTimeout),
      )..start();
      final reply = AgentReply(
        run: run,
        active: () => !run.state.ended && run.budget.active,
        publish: (_) {},
      )..configure(question: q, decision: decision);
      try {
        run.adapter = ModelAdapter(
          endpoint,
          saved: observations,
          activity: run.activity,
        );
        final result = await runAgent(
          client,
          endpoint,
          term,
          history.messages,
          budget: 64000,
          decision: decision,
          selectedSkill: decision.skill,
          userText: q,
          run: run,
          onToolRound: reply.nextRound,
          onLookup: reply.verifiedLookup,
          update: reply.update,
          onTool: (_) {},
          previousLookup: history.lookup,
        );
        final target = i == questions.length - 1
            ? file
            : File('${file.path}.prior-${i + 1}.md');
        await target.writeAsString(result.text);
        answer = await _finish(
          reply,
          result,
          q,
          session: session,
          client: client,
          endpoint: endpoint,
        );
        if (answer.body != answer.original) {
          await File('${target.path}.final.md').writeAsString(answer.body);
        }
        final record = session.record('assistant', answer.body);
        record['uiLanguage'] = 'v2';
        if (decision.startsTopic) record['startsTopic'] = true;
      } finally {
        if (run.budget.active && run.adapter != null) {
          observations.addAll(run.adapter!.snapshot);
        }
        reply.close();
        run.finish();
      }
    }
    return answer;
  } finally {
    client.close(force: true);
  }
}

Future<String> _measure(
  WidgetTester t,
  String id,
  _Answer answer,
  Directory out,
  Stopwatch stopwatch,
) async {
  final audit = answer.audit;
  final blocks = replyBlocks(answer.body)
      .where(
        (b) =>
            (b.language == 'guga' || b.language == 'guga-failure') &&
            (audit != null || !b.raw),
      )
      .toList();
  final before = replyBlocks(
    answer.original,
  ).where((b) => b.language == 'guga').toList();
  final tried = audit?.attempted ?? false;
  var repaired = 0;
  final reports = audit?.after ?? const <GugaInspection>[];
  var parsed = true, runtimeError = false, warnings = 0, count = 0, raw = 0;
  final controls = <Map<String, Object>>[];
  final errors = <String>[];
  var beforeSuccess = 0, afterSuccess = 0, unknownWarnings = 0;
  Future<int> capture(
    ReplyBlock block,
    int start,
    String suffix, {
    bool measure = false,
  }) async {
    final log = GugaLangDiagnostics();
    var ok = true;
    try {
      final key = await mountPreview(
        t,
        block.source,
        log,
        paper: audit == null ? null : Colors.white,
        incomplete: block.incomplete,
        unfenced: block.raw,
      );
      final error = t.takeException();
      if (error != null) throw error;
      if (log.current != null && !log.current!.hasVisibleNodes) return 0;
      final split = block.roots > 1 && log.current?.nodes.length == block.roots;
      for (var i = 0; i < (split ? block.roots : 1); i++) {
        await savePreview(
          t,
          key,
          File('${out.path}/$id-${start + i}$suffix.png'),
          rootPath: split ? log.current!.nodes[i].path : null,
        );
        final paintError = t.takeException();
        if (paintError != null) throw paintError;
      }
    } on Object catch (e) {
      ok = false;
      if (measure) runtimeError = true;
      errors.add('$start$suffix 渲染失败 $e');
    }
    if (log.renderErrors.isNotEmpty) {
      ok = false;
      if (measure) runtimeError = true;
      for (final error in log.renderErrors) {
        errors.add('$start$suffix 渲染失败 $error');
      }
    }
    if (measure) {
      warnings += log.warnings.length;
      unknownWarnings += log.warnings.where((w) => w.contains('未知属性')).length;
    }
    if (log.current == null) return 0;
    if (ok) return block.roots;
    if (log.failedRoots.isEmpty) return 0;
    return block.roots - log.failedRoots.length.clamp(0, block.roots);
  }

  for (final (i, delivered) in blocks.indexed) {
    final fallback = delivered.language == 'guga-failure';
    // 降级卡仍占原图的分母和序号，诊断/截图保留原图首因，不能把失败卡算作成功图。
    if (fallback && i >= before.length) continue;
    final block = fallback ? before[i] : delivered;
    final index = count + 1;
    count += block.roots;
    if (block.raw) raw += block.roots;
    final report = reports.elementAtOrNull(i);
    if (report != null) {
      warnings += report.warnings.length;
      if (report.renderError != null) {
        runtimeError = true;
        errors.add('$index ${report.renderError}');
      }
      if (report.error != null && !report.initialFailure) {
        runtimeError = true;
        errors.add('$index 抽样 ${report.error}');
      }
    }
    GugaTemplate? template;
    try {
      if (block.incomplete) throw const GugaLangException(1, 1, '围栏未闭合');
      template = GugaParser().parse(block.source);
      final result = template.evaluate();
      for (final n in result.allNodes) {
        if (!const {
          'slider',
          'stepper',
          'button',
          'select',
          'segmented',
          'checkbox',
          'lookup',
        }.contains(n.type)) {
          continue;
        }
        controls.add({
          'fence': block.roots == 1
              ? index
              : index +
                    result.nodes.indexWhere(
                      (r) =>
                          r.path == n.path || n.path.startsWith('${r.path}/'),
                    ),
          'type': n.type,
          'states': n.eventTargets.toList(),
          'drivesOutput': result.drivesOutput(n),
        });
      }
    } on GugaLangException catch (e) {
      if (template == null) {
        parsed = false;
      } else {
        runtimeError = true;
      }
      errors.add('$index $e');
    }
    final pre = audit?.before.elementAtOrNull(i);
    final preOk = pre == null ? true : !pre.initialFailure || !pre.failed;
    if (tried && i < before.length) {
      final success = await capture(before[i], index, '-before');
      if (preOk) beforeSuccess += success;
    }
    final successes = await capture(block, index, '', measure: true);
    if (!fallback && (report == null || !report.failed)) {
      afterSuccess += successes;
      if (audit?.accepted.containsKey(i) == true && successes == block.roots) {
        repaired++;
      }
    }
    if (!tried && preOk) beforeSuccess += successes;
    if (tried) {
      for (var j = index; j <= count; j++) {
        final file = File('${out.path}/$id-$j.png');
        if (file.existsSync()) file.copySync('${out.path}/$id-$j-after.png');
      }
    }
  }
  final beforeParsed = before.isEmpty
      ? ''
      : audit == null
      ? parsed
      : !before.any((b) => b.incomplete) &&
            audit.before.length == before.length &&
            audit.before.every((r) => r.stage != '解析');
  stopwatch.stop();
  return evalCsvRow([
    id,
    count == 0 ? '' : parsed,
    runtimeError,
    warnings,
    blocks.where((b) => !b.raw).length,
    controls.length,
    jsonEncode(controls),
    errors.join('\n'),
    beforeParsed,
    count == 0 ? '' : parsed,
    tried,
    repaired > 0,
    raw,
    reports.fold<int>(0, (n, r) => n + r.staticStates.length),
    reports.fold<int>(0, (n, r) => n + r.samples),
    reports.expand((r) => r.warnings).join('\n'),
    'completed',
    before.fold<int>(0, (n, b) => n + b.roots),
    beforeSuccess,
    count,
    afterSuccess,
    unknownWarnings,
    (stopwatch.elapsedMilliseconds / 1000).toStringAsFixed(3),
    repaired,
    audit?.degraded ?? 0,
    (audit?.failed ?? 0) + (audit?.accepted.length ?? 0) - repaired,
    audit?.attemptedFigures ?? 0,
  ]);
}

const _columns = [
  'id',
  'parsed',
  'runtimeError',
  'warnings',
  'fences',
  'controls',
  'drivesOutput',
  'errors',
  'parsedBefore',
  'parsedAfter',
  'repairAttempted',
  'repairSucceeded',
  'unfenced',
  'staticStateWarnings',
  'samples',
  'inspectionWarnings',
  'status',
  'figuresBefore',
  'successBefore',
  'figuresAfter',
  'successAfter',
  'unknownWarnings',
  'elapsedSeconds',
  'repairedFigures',
  'safeDegraded',
  'deliveryFailed',
  'attemptedFigures',
];

/// 非预期异常可能包含请求头、响应原文或网址，不带入 CSV 和终端日志。
String evalFailureMessage(Object error) => switch (error) {
  AiEndpointException e => e.message,
  TimeoutException() => '请求超时',
  TlsException() => '无法建立安全连接，请检查接口地址和证书',
  SocketException() => '无法连接到 AI 服务，请检查网络和接口地址',
  HttpException() => '与 AI 服务的连接中断',
  FormatException() => '接口地址或响应内容格式不对',
  ArgumentError() => '请检查接口地址和 API Key 格式',
  _ => '处理失败（${error.runtimeType}）',
};

String? _fatal(Object error) {
  if (error is! AiEndpointException) return null;
  if (error.statusCode == 402) return '余额不足（402）';
  if (error.statusCode == 401) return '认证失败（401）';
  if (error.statusCode == 403) return '没有访问权限（403）';
  if (error.modelMissing) return '模型不存在或接口地址错误（${error.statusCode}）';
  return null;
}

Map<String, Map<String, String>> _records(File file) {
  if (!file.existsSync()) return {};
  final rows = evalCsvRows(file.readAsStringSync()).toList();
  if (rows.isEmpty || rows.first.first != 'id') {
    throw const FormatException('summary.csv 表头无效');
  }
  final names = rows.first;
  final result = <String, Map<String, String>>{};
  for (final row in rows.skip(1)) {
    final data = <String, String>{
      for (var i = 0; i < names.length; i++)
        names[i]: row.elementAtOrNull(i) ?? '',
    };
    if (data['id']?.isNotEmpty == true) result[data['id']!] = data;
  }
  return result;
}

/// 旧版本一次最多修一图。只有所有目标都可见时才能沿用成功标记。
/// 多图只显示一部分时无法定位被修的图，保留未知，不补造降级记录。
void _recoverOutcome(Map<String, String> record) {
  if ((record['repairedFigures'] ?? '').isNotEmpty ||
      record['repairSucceeded'] != 'true') {
    return;
  }
  final total = _int(record, 'figuresAfter');
  final visible = int.tryParse(record['successAfter'] ?? '');
  if (total <= 0 || visible == null) return;
  if (visible != total && visible != 0) {
    record['repairSucceeded'] = '';
    return;
  }
  final succeeded = visible == total;
  record['repairSucceeded'] = '$succeeded';
  record['repairedFigures'] = succeeded ? '1' : '0';
  record['safeDegraded'] = '0';
  record['deliveryFailed'] = succeeded ? '0' : '1';
}

void _prepare(File file, bool resume) {
  if (!resume || !file.existsSync()) {
    file.writeAsStringSync('${_columns.join(',')}\r\n');
    return;
  }
  final text = file.readAsStringSync();
  final lineEnd = text.indexOf('\n');
  if (lineEnd < 0) throw const FormatException('summary.csv 表头不完整');
  final old = evalCsvRows(text.substring(0, lineEnd + 1)).single;
  if (old.length > _columns.length ||
      !_columns
          .take(old.length)
          .toList()
          .asMap()
          .entries
          .every((e) => e.value == old[e.key])) {
    throw const FormatException('summary.csv 表头不兼容');
  }
  // 多进程续跑时新表头下也可能有旧行。按原顺序保留所有尝试。
  final rows = evalCsvRows(text).skip(1).toList();
  if (old.length != _columns.length ||
      rows.any((r) => r.length < _columns.length)) {
    final csv = StringBuffer('${_columns.join(',')}\r\n');
    for (final row in rows) {
      if (row.length > _columns.length) {
        throw const FormatException('summary.csv 行过长');
      }
      final record = {
        for (final (i, key) in _columns.indexed)
          key: row.elementAtOrNull(i) ?? '',
      };
      _recoverOutcome(record);
      csv.write('${evalCsvRow(record.values)}\r\n');
    }
    file.writeAsStringSync(csv.toString());
  }
  if (!file.readAsStringSync().endsWith('\n')) {
    file.writeAsStringSync('\r\n', mode: FileMode.append);
  }
}

int _int(Map<String, String> r, String key) => int.tryParse(r[key] ?? '') ?? 0;
bool _completed(Map<String, String> r) =>
    (r['status'] ?? '').isEmpty || r['status'] == 'completed';

void _metrics(
  File file,
  Directory out,
  Map<String, String> expected,
  Iterable<String> ids,
) {
  final records = _records(file);
  final rows = <Map<String, String>>[];
  var recovered = 0;
  for (final id in ids) {
    final original = records[id];
    if (original == null || !_completed(original)) continue;
    final r = Map<String, String>.of(original);
    if ((r['figuresBefore'] ?? '').isEmpty) {
      // 旧汇总没有逐图计数。使用原始源码、已有截图和校验结果尽量恢复。
      final source = File('${out.path}/$id.md');
      if (source.existsSync()) {
        final blocks = replyBlocks(
          source.readAsStringSync(),
        ).where((b) => b.language == 'guga').toList();
        final total = blocks.fold<int>(0, (n, b) => n + b.roots);
        var success = 0, index = 1;
        for (final block in blocks) {
          final inspection = inspectGuga(block.source);
          for (var j = 0; j < block.roots; j++) {
            if (!gugaIsEmpty(block.source) &&
                (!inspection.initialFailure || !inspection.failed) &&
                File('${out.path}/$id-${index + j}.png').existsSync()) {
              success++;
            }
          }
          index += block.roots;
        }
        r['figuresBefore'] = '$total';
        r['successBefore'] = '$success';
        r['figuresAfter'] = '$total';
        r['successAfter'] = '$success';
        recovered++;
      }
    }
    _recoverOutcome(r);
    rows.add(r);
  }
  int sum(String key) => rows.fold(0, (n, r) => n + _int(r, key));
  String rate(int value, int total) => total == 0
      ? '无可计算数据（0/0）'
      : '${(value * 100 / total).toStringAsFixed(1)}%（$value/$total）';
  final yes = rows.where((r) => expected[r['id']] == 'yes').toList();
  final no = rows.where((r) => expected[r['id']] == 'no').toList();
  final controls = <Map>[];
  for (final r in rows) {
    try {
      controls.addAll(
        (jsonDecode(r['drivesOutput'] ?? '[]') as List).whereType<Map>(),
      );
    } on FormatException {
      /* 旧记录缺少控制信息 */
    }
  }
  final label = expected.isEmpty ? '未提供 expect_visual' : null;
  final unknownTargets = rows
      .where(
        (r) =>
            r['repairAttempted'] == 'true' &&
            (r['attemptedFigures'] ?? '').isEmpty,
      )
      .length;
  File('${out.path}/metrics.md').writeAsStringSync('''# 评测指标

已完成 ${rows.length}/${ids.length} 题，失败和未完成题不计入分母。

出图率按题、渲染成功率按图、可见输出按控件计算。每题只统计最后一轮回答的修复情况。

- 首次应出图率：${label ?? rate(yes.where((r) => _int(r, 'figuresBefore') > 0).length, yes.length)}
- 渲染成功率（修复前）：${rate(sum('successBefore'), sum('figuresBefore'))}
- 渲染成功率（最终）：${rate(sum('successAfter'), sum('figuresAfter'))}
- 误出图率：${label ?? rate(no.where((r) => _int(r, 'figuresBefore') > 0).length, no.length)}
- 控件驱动可见输出：${rate(controls.where((c) => c['drivesOutput'] == true).length, controls.length)}
- 修复触发次数：${rows.where((r) => r['repairAttempted'] == 'true').length} 轮
- 修复成功次数：${rows.where((r) => r['repairSucceeded'] == 'true').length} 轮（至少一张修复并复渲染成功）
- 送修图数：${sum('attemptedFigures')} 张${unknownTargets > 0 ? '（另有 $unknownTargets 轮旧记录缺少送修图数）' : ''}
- 修复成功图数：${sum('repairedFigures')} 张
- 安全降级次数：${sum('safeDegraded')} 项（含无对应图解的引导）
- 仍然失败次数：${sum('deliveryFailed')} 项
- 静态状态警告数：${sum('staticStateWarnings')} 条
- 未知属性警告数：${sum('unknownWarnings')} 条
- 超过 2 分钟的题数：${ids.map((id) => records[id]).whereType<Map<String, String>>().where((r) => (double.tryParse(r['elapsedSeconds'] ?? '') ?? 0) > 120).length} 题

数值正确率、悬空引用、讲解质量及话题切换需人工评审。${recovered > 0 ? '\n\n其中 $recovered 条旧记录缺少逐图数据，按原始源码和已有截图估算，无法恢复的历史修复和未知属性数据不计入。' : ''}
''');
}

void main() {
  final env = Platform.environment;
  final replay = env['GUGA_EVAL_REPLAY'] == 'true';
  final resume = env['GUGA_EVAL_RESUME'] == 'true';
  final input = env['GUGA_EVAL_INPUT']!;
  final files = replay
      ? (Directory(input)
            .listSync(followLinks: false)
            .whereType<File>()
            .where(
              (f) =>
                  f.path.endsWith('.md') &&
                  f.uri.pathSegments.last != 'metrics.md',
            )
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path)))
      : <File>[];
  final expectations = <String, String>{};
  final questions = replay
      ? {
          for (final f in files)
            f.uri.pathSegments.last.replaceFirst(RegExp(r'\.md$'), ''): [
              f.path,
            ],
        }
      : _questions(File(input), expectations);
  final out = Directory(env['GUGA_EVAL_OUT']!)..createSync(recursive: true);
  if (replay && FileSystemEntity.identicalSync(input, out.path)) {
    throw ArgumentError('重放目录必须与输入目录不同');
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);
  testWidgets('逐题处理、渲染并记录诊断', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(400, 1600);
    addTearDown(t.view.reset);
    final file = File('${out.path}/summary.csv');
    _prepare(file, resume);
    final previous = _records(file);
    var done = questions.keys
        .where((id) => previous.containsKey(id) && _completed(previous[id]!))
        .length;
    _metrics(file, out, expectations, questions.keys);
    if (env['GUGA_EVAL_METRICS_ONLY'] == 'true') return;
    final modelSeconds = int.tryParse(env['GUGA_EVAL_MODEL_TIMEOUT'] ?? '');
    final modelTimeout = modelSeconds == null
        ? null
        : Duration(seconds: modelSeconds);
    // 进程内复用同一评测端点的能力反馈，不读写应用设置或其他题目的内容。
    final observations = <String, Object>{};
    for (final entry in questions.entries) {
      final id = entry.key;
      if (resume && previous.containsKey(id) && _completed(previous[id]!)) {
        continue;
      }
      final stopwatch = Stopwatch()..start();
      try {
        final outcome = await t.runAsync(() async {
          try {
            final answer = await (replay
                ? _replay(File(entry.value.first))
                : _ask(
                    (
                      url: env['GUGA_EVAL_BASE_URL']!,
                      key: env['GUGA_EVAL_API_KEY']!,
                      model: env['GUGA_EVAL_MODEL']!,
                      effort: 'low',
                    ),
                    observations,
                    entry.value,
                    File('${out.path}/$id.md'),
                    modelTimeout,
                  ));
            return (answer: answer, error: null as Object?);
          } on Object catch (error) {
            return (answer: null, error: error);
          }
        });
        if (outcome?.error case final error?) throw error;
        final answer = outcome?.answer;
        if (answer == null) throw StateError('处理失败 $id');
        final row = await _measure(t, id, answer, out, stopwatch);
        file.writeAsStringSync('$row\r\n', mode: FileMode.append, flush: true);
        done++;
      } on Object catch (error) {
        final message = evalFailureMessage(error);
        final fields = List<Object>.filled(_columns.length, '');
        fields[0] = id;
        fields[7] = message;
        fields[16] = 'request_failed';
        fields[22] = (stopwatch.elapsedMilliseconds / 1000).toStringAsFixed(3);
        file.writeAsStringSync(
          '${evalCsvRow(fields)}\r\n',
          mode: FileMode.append,
          flush: true,
        );
        _metrics(file, out, expectations, questions.keys);
        final fatal = _fatal(error);
        if (fatal != null) {
          final hint = error is AiEndpointException && error.statusCode == 402
              ? '补充余额后'
              : '修正配置后';
          if (env['GUGA_EVAL_SHARD'] == 'true') {
            stdout.writeln('GUGA_EVAL_FATAL:$fatal');
          } else {
            stderr.writeln(
              '$fatal，已完成 $done/${questions.length}，$hint 用 --resume 继续',
            );
          }
          fail('$fatal，已停止评测');
        }
        stderr.writeln('题目 $id 请求失败：$message，继续下一题');
      }
      _metrics(file, out, expectations, questions.keys);
    }
  }, timeout: Timeout.none);
}
