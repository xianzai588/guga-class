import 'package:flutter/material.dart';

import '../../ios.dart';
import 'answer.dart';
import 'research.dart';
import 'web_search.dart';

/// 单次查询在这里明确显示发送边界。没有搜索开关残留到下一次对话。
Future<String?> askWebQuery(
  BuildContext context,
  String host,
  String draft, {
  bool agent = false,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  constraints: const BoxConstraints(maxWidth: 540),
  builder: (_) => _Query(host: host, draft: draft, agent: agent),
);

class _Query extends StatefulWidget {
  const _Query({required this.host, required this.draft, required this.agent});
  final String host, draft;
  final bool agent;

  @override
  State<_Query> createState() => _QueryState();
}

class _QueryState extends State<_Query> {
  late final input = TextEditingController(text: widget.draft);
  int get limit => widget.agent
      ? 120
      : widget.host == 'api.tavily.com'
      ? 400
      : 1200;
  bool get valid =>
      input.text.trim().isNotEmpty &&
      input.text.length <= limit &&
      publicKeywords(input.text.trim(), limit: limit);

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void submit() {
    if (valid) {
      Navigator.pop(context, input.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final ios = IosColors.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.language_rounded, size: 21),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.agent ? '确认检索词' : '联网搜索',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 18,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭搜索',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, size: 22),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const ValueKey('web-query'),
                  controller: input,
                  autofocus: true,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: limit,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => submit(),
                  decoration: InputDecoration(
                    hintText: '想查什么？',
                    filled: true,
                    fillColor: ios.fill,
                    border: OutlineInputBorder(
                      borderSide: BorderSide.none,
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
                Text(
                  widget.agent
                      ? '可编辑上方关键词。仅将这些字发给 ${widget.host} 检索，请移除个人信息。搜索结果将交给当前模型继续回答，可能额外计费。'
                      : '仅将上方文字交给 ${widget.host} 联网检索，不附带历史、课表、记忆或文件。搜索可能额外计费。',
                  style: TextStyle(
                    color: ios.secondary,
                    height: 1.45,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                ValueListenableBuilder(
                  valueListenable: input,
                  builder: (_, value, _) => FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(44, 48),
                    ),
                    onPressed: valid ? submit : null,
                    label: Text(widget.agent ? '允许本次检索' : '搜索一次'),
                    icon: const Icon(Icons.search_rounded, size: 19),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 搜索结果不能创建本地交互、网页预览或变更提案。链接只取结构化引用，
/// 打开前和普通回答一样向用户展示域名及完整地址。
class SearchReply extends StatelessWidget {
  const SearchReply(this.text, this.data, {super.key});
  final String text;
  final List data;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final sources = data
        .map(SearchSource.read)
        .whereType<SearchSource>()
        .take(16)
        .toList();
    final body = text
        .replaceAllMapped(
          RegExp(r'\[([^\]\n]{1,300})\]\((https://[^\s)]+)\)'),
          (m) {
            final i = sources.indexWhere((s) => s.uri.toString() == m[2]);
            return i < 0 ? m[1]! : '[${i + 1}]';
          },
        )
        .replaceAllMapped(RegExp(r'[（(](\[\d+\])[）)]'), (m) => m[1]!)
        .replaceAll('**', '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.language_rounded, color: colors.primary, size: 16),
            const SizedBox(width: 6),
            Text(
              '网页搜索 · ${sources.length} 个来源',
              style: TextStyle(
                color: colors.primary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (body.isNotEmpty)
          SelectableText(
            body,
            style: const TextStyle(fontSize: 16, height: 1.55),
          ),
        if (body.isNotEmpty) const SizedBox(height: 12),
        for (final (i, source) in sources.indexed)
          ListTile(
            key: ValueKey('web-source-$i'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            horizontalTitleGap: 4,
            leading: Text(
              '[${i + 1}]',
              style: TextStyle(color: colors.primary),
            ),
            title: Text(
              source.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            subtitle: Text(
              source.uri.host,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.open_in_new_rounded, size: 17),
            onTap: () => confirmAnswerLink(context, source.uri.toString()),
          ),
      ],
    );
  }
}
