import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../glass_dock.dart';
import '../../../ios.dart';
import 'protocol.dart';
import 'state.dart';

class GugaPlanDraftPayload {
  const GugaPlanDraftPayload({
    required this.title,
    required this.parameters,
    this.notes,
  });

  final String title;
  final Map<String, Object> parameters;
  final String? notes;
}

/// 白名单受控动作回调集合：所有副作用动作均需真实用户交互触发，
/// 渲染与表达式求值期间绝不调用，流未完成（partial）时自动禁止副作用动作。
class GugaActionCallbacks {
  const GugaActionCallbacks({
    this.onSendPrompt,
    this.onOpenSchedule,
    this.onOpenExam,
    this.onPreviewPlan,
    this.onSavePlan,
    this.onCopyOverride,
    this.onStatus,
  });

  final Future<void> Function(String prompt)? onSendPrompt;
  final void Function(String? date)? onOpenSchedule;
  final void Function(String? examId)? onOpenExam;
  final Future<void> Function(GugaPlanDraftPayload draft)? onPreviewPlan;
  final Future<void> Function(GugaPlanDraftPayload draft)? onSavePlan;
  final Future<void> Function(String formattedText)? onCopyOverride;
  final void Function(String message)? onStatus;
}

class GugaActionResult {
  const GugaActionResult({required this.ok, required this.message});
  final bool ok;
  final String message;
}

class GugaActionDispatcher {
  const GugaActionDispatcher({this.callbacks = const GugaActionCallbacks()});

  final GugaActionCallbacks callbacks;

  Future<GugaActionResult> dispatch({
    required BuildContext? context,
    required GugaUiController controller,
    required Map<String, dynamic> action,
    bool userTriggered = true,
  }) async {
    if (!userTriggered) {
      return const GugaActionResult(ok: false, message: '动作只能由真实用户交互触发');
    }
    final type = action['type'];
    if (type is! String) {
      return const GugaActionResult(ok: false, message: '缺少动作类型');
    }

    // 未完成流仅允许查看，禁止触发副作用动作（本地状态修改除外）
    final isLocalOnly = type == 'set_state' || type == 'reset_state';
    if (!controller.ended && !isLocalOnly) {
      return const GugaActionResult(ok: false, message: '组件尚未生成完毕，暂不可执行该动作');
    }

    switch (type) {
      case 'set_state':
        final bind = action['bind'];
        if (!isSafeGugaId(bind)) {
          return const GugaActionResult(ok: false, message: '非法状态绑定');
        }
        try {
          controller.set(bind as String, action['value'] as Object);
          return const GugaActionResult(ok: true, message: '已更新状态');
        } catch (e) {
          return GugaActionResult(ok: false, message: '无法更新状态：$e');
        }

      case 'reset_state':
        controller.resetState();
        _notify(context, '已重置参数');
        return const GugaActionResult(ok: true, message: '已重置参数');

      case 'copy':
        final fields = action['fields'];
        if (fields is! List || fields.isEmpty) {
          return const GugaActionResult(ok: false, message: '未声明可复制字段');
        }
        final map = <String, Object>{};
        for (final f in fields) {
          if (!isSafeGugaId(f)) {
            return const GugaActionResult(ok: false, message: '包含非法字段名');
          }
          try {
            map[f as String] = controller.get(f);
          } catch (_) {
            return GugaActionResult(ok: false, message: '字段 $f 不存在');
          }
        }
        final formatted = const JsonEncoder.withIndent('  ').convert(map);
        if (callbacks.onCopyOverride != null) {
          await callbacks.onCopyOverride!(formatted);
          if (context != null && context.mounted) {
            _notify(context, '已复制当前参数');
          } else {
            callbacks.onStatus?.call('已复制当前参数');
          }
          return const GugaActionResult(ok: true, message: '已复制当前参数');
        }
        try {
          await Clipboard.setData(ClipboardData(text: formatted));
          if (context != null && context.mounted) {
            _notify(context, '已复制当前参数');
          } else {
            callbacks.onStatus?.call('已复制当前参数');
          }
          return const GugaActionResult(ok: true, message: '已复制当前参数');
        } catch (_) {
          if (context != null && context.mounted) {
            await _showManualCopySheet(context, formatted);
          }
          return const GugaActionResult(ok: true, message: '请手动复制参数');
        }

      case 'send_prompt':
        if (callbacks.onSendPrompt == null) {
          return const GugaActionResult(ok: false, message: '当前环境未启用对话发送');
        }
        final template = action['template'];
        if (template is! String || template.trim().isEmpty) {
          return const GugaActionResult(ok: false, message: '缺少提示词模板');
        }
        final fields = action['fields'] is List
            ? (action['fields'] as List).whereType<String>().toList()
            : const <String>[];
        final params = <String, Object>{};
        var rendered = template.trim();
        for (final f in fields) {
          if (!isSafeGugaId(f)) continue;
          final v = controller.get(f);
          params[f] = v;
          rendered = rendered.replaceAll('{{$f}}', '$v');
        }
        if (params.isNotEmpty && !template.contains('{{')) {
          rendered = '$rendered\n参数：${jsonEncode(params)}';
        }
        if (context != null && context.mounted) {
          final ok = await showCupertinoDialog<bool>(
            context: context,
            builder: (ctx) => CupertinoAlertDialog(
              title: const Text('确认发送以下参数给 AI？'),
              content: Text(rendered),
              actions: [
                CupertinoDialogAction(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('取消'),
                ),
                CupertinoDialogAction(
                  isDefaultAction: true,
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('发送'),
                ),
              ],
            ),
          );
          if (ok != true) {
            return const GugaActionResult(ok: false, message: '已取消发送');
          }
        }
        await callbacks.onSendPrompt!(rendered);
        return const GugaActionResult(ok: true, message: '已发送请求');

      case 'open_schedule':
        final date = action['date'] is String ? action['date'] as String : null;
        if (callbacks.onOpenSchedule == null) {
          return const GugaActionResult(ok: false, message: '当前环境不支持跳转课表');
        }
        callbacks.onOpenSchedule!(date);
        return const GugaActionResult(ok: true, message: '已打开课表');

      case 'open_exam':
        final examId = action['examId'] is String
            ? action['examId'] as String
            : null;
        if (callbacks.onOpenExam == null) {
          return const GugaActionResult(ok: false, message: '当前环境不支持打开考试');
        }
        callbacks.onOpenExam!(examId);
        return const GugaActionResult(ok: true, message: '已打开考试详情');

      case 'preview_plan':
      case 'save_plan':
        final draft = _buildPlanDraft(controller, action);
        final handler = type == 'preview_plan'
            ? callbacks.onPreviewPlan
            : callbacks.onSavePlan;
        if (handler == null) {
          return const GugaActionResult(ok: false, message: '当前环境尚未连接学习计划存储');
        }
        await handler(draft);
        return GugaActionResult(
          ok: true,
          message: type == 'preview_plan' ? '已打开计划预览' : '已提交计划保存',
        );

      default:
        _notify(context, '动作未授权');
        return GugaActionResult(ok: false, message: '动作未授权：$type');
    }
  }

  GugaPlanDraftPayload _buildPlanDraft(
    GugaUiController controller,
    Map<String, dynamic> action,
  ) {
    final title = action['title'] is String &&
            (action['title'] as String).trim().isNotEmpty
        ? (action['title'] as String).trim()
        : '自定义复习计划';
    final fields = action['fields'] is List
        ? (action['fields'] as List).whereType<String>().toList()
        : controller.snapshot.keys.toList();
    final params = <String, Object>{};
    for (final f in fields) {
      if (isSafeGugaId(f)) {
        try {
          params[f] = controller.get(f);
        } catch (_) {}
      }
    }
    return GugaPlanDraftPayload(
      title: title,
      parameters: params,
      notes: action['notes'] is String ? action['notes'] as String : null,
    );
  }

  void _notify(BuildContext? context, String message) {
    callbacks.onStatus?.call(message);
    if (context != null && context.mounted) {
      showDockToast(context, message);
    }
  }

  Future<void> _showManualCopySheet(BuildContext context, String text) =>
      showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        backgroundColor: IosColors.of(context).page,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (ctx) => Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '当前系统未允许自动剪贴板，请手动复制：',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: IosColors.of(ctx).cell,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SelectableText(
                  text,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('关闭'),
              ),
            ],
          ),
        ),
      );
}
