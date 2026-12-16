import 'dart:convert';

import '../components/availability_binding.dart';
import '../decision_diagnostics.dart';
import 'protocol.dart';
import 'figure_blocks.dart';
import 'inline_steps.dart';
import 'lookup_anchor.dart';
import 'parser.dart';
import 'prompt.dart';
import 'repair.dart';
import 'svg_diagram.dart';
import 'text_diagram.dart';
import 'teaching_evidence.dart';

final _block = replyBlocks;
final _partialHeader = RegExp(
  r'^[ \t]{0,3}(`{1,3}[^`\r\n]*)\r?$',
  multiLine: true,
);
final _newParagraph = RegExp(r'\r?\n[ \t]*\r?\n');
final _rawDocument = RegExp(
  r'^(?:guga[-_]ui\s*)?\{\s*"kind"\s*:\s*"(?:start|steps|bars|lookup|quiz|tree|compose|followups)"',
  caseSensitive: false,
);

bool _pendingDocument(String text) {
  final prefix = text
      .toLowerCase()
      .replaceAll('_', '-')
      .replaceAll(RegExp(r'\s+'), '');
  if ('guga-ui'.startsWith(prefix)) return true;
  final body = prefix.replaceFirst(RegExp(r'^guga-ui'), '');
  return {
    'start',
    ...inlineFigureKinds,
  }.any((kind) => '{"kind":"$kind"'.startsWith(body));
}

/// 一轮回答共用一个实例。只有输出到相应位置的图解才会出现，正文和图解
/// 位置来自同一条流。缓存已经验证的块，后续每个字都不必重新解析所有帧。
class InlineUiReply {
  InlineUiReply({
    required this.basic,
    required this.allowFigures,
    required this.explaining,
    this.question = '',
    this.allowBusinessCards = false,
    this.lookup,
    this.availability,
    this.diagnostics,
  });

  LookupAnchor? lookup;
  final AvailabilityBinding? availability;
  final DecisionDiagnostics? diagnostics;
  final String question;
  final bool basic, allowFigures, explaining, allowBusinessCards;
  final _validated = <String, String?>{};
  final _documents = <String, GugaUiDocument>{};
  final compiledBlocks = <String>{};
  final _drawings = <String, String?>{};
  final _diagrams = <String, SvgInspection>{};

  String? _drawing(String body) => _drawings.putIfAbsent(body, () {
    final diagram = readTextDiagram(body);
    return diagram == null ? null : _validate(jsonEncode(diagram));
  });

  /// Re-render eligible old messages without changing their saved contents or
  /// renumbering any existing interactive cards.
  String replayDrawings(String answer) {
    if (!allowFigures ||
        !explaining ||
        !answer.contains('```') ||
        answer.contains('```guga')) {
      return answer;
    }
    return answer.replaceAllMapped(_block, (m) {
      if (m[3]!.isEmpty || !_textFence(m[1]!)) return m[0]!;
      return _drawing(m[2]!) ?? m[0]!;
    });
  }

  static bool _textFence(String label) => const {
    '',
    'text',
    'plaintext',
    'ascii',
  }.contains(label.trim().toLowerCase());

  bool composing = false;
  bool hasFigure = false;
  bool hasNativeFigure = false;
  bool hasStaticDiagram = false;
  bool hasInteraction = false;
  bool attemptedSvg = false;
  String? followups;
  final _draftBlocks = <String>{};

  // 标准协议里的教学追问也只保留可见的纯文字。持久化前就去掉发送能力，
  // 复看旧消息时不能再从模型的模板或隐藏字段发起调用。
  String _draftOnly(String doc) {
    if (!explaining || !doc.contains('send_prompt')) return doc;
    return const LineSplitter()
        .convert(doc)
        .map((line) {
          if (!line.contains('send_prompt')) return line;
          final row = jsonDecode(line);
          if (row is! Map || row['type'] != 'button') return line;
          final props = row['props'];
          if (props is! Map || props.length != 2 || props['label'] is! String) {
            return line;
          }
          final action = props['action'];
          if (action is! Map ||
              action['type'] != 'send_prompt' ||
              action.length != 2 ||
              !isDraftQuestion(action['template'])) {
            return line;
          }
          final text = action['template'];
          props['label'] = text;
          props['action'] = {'type': 'draft_prompt', 'text': text};
          return jsonEncode(row);
        })
        .join('\n');
  }

  String? _validate(String raw) {
    var checkingRuntime = false;
    try {
      var doc = raw;
      var compiled = false;
      if (raw.startsWith('{') && raw.length <= 16000) {
        try {
          final block = jsonDecode(raw);
          if (block is Map<String, dynamic> &&
              inlineFigureKinds.contains(block['kind'])) {
            if (block['kind'] == 'steps' &&
                !block.containsKey('parents') &&
                !block.containsKey('indexFrom')) {
              final base = LookupAnchor.requestedIndex(question);
              if (base != null) block['indexFrom'] = base;
            }
            doc = expandInlineFigure(block, basic: basic);
            compiled = true;
          }
        } on FormatException {
          // 多行 JSONL 交给标准解析器。
        }
      }
      doc = _draftOnly(deterministicUiPreRepair(doc));
      final parsed = parseGugaUiJsonl(doc);
      checkingRuntime = true;
      validateUiRuntime(parsed);
      final buttons = parsed.nodes.values.where((n) => n.type == 'button');
      final draftsOnly =
          buttons.isNotEmpty &&
          buttons.length <= 2 &&
          buttons.every((n) => n.props['action']['type'] == 'draft_prompt') &&
          parsed.header.state.isEmpty &&
          parsed.header.computed.isEmpty &&
          parsed.nodes.values.every(
            (n) => const {
              'card',
              'row',
              'column',
              'button',
              'text',
            }.contains(n.type),
          );
      if (!matchesFigureInput(question, parsed) ||
          (!draftsOnly && lookup != null && !lookup!.matches(parsed))) {
        diagnostics?.observed(FigureDecision.rejected, FigureReason.mismatch);
        return null;
      }
      if (parsed.nodes.values.any((n) => n.isDegraded)) {
        diagnostics?.observed(
          FigureDecision.unsupported,
          FigureReason.capability,
        );
        if (compiled) return null;
      }
      if (basic &&
          parsed.nodes.values.any((n) => !gugaUiBasicTypes.contains(n.type))) {
        diagnostics?.observed(
          FigureDecision.unsupported,
          FigureReason.capability,
        );
        return null;
      }
      if (explaining &&
          (buttons.length > 2 ||
              buttons.any((n) => n.props['action']['type'] != 'draft_prompt') ||
              parsed.nodes.values.any(
                (n) => n.type == 'timeline' || n.type == 'week_grid',
              ))) {
        diagnostics?.observed(FigureDecision.rejected, FigureReason.action);
        return null;
      }
      _documents[raw] = parsed;
      if (draftsOnly) _draftBlocks.add(raw);
      if (compiled ||
          buttons.any((n) => n.props['action']['type'] == 'draft_prompt')) {
        compiledBlocks.add(doc.trim());
      }
      if (!draftsOnly && !parsed.nodes.values.any((n) => n.isDegraded)) {
        diagnostics?.observed(FigureDecision.accepted);
      }
      return GugaUiPromptBuilder.wrap(doc);
    } catch (error) {
      if (diagnostics != null) {
        final unsupported = RegExp(r'"type"\s*:\s*"([^"]+)"')
            .allMatches(raw)
            .any((m) {
              final name = m[1]!;
              return !const {
                    'string',
                    'number',
                    'boolean',
                    'copy',
                  }.contains(name) &&
                  (!gugaUiKnownTypes.contains(name) ||
                      (basic && !gugaUiBasicTypes.contains(name)));
            });
        if (unsupported) {
          diagnostics!.observed(
            FigureDecision.unsupported,
            FigureReason.capability,
          );
        } else if (checkingRuntime) {
          diagnostics!.observed(FigureDecision.rejected, FigureReason.runtime);
        } else {
          diagnostics!.observed(
            FigureDecision.invalid,
            error is GugaUiProtocolException
                ? FigureReason.schema
                : FigureReason.syntax,
          );
        }
      }
      // 完整回复仍可走一次受控修复。流式阶段不显示未通过校验的内容。
      return null;
    }
  }

  String present(
    String input, {
    required bool streaming,
    bool separateDrafts = false,
  }) {
    composing = false;
    hasFigure = false;
    hasNativeFigure = false;
    hasStaticDiagram = false;
    hasInteraction = false;
    attemptedSvg = false;
    followups = null;
    final text = normalizeFigureBlocks(
      streaming ? input : input.trimRight(),
      source: GugaUiPromptBuilder.keepSvgCode(question),
      teaching: explaining && allowFigures,
      streaming: streaming,
    );
    if (text.isEmpty) return '';
    final out = StringBuffer();
    final leading = <String>[];
    // 每次以目前已经到达的全部正文为准，协议与代码块中的数字不作为独立证据。
    late final prose = text.replaceAll(_block, '\n');
    var bound = false;
    void availabilityCard(Map request) {
      if (bound || !allowFigures || (explaining && !allowBusinessCards)) return;
      final card = availability?.card(request);
      if (card == null) return;
      out.write('\n\n$card\n\n');
      bound = true;
    }

    void figure(String raw, bool closed) {
      if (!allowFigures) {
        diagnostics?.observed(FigureDecision.rejected, FigureReason.declined);
        return;
      }
      if (streaming && !closed) {
        composing = true;
        return;
      }
      final content = raw.trim();
      if (!closed && !streaming) {
        diagnostics?.observed(FigureDecision.invalid, FigureReason.incomplete);
      }
      final valid = _validated.putIfAbsent(content, () => _validate(content));
      final parsed = _documents[content];
      if (valid != null && parsed != null) {
        // 建议不是讲解，也不能代替题目要求的图。最终在校验和补图后再拼回。
        if (_draftBlocks.contains(content)) {
          if (separateDrafts) {
            followups ??= valid;
          } else if (!streaming && followups == null) {
            followups = valid;
            out.write(valid);
          }
          return;
        }
        try {
          if (!TeachingEvidence.agreesWithDocument(parsed, question, prose) ||
              (lookup != null &&
                  (!lookup!.matches(parsed) ||
                      !lookup!.consistentWith(prose)))) {
            diagnostics?.observed(
              FigureDecision.rejected,
              FigureReason.mismatch,
            );
            return;
          }
        } on GugaUiProtocolException {
          diagnostics?.observed(FigureDecision.rejected, FigureReason.runtime);
          return;
        }
      }
      if (valid == null) {
        if (streaming) return;
        if (lookup != null) {
          // 矛盾的查找图不进入历史。最终校验只会按已确认的数据本地重建。
          return;
        }
        // 紧凑帧中的非法数据不能变成动作，普通 JSONL 仍走原有修复流程。
        if (explaining ||
            RegExp(
              r'"kind"\s*:\s*"(?:steps|bars|lookup|quiz|tree|compose|followups)"',
            ).hasMatch(content)) {
          out.write(uiFallback);
        } else {
          out.write(GugaUiPromptBuilder.wrap(content));
        }
        return;
      }
      hasInteraction |= parsed?.nodes.values.any(isInteractiveControl) ?? false;
      hasNativeFigure = true;
      if (out.toString().trim().isEmpty) {
        leading.add(valid);
      } else {
        out.write(valid);
        hasFigure = true;
      }
    }

    final lead = text.trimLeft();
    if (_rawDocument.hasMatch(lead)) {
      figure(lead.substring(lead.indexOf('{')), false);
    } else if (streaming && lead.length <= 80 && _pendingDocument(lead)) {
      composing = true;
      return '';
    } else {
      var cursor = 0;
      for (final m in _block.allMatches(text)) {
        out.write(text.substring(cursor, m.start));
        final lang = m[1]!.trim().toLowerCase().replaceAll('_', '-');
        final request = streaming && m[3]!.isEmpty
            ? null
            : availabilityRequest(lang, m[2]!);
        if (request != null) {
          if (m[3]!.isNotEmpty) availabilityCard(request);
        } else if (lang == 'guga-ui') {
          figure(m[2]!, m[3]!.isNotEmpty);
        } else if (lang == 'svg') {
          attemptedSvg = true;
          if (!allowFigures) {
            diagnostics?.observed(
              FigureDecision.rejected,
              FigureReason.declined,
            );
          } else if (streaming && m[3]!.isEmpty) {
            composing = true;
          } else if (m[3]!.isNotEmpty) {
            final raw = m[2]!.trim();
            final inspection = _diagrams.putIfAbsent(
              raw,
              () => inspectSvg(raw),
            );
            final parsed = inspection.document;
            if (parsed != null) {
              // 自由绘制的标签和路径无法证明某组输入或逐帧计算正确。
              // 约束同样作用于流式预览，不能把图内文字作为本轮证据。
              if (lookup != null ||
                  TeachingEvidence.needsDataView(question, prose, [
                    parsed.title,
                    parsed.description,
                    ...parsed.labels,
                  ])) {
                diagnostics?.observed(
                  FigureDecision.rejected,
                  FigureReason.mismatch,
                );
                cursor = m.end;
                continue;
              }
              diagnostics?.observed(FigureDecision.accepted);
              hasStaticDiagram = true;
              if (out.toString().trim().isEmpty) {
                leading.add(m[0]!);
              } else {
                hasFigure = true;
                out.write(m[0]);
              }
            } else {
              final (decision, reason) = switch (inspection.issue) {
                SvgIssue.claim => (
                  FigureDecision.rejected,
                  FigureReason.mismatch,
                ),
                SvgIssue.forbidden => (
                  FigureDecision.rejected,
                  FigureReason.action,
                ),
                SvgIssue.unsupported => (
                  FigureDecision.unsupported,
                  FigureReason.capability,
                ),
                _ => (FigureDecision.invalid, FigureReason.syntax),
              };
              diagnostics?.observed(decision, reason);
            }
          } else {
            diagnostics?.observed(
              FigureDecision.invalid,
              FigureReason.incomplete,
            );
          }
        } else if (allowFigures && explaining && _textFence(lang)) {
          if (streaming && m[3]!.isEmpty) {
            composing = true;
          } else {
            final drawing = m[3]!.isNotEmpty ? _drawing(m[2]!) : null;
            if (drawing != null) hasNativeFigure = true;
            if (drawing == null) {
              out.write(m[0]);
            } else if (out.toString().trim().isEmpty) {
              leading.add(drawing);
            } else {
              hasFigure = true;
              out.write(drawing);
            }
          }
        } else if (lang != 'guga-card' ||
            (allowFigures && (!explaining || allowBusinessCards))) {
          out.write(m[0]);
        }
        cursor = m.end;
      }
      var tail = text.substring(cursor);
      // 截掉尚未拼完整的协议头，保留普通代码和反引号。
      if (streaming) {
        final header = _partialHeader.allMatches(tail).lastOrNull;
        if (header != null && header.end == tail.length) {
          final pending = header[1]!
              .trimRight()
              .toLowerCase()
              .replaceAll('_', '-')
              .replaceFirst(RegExp(r'^```[ \t]*'), '```');
          if ((explaining &&
                  allowFigures &&
                  const [
                    '```text',
                    '```plaintext',
                    '```ascii',
                  ].any((lang) => lang.startsWith(pending))) ||
              '```guga-ui'.startsWith(pending) ||
              '```guga-card'.startsWith(pending) ||
              (allowFigures && '```svg'.startsWith(pending))) {
            tail = tail.substring(0, header.start);
          }
        }
      }
      out.write(tail);
    }
    if (!streaming && availability?.automatic == true && !bound) {
      availabilityCard(const {});
    }
    final reply = out.toString().trim();
    if (leading.isEmpty) return reply;
    final first = leading.join('\n\n');
    // 若模型把图写到了最前面，先等它自己的引入段，不按字数硬切句子。
    // 纯图回答只有在整轮完成后才作为独立图交付。
    final boundary = _newParagraph.firstMatch(reply);
    if (boundary == null && streaming) {
      composing = reply.isEmpty;
      return reply;
    }
    hasFigure = true;
    if (boundary == null) return reply.isEmpty ? first : '$reply\n\n$first';
    return '${reply.substring(0, boundary.start)}\n\n$first\n\n${reply.substring(boundary.end).trimLeft()}';
  }
}
