import 'dart:io';
import 'dart:math';

import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/ai_settings.dart';
import 'package:guga_schedule/features/ai/agent_budget.dart';
import 'package:guga_schedule/features/ai/agent_reply.dart';
import 'package:guga_schedule/features/ai/chat_dispatch.dart';
import 'package:guga_schedule/features/ai/chat_turn.dart';
import 'package:guga_schedule/features/ai/completion.dart';
import 'package:guga_schedule/features/ai/files/document.dart';
import 'package:guga_schedule/features/ai/files/library_store.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/repair.dart';
import 'package:guga_schedule/features/ai/generative_ui/state.dart';
import 'package:guga_schedule/features/ai/memory/memory_service.dart';
import 'package:guga_schedule/features/ai/memory/memory_store.dart';
import 'package:guga_schedule/features/ai/model_adapter.dart';
import 'package:guga_schedule/features/ai/prompt_skills.dart';
import 'package:guga_schedule/features/ai/security/memory_policy.dart';
import 'package:guga_schedule/features/ai/security/repair_privacy.dart';
import 'package:guga_schedule/features/ai/session.dart';
import 'package:guga_schedule/features/ai/token_usage.dart';
import 'package:guga_schedule/features/ai/turn_input.dart';
import 'package:guga_schedule/features/ai/user_skills.dart';
import 'package:guga_schedule/features/ai/web_search.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart';

import 'eval_csv.dart';
import 'eval_mcp.dart';

typedef EvalAnswer = ({String original, String body, GugaReplyAudit? audit});
const evalSkillsVariant = hybridSkillsEnabled ? 'B' : 'A';

// 评测进程只复用该接口的能力观测，不访问应用的系统安全存储。
class EvalProfiles extends AiProfiles {
  EvalProfiles(this.endpoint, {this.mcpMode, this.mcpPadKB = 0})
    : super([
        {
          'key': endpoint.key,
          'web_mode': mcpMode == null && !webStub ? 'off' : 'auto',
        },
      ]);

  /// GUGA_EVAL_WEB=1 时开放联网工具，但只接本机固定资料，不真正上网。
  /// 用来核对回查后能否检索，以及检索词有没有带出个人资料。
  static final webStub = Platform.environment['GUGA_EVAL_WEB'] == '1';
  final webSent = <String>[];

  @override
  SearchProvider searchProvider(
    HttpClient client, {
    bool allowTavily = false,
    void Function({required bool responses})? beforeSearch,
    void Function(String)? onSummary,
    void Function(int, int)? onSearchUsage,
    void Function(TokenUsage?)? onSearchReport,
    int? maxSearchOutputTokens,
    void Function(String?)? onSearchEffort,
  }) => webStub
      ? _FixedSearch(webSent)
      : super.searchProvider(
          client,
          allowTavily: allowTavily,
          beforeSearch: beforeSearch,
          onSummary: onSummary,
          onSearchUsage: onSearchUsage,
          onSearchReport: onSearchReport,
          maxSearchOutputTokens: maxSearchOutputTokens,
          onSearchEffort: onSearchEffort,
        );

  @override
  final AiEndpoint endpoint;
  final String? mcpMode;
  final int mcpPadKB;
  Map<String, Object> _observations = {};

  @override
  ModelAdapter adapterFor(AiEndpoint e, {void Function(String)? activity}) =>
      _Adapter(e, saved: _observations, activity: activity);

  @override
  Future<void> remember(AiEndpoint e, ModelAdapter adapter) async {
    _observations = adapter.snapshot;
  }
}

class _FixedSearch implements SearchProvider {
  _FixedSearch(this.sent);
  final List<String> sent;
  @override
  String get host => 'docs.example.org';
  @override
  Future<WebSearchResult> search(
    String query, {
    required void Function(String) onStage,
    required bool Function() active,
  }) async {
    sent.add(query);
    final source = SearchSource(
      '$query（评测固定资料）',
      Uri.parse('https://docs.example.org/notice/${sent.length}'),
    );
    return WebSearchResult(
      '评测固定资料：寒假 2027 年 1 月 16 日开始，2 月 28 日报到，3 月 1 日上课。',
      [source],
    );
  }
}

// 部分型号在 effort 为空时仍会选择首档。none 必须同时约束聊天与修图信封。
class _Adapter extends ModelAdapter {
  _Adapter(super.endpoint, {super.saved, super.activity})
    : omit = endpoint.effort == 'none';
  final bool omit;

  @override
  bool offers(String field) =>
      !(omit && (field == 'thinking' || field == 'reasoning_effort')) &&
      super.offers(field);
}

class _Http extends HttpOverrides {}

// 在交付边界留存原始回复和同一次交付的诊断，不重复执行校验或记忆操作。
class _Capture extends AgentReply {
  _Capture({required super.run, required super.active})
    : super(publish: (_) {});
  String original = '';
  GugaReplyAudit? audit;
  Object? repairFailure;
  int? finalizeStartMs;
  final delivery = Stopwatch(), revision = Stopwatch();

  @override
  Future<String> finalize(
    Completion answer, {
    required String question,
    required int budget,
    GugaReplyAudit? audit,
    required Future<String> Function(String prompt) repair,
  }) async {
    original = answer.text;
    this.audit = audit;
    finalizeStartMs = run.budget.elapsed.inMilliseconds;
    delivery.start();
    try {
      return await super.finalize(
        answer,
        question: question,
        budget: budget,
        audit: audit,
        repair: (prompt) async {
          revision.start();
          try {
            return await repair(prompt);
          } on RepairDenied {
            rethrow;
          } on Object catch (e) {
            repairFailure = e;
            rethrow;
          } finally {
            revision.stop();
          }
        },
      );
    } finally {
      delivery.stop();
    }
  }
}

class _Turn extends ChatTurn {
  _Turn(ChatSession session, Duration? timeout, {required super.directMcp})
    : super(
        target: session,
        budget: timeout == null
            ? AgentBudget()
            : AgentBudget(deadline: timeout),
        isCurrent: () => true,
        publish: (_) {},
        onTimeout: () {},
      );

  _Capture? _capture;
  @override
  _Capture get reply => _capture ??= _Capture(run: run, active: active);
}

// 在密文副本上真正执行撤销。不能消费后续轮次要引用的记忆或推进原库的遗忘边界。
Future<bool> _canUndo(MemoryStore store, List<MemoryChange> saved) async {
  if (saved.isEmpty) return false;
  final copy = MemoryStore(
    root: await store.root!.createTemp('undo-'),
    keyProvider: store.keyProvider,
  );
  await (await store.file()).copy((await copy.file()).path);
  for (final change in saved.reversed) {
    if (!await copy.undoChange(
      itemId: change.item.id,
      expectedRevision: change.item.revision,
      previous: change.previous,
    )) {
      return false;
    }
  }
  return true;
}

// GUGA_EVAL_LIBRARY 指向一个目录，其中的文件作为用户资料库，已授权当前接口。
Future<LibraryStore?> _library(
  Directory root,
  List<int> key,
  String term,
  String url,
) async {
  final source = Platform.environment['GUGA_EVAL_LIBRARY'];
  if (source == null) return null;
  final store = LibraryStore(
    root: Directory('${root.path}/library'),
    keyProvider: () async => key,
  );
  final files = [
    await for (final f in Directory(source).list())
      if (f is File) f,
  ]..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final name = file.uri.pathSegments.last;
    await store.add(
      name,
      SelectedDocument.parse(
        name.split('.').last.toLowerCase(),
        await file.readAsBytes(),
      ),
      workspaceId: term,
    );
  }
  await store.setAllowed(normalizeApiOrigin(url)!, true);
  return store;
}

Future<EvalAnswer> askEvalCase(
  EvalProfiles profiles,
  EvalCase task,
  File file,
  Duration? timeout,
  GugaFrameCheck render,
  List<Data> turns,
) async {
  final mode = profiles.mcpMode;
  if (mode != null && mode != 'direct' && mode != 'discover') {
    throw const FormatException('GUGA_EVAL_MCP 仅支持 direct 或 discover');
  }
  final term = LocalTerm.create('空白学期');
  final endpoint = profiles.endpoint;
  final root = await file.parent.createTemp('.eval-memory-');
  final random = Random.secure();
  final key = List.generate(32, (_) => random.nextInt(256));
  final store = MemoryStore(root: root, keyProvider: () async => key);
  final service = MemoryService(store: store);
  // 每道题独立存档。换会话保留同一工作区和接口，题目结束时随临时目录清除。
  final referenceChats =
      Platform.environment['GUGA_EVAL_REFERENCE_CHATS'] == '1';
  final archive = referenceChats
      ? ChatStorage(
          root: Directory('${root.path}/chats'),
          keyProvider: () async => key,
        )
      : null;
  final consents = ProviderConsentStore();
  if (task.memory || referenceChats) {
    consents.record(endpoint.url, ProviderConsentDecision.allowAlways);
  }
  // GUGA_EVAL_USER_SKILLS 指向含 user_skills.json 的目录，用于评测自定义技能。
  final skillRoot = Platform.environment['GUGA_EVAL_USER_SKILLS'];
  final skills = skillRoot == null
      ? const <UserSkill>[]
      : await UserSkillStore(root: Directory(skillRoot)).list();
  final library = await _library(root, key, term.id, endpoint.url);
  late ChatSession session;
  late GugaUiStateRegistry figures;
  late EvalAnswer answer;
  var number = 0;
  try {
    for (final (i, q) in task.questions.indexed) {
      if (i == 0 || task.starts.contains(i + 1)) {
        session = ChatSession(term.id);
        figures = GugaUiStateRegistry();
        number++;
      }
      final target = i == task.questions.length - 1
          ? file
          : File('${file.path}.prior-${i + 1}.md');
      final mcp = mode == null
          ? null
          : EvalMcp(Uri.parse(endpoint.url), padKB: profiles.mcpPadKB);
      final turn = HttpOverrides.runWithHttpOverrides(
        () => _Turn(session, timeout, directMcp: mode == 'direct'),
        _Http(),
      );
      final policy = MemoryPolicy(
        providerUrl: endpoint.url,
        activeWorkspaceId: term.id,
        activeSessionId: session.id,
        autoMemory: task.memory,
        memoryEnabled: task.memory || referenceChats,
        referenceChats: referenceChats,
        consents: consents,
        credentials: profiles.reservedTokens,
      );
      final row = <String, dynamic>{
        'turn': i + 1,
        'session': number,
        'status': 'request_failed',
        'effort': endpoint.effort,
      };
      turns.add(row);
      profiles.webSent.clear();
      var finished = false;
      try {
        final input = TurnInput.prepare(
          session: session,
          input: q,
          profiles: profiles,
          files: const [],
          disabled: const {},
          notice: (_) {},
          userSkills: skills,
        );
        if (input == null) throw const FormatException('无法准备本轮问题');
        final dispatch = ChatDispatch(
          turn: turn,
          input: input,
          settings: profiles,
          endpoint: endpoint,
          term: term,
          policy: policy,
          service: service,
          archive: archive,
          library: library,
          figures: figures,
          cards: () => null,
          openMcpWire: mcp == null ? null : () => mcp,
        );
        turn.reply.renderCheck = render;
        await dispatch.execute(
          allowTavily: false,
          approveMcp: mcp == null ? null : (_) async => true,
          autoCompact: false,
          informRecipient: () async => EvalProfiles.webStub,
          // 默认拒绝单次授权；GUGA_EVAL_APPROVE_CONTEXT=1 时模拟用户同意，用于评测按需回查。
          approveContext: (_) async =>
              Platform.environment['GUGA_EVAL_APPROVE_CONTEXT'] == '1',
          onSent: () {},
          notice: (_) {},
          currentPolicy: () => policy,
        );
        final message = dispatch.message!;
        final changes = dispatch.answer!.saved;
        final body = message['content'] as String;
        final capture = turn.reply;
        answer = (original: capture.original, body: body, audit: capture.audit);
        row.addAll({
          'answer': body,
          if (body != capture.original) 'original': capture.original,
          'memoryCount': (message['memories'] as List?)?.length ?? 0,
          'remembered': [for (final change in changes) change.item.text],
          if (library != null) 'libraryRefs': message['libraryRefs'],
        });
        finished = turn.finish(success: capture.repairFailure == null);
        if (!finished) {
          throw const AiEndpointException('本轮请求已失效');
        }
        if (archive != null) await archive.save(session);
        await target.writeAsString(answer.original);
        var delivered = target;
        if (body != answer.original) {
          delivered = File('${target.path}.final.md');
          await delivered.writeAsString(body);
        }
        row['answerFile'] = delivered.uri.pathSegments.last;
        row['undoAvailable'] = await _canUndo(store, changes);
        if (capture.repairFailure case final error?) throw error;
        row['status'] = 'completed';
      } finally {
        if (!finished) turn.finish(success: false);
        final m = turn.run.metrics;
        final budget = turn.run.budget;
        final capture = turn.reply;
        final diagnostics = turn.run.diagnostics;
        final usage = budget.usageCounts;
        final denominator = usage['cacheComparableInputTokens'];
        row.addAll({
          'inputTokens': budget.snapshot['input'],
          if (EvalProfiles.webStub) ...{
            'webSent': [...profiles.webSent],
            'toolNames': [...turn.run.state.toolNames],
          },
          'skillsVariant': evalSkillsVariant,
          if (mcp != null) ...{
            'mcpMode': mode,
            'mcpEnabled': diagnostics?.mcpEnabled,
            'mcpSchemaBytes': diagnostics?.mcpSchemaBytes,
            'mcpDiscoverCalls': budget.attempts('discover_tools'),
            'mcpDiscovered': diagnostics?.mcpDiscovered
                .map(EvalMcp.name)
                .toList(),
            'mcpCalled': mcp.called,
          },
          'handbookBytes': diagnostics?.handbookBytes,
          'systemBytes': diagnostics?.systemBytes,
          'skillOffered': diagnostics?.skillOffered,
          'skillLoadedIds': diagnostics?.skillLoadedIds,
          'skillLoadBatches': diagnostics == null
              ? null
              : diagnostics.skillLoadedIds.isEmpty
              ? 0
              : 1,
          'skillLoadedBytes': diagnostics?.skillLoadedBytes,
          'skillFallbackReason': diagnostics?.skillFallbackReason,
          if (budget.observeUsage) ...{
            ...usage,
            'requestUsage': budget.requestUsage,
            if (denominator != null && denominator > 0)
              'cacheHitRate': usage['cacheComparableReadTokens']! / denominator,
          } else
            'reportedInputTokens': m['inputTokens'],
          'firstTextMs': m['firstTextMs'],
          'elapsedMs': m['elapsedMs'],
          'modelRequests': m['modelRequests'],
          // 用同一轮预算的起点记录写包、首次内容和交付开始时刻。
          // 交付总耗时包含修复等待，inspectionUs 只统计本地检查，含布局。
          'historyUs': diagnostics?.historyUs,
          'firstDispatchMs': diagnostics?.firstDispatchMs,
          'firstContentMs': turn.run.adapter?.firstContentMs,
          'finalizeStartMs': capture.finalizeStartMs,
          'finalizeUs': capture.delivery.elapsedMicroseconds,
          'repairUs': capture.revision.elapsedMicroseconds,
          'repairRequests': m['repairRequests'],
          'inspectionUs': m['inspectionUs'],
          'layoutUs': m['layoutUs'],
          'layoutFrames': m['layoutFrames'],
          'firstFailureStage': capture.audit?.before
              .where((r) => r.failed)
              .firstOrNull
              ?.stage,
          'parameters': {
            for (final e in m.entries)
              if (e.key.startsWith('effort_') ||
                  e.key.endsWith('Fallbacks') ||
                  e.key == 'withThinking' ||
                  e.key == 'withoutEffort')
                e.key: e.value,
          },
        });
      }
    }
    return answer;
  } finally {
    await root.delete(recursive: true);
  }
}
