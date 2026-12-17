import 'package:flutter/material.dart';

import 'answer.dart' show confirmAnswerLink;
import 'web_search.dart';

/// 与消息中的 at 共用原始正文坐标。只有已校验的来源才可用于段末胶囊和过程列表。
class ReplyStep {
  const ReplyStep(this.at, this.label, this.query, this.refs);
  final int at;
  final String label;
  final String? query;
  final Set<int> refs;

  String get status => query != null
      ? '已搜索 · $query · ${refs.length} 个来源'
      : refs.isNotEmpty
      ? '已读取 · 来源 ${refs.join("、")}'
      : '已完成 · $label';

  static List<ReplyStep> read(List rows, List sources) => [
    for (final row in rows)
      if (row case {'at': final int at, 'label': final String label})
        ReplyStep(
          at,
          label,
          row['query'] is String ? row['query'] as String : null,
          {
            if (row['refs'] case final List ids)
              for (final id in ids.whereType<int>())
                if (id >= 1 &&
                    id <= 16 &&
                    id <= sources.length &&
                    SearchSource.read(sources[id - 1]) != null)
                  id,
          },
        ),
  ];
}

/// 完成时只留一行。详情在浮层中显示，不改变下方图解的布局和状态。
class ReplyProcess extends StatelessWidget {
  const ReplyProcess({
    super.key,
    required this.steps,
    required this.sources,
    this.details,
    this.notice,
  });
  final List steps, sources;
  final WidgetBuilder? details;
  final String? notice;

  @override
  Widget build(BuildContext context) {
    final records = ReplyStep.read(steps, sources);
    final searches = records.where((s) => s.query != null).length;
    final refs = {for (final step in records) ...step.refs};
    final fg = Theme.of(context).colorScheme.onSurfaceVariant;

    Widget control(String title, String label, WidgetBuilder content) =>
        Tooltip(
          message: title,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => showModalBottomSheet<void>(
              context: context,
              useSafeArea: true,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (ctx) => SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(title, style: Theme.of(ctx).textTheme.titleMedium),
                      const SizedBox(height: 10),
                      content(ctx),
                    ],
                  ),
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 13, color: fg),
                    ),
                  ),
                  Icon(Icons.expand_more_rounded, size: 16, color: fg),
                ],
              ),
            ),
          ),
        );
    return Row(
      children: [
        Icon(
          notice == null
              ? Icons.check_circle_outline_rounded
              : Icons.info_outline_rounded,
          size: 15,
          color: fg,
        ),
        const SizedBox(width: 5),
        Flexible(
          child: control(
            '查看过程',
            [
              ?notice,
              searches > 0 ? '搜索 $searches 次' : '${records.length} 次调用',
            ].join(' · '),
            (ctx) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final step in records)
                  SourceDisclosure(sources, step.refs, status: step.status),
                if (details != null) ...[
                  const SizedBox(height: 12),
                  details!(ctx),
                ],
              ],
            ),
          ),
        ),
        if (refs.isNotEmpty) ...[
          Text(' · ', style: TextStyle(color: fg)),
          Flexible(
            child: control(
              '查看来源',
              '来源 ${refs.length} 个',
              (_) => SearchReply('', sources, numbers: refs),
            ),
          ),
        ],
      ],
    );
  }
}

/// 正文只提供位置及编号，来源地址、站名与展开列表始终取自实际响应。
class SourceDisclosure extends StatefulWidget {
  const SourceDisclosure(this.data, this.numbers, {super.key, this.status});
  final List data;
  final Set<int> numbers;
  final String? status;

  @override
  State<SourceDisclosure> createState() => _SourceDisclosureState();
}

class _SourceDisclosureState extends State<SourceDisclosure> {
  bool open = false;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final valid = <int, SearchSource>{};
    for (final id in widget.numbers) {
      if (id < 1 || id > widget.data.length || id > 16) continue;
      final row = widget.data[id - 1];
      if (row is! Map) continue;
      if (SearchSource.read(row) case final s?) valid[id] = s;
    }
    final status = widget.status;
    if (valid.isEmpty && status == null) return const SizedBox.shrink();
    final host = valid.isEmpty
        ? ''
        : valid.values.first.uri.host.replaceFirst(RegExp(r'^www\.'), '');
    final label =
        status ?? '$host${valid.length > 1 ? " +${valid.length - 1}" : ""}';
    final fg = colors.onSurfaceVariant;
    final pill = status == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: pill
              ? colors.onSurface.withValues(alpha: 0.065)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: valid.isEmpty ? null : () => setState(() => open = !open),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: pill ? 9 : 0,
                vertical: 5,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    pill
                        ? Icons.language
                        : valid.isEmpty
                        ? Icons.check_rounded
                        : Icons.travel_explore_rounded,
                    size: 15,
                    color: fg,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: fg,
                        fontSize: pill ? 12 : 13,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (valid.isNotEmpty)
                    Icon(
                      open ? Icons.expand_less : Icons.expand_more,
                      size: 16,
                      color: fg,
                    ),
                ],
              ),
            ),
          ),
        ),
        if (open) SearchReply('', widget.data, numbers: valid.keys.toSet()),
      ],
    );
  }
}

/// 打开前和普通回答一样向用户展示域名及完整地址。
class SearchReply extends StatelessWidget {
  const SearchReply(this.text, this.data, {super.key, this.numbers});
  final Set<int>? numbers;
  final String text;
  final List data;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final records = <Map>[];
    final sources = <SearchSource>[];
    final ids = <int>[];
    for (final (index, row) in data.take(16).indexed) {
      if (row is! Map || numbers?.contains(index + 1) == false) continue;
      final source = SearchSource.read(row);
      if (source == null) continue;
      ids.add(index + 1);
      sources.add(source);
      records.add(row);
      if (sources.length == 16) break;
    }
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
        if (numbers == null) ...[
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
        ],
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
              '[${ids[i]}]',
              style: TextStyle(color: colors.primary),
            ),
            title: Text(
              source.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            subtitle: Text(
              [
                source.uri.host,
                if (records[i]['pageRead'] is bool)
                  records[i]['pageRead'] == true ? '已读原文' : '搜索摘要',
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: records[i]['pageRead'] is bool
                ? IconButton(
                    tooltip: '查看引用依据',
                    icon: const Icon(Icons.fact_check_outlined, size: 19),
                    onPressed: () => _evidence(context, source, records[i]),
                  )
                : const Icon(Icons.open_in_new_rounded, size: 17),
            onTap: () => confirmAnswerLink(context, source.uri.toString()),
          ),
      ],
    );
  }

  void _evidence(BuildContext context, SearchSource source, Map record) {
    final read = record['pageRead'] == true;
    final address =
        SearchSource.read({'url': record['readUrl']})?.uri ?? source.uri;
    final theme = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 540),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(source.title, style: theme.titleMedium),
              const SizedBox(height: 12),
              Text(read ? '网页文字片段' : '检索服务摘要，未读取网页', style: theme.labelLarge),
              if (record['evidence'] case final String text)
                SelectableText(text)
              else
                const Text('此来源当前没有可用片段。原文和摘要不随会话保存。'),
              if (record['claim'] case final String claim) ...[
                const SizedBox(height: 12),
                Text('回答中的引用', style: theme.labelLarge),
                SelectableText(claim),
              ],
              if (record['dates'] case final List dates) ...[
                const SizedBox(height: 12),
                Text('原文片段提及的日期，含义请参照上下文', style: theme.labelLarge),
                Text(dates.whereType<String>().take(8).join('、')),
              ],
              const SizedBox(height: 12),
              Text('来源身份及结论仍需核对', style: theme.bodySmall),
              TextButton.icon(
                onPressed: () => confirmAnswerLink(context, address.toString()),
                label: Text('打开 ${address.host}'),
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
