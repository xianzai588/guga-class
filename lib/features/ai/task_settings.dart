import 'package:flutter/material.dart';

import '../../ios.dart';
import '../../ai_settings.dart';
import 'agent_budget.dart';

class TaskSettingsPage extends StatefulWidget {
  const TaskSettingsPage({
    super.key,
    required this.initial,
    required this.model,
    required this.window,
  });
  final TaskLimits initial;
  final String model;
  final int window;
  @override
  State<TaskSettingsPage> createState() => _TaskSettingsState();
}

class _TaskSettingsState extends State<TaskSettingsPage> {
  final _form = GlobalKey<FormState>();
  late final _values = widget.initial.toJson();
  Widget _field(String key, String label, {bool decimal = false}) {
    final value = _values[key];
    return TextFormField(
      key: ValueKey('budget-$key'),
      initialValue: value == 0 ? '' : value.toString(),
      decoration: InputDecoration(labelText: label, hintText: '未设置'),
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      validator: (raw) {
        final text = raw?.trim() ?? '';
        final n = text.isEmpty
            ? 0
            : decimal
            ? double.tryParse(text)
            : int.tryParse(text);
        if (n == null || !n.isFinite || n < 0 || n > 100000000) {
          return '请填写有效非负数';
        }
        if (key == 'window' && n > 0 && (n < 1024 || n > 10000000)) {
          return '请输入 1024 至 10000000';
        }
        _values[key] = n;
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    final hint = TextStyle(color: ios.secondary, fontSize: 13, height: 1.5);
    return Scaffold(
      appBar: AppBar(
        title: const Text('任务预算与恢复'),
        actions: [
          TextButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              final v = TaskLimits.read(_values);
              if (v.cost > 0 && (v.inputPrice <= 0 || v.outputPrice <= 0)) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('请同时填写输入和输出单价')));
                return;
              }
              Navigator.pop(context, v);
            },
            child: const Text('保存'),
          ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                widget.model,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                '${AiProfiles.windowSummary(widget.window, widget.initial.window)}。\n仅用于当前接口和模型。留空或填 0 表示不另设限。',
                style: hint,
              ),
              _field('window', '已核对的接口上下文上限'),
              _field('input', '整轮输入 Token'),
              _field('output', '整轮输出 Token'),
              const SizedBox(height: 24),
              Text('模型费用估算', style: Theme.of(context).textTheme.titleMedium),
              _field('inputPrice', '每百万输入 Token 单价', decimal: true),
              _field('outputPrice', '每百万输出 Token 单价', decimal: true),
              _field('cost', '每轮预算（同一币种）', decimal: true),
              const SizedBox(height: 12),
              Text(
                '按预估输入和预留输出控制新请求，有分项用量时重新结算。图片、推理、缓存和工具服务可能另行计费，请以服务商账单为准。',
                style: hint,
              ),
              const SizedBox(height: 20),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('保留安全恢复点'),
                value: _values['recovery'] == true,
                onChanged: (v) => setState(() => _values['recovery'] = v),
              ),
              Text(
                '加密保存普通文字任务的问题、进度和已用预算。意外中断后，可从对话列表主动继续，重新核对权限和资料，可能再次计费。临时对话、附件和可能已写入的操作不恢复。',
                style: hint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
