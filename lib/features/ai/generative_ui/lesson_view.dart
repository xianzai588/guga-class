import 'package:flutter/cupertino.dart' show CupertinoSlidingSegmentedControl;
import 'package:flutter/material.dart';

import '../../../ios.dart';
import 'lang/lang_view.dart';
import 'lesson.dart';
import 'registry.dart';
import 'renderer.dart';

/// 仅用户主动打开的本机示例。独立于聊天记录，关闭即释放状态。
Future<void> showLessonPreview(BuildContext context) {
  var selected = LearningExample.stairs;
  const examples = {
    LearningExample.stairs: '动态规划',
    LearningExample.binary: '二分查找',
    LearningExample.quadratic: '二次函数',
  };
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) => StatefulBuilder(
      builder: (context, update) {
        final colors = IosColors.of(context);
        return Material(
          key: const ValueKey('lesson-preview-surface'),
          color: colors.page,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 48),
                      const Expanded(
                        child: Text(
                          '互动图解',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭图解',
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 21,
                          color: colors.secondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  CupertinoSlidingSegmentedControl<LearningExample>(
                    groupValue: selected,
                    children: {
                      for (final e in examples.entries)
                        e.key: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Text(
                            e.value,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                    },
                    onValueChanged: (v) {
                      if (v != null) update(() => selected = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      key: ValueKey(selected),
                      child: GugaLangView(_previewSources[selected]!),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '示例在本机运行，不会发送消息。',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: colors.secondary),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

// 仅供体验页使用，和在线回复走同一个 v2 渲染器。
const _previewSources = {
  LearningExample.stairs: r'''
{@state n = 5}
{@const ways = [1,1,2,3,5,8,13,21]}
<card title="爬楼梯有几种走法？" subtitle="每次走 1 级或 2 级。格子里是到达每一级的走法数。">
  <svg viewBox="0 0 340 132">
    <path d={`M${26+48*(n-3)},${70-6*(n-3)} C${26+48*(n-3)},${34-6*(n-3)} ${26+48*(n-1)},${34-6*(n-1)} ${26+48*(n-1)},${70-6*(n-1)}`}
      stroke="purple" strokeWidth={1.8} fill="none"/>
    <path d={`M${26+48*(n-2)},${70-6*(n-2)} C${26+48*(n-2)},${48-6*(n-2)} ${26+48*(n-1)},${48-6*(n-1)} ${26+48*(n-1)},${70-6*(n-1)}`}
      stroke="blue" strokeWidth={1.8} fill="none"/>
    {#each ways.slice(1) as count,i}
      <rect x={5+48*i} y={70-6*i} width="42" height="32" rx="7"
        fill={i+1==n?"green":i+2==n?"blue":i+3==n?"purple":"currentColor"}
        fillOpacity={i+3>=n && i<n ? 0.13 : i>=n ? 0.015 : 0.04}
        stroke={i+1==n?"green":i+2==n?"blue":i+3==n?"purple":"currentColor"}
        strokeOpacity={i+3>=n && i<n ? 1 : i>=n ? 0.12 : 0.27}
        strokeWidth={i+3>=n && i<n ? 1.8 : 1}/>
      <text x={26+48*i} y={92-6*i} fontSize={17} textAnchor="middle"
        fontWeight={i+1==n ? "bold" : "medium"}
        fill={i+1==n?"green":i+2==n?"blue":i+3==n?"purple":"currentColor"}
        opacity={i>=n ? 0.38 : 1}>{i>=n ? "?" : count}</text>
      <text x={26+48*i} y="124" textAnchor="middle"
        fontWeight={i+3>=n && i<n ? "semibold" : "normal"}
        fill={i+1==n?"green":i+2==n?"blue":i+3==n?"purple":"currentColor"}
        opacity={i+3>=n && i<n ? 1 : 0.55}>{i+1} 级</text>
    {/each}
  </svg>
  <slider label="台阶数" min={3} max={7} step={1} bind:value={n}/>
  <row gap={3} wrap>
    <text>最后一步从第</text><text color="blue" weight="semibold">{n-1}</text>
    <text>级或第</text><text color="purple" weight="semibold">{n-2}</text>
    <text>级出发，共</text><text color="blue" weight="semibold">{ways[n-1]}</text>
    <text>+</text><text color="purple" weight="semibold">{ways[n-2]}</text>
    <text>=</text><text color="green" weight="bold">{ways[n]}</text><text>种走法。</text>
  </row>
</card>
''',
  LearningExample.binary: r'''
<card title="在有序数组中找数" subtitle="每次比较中间的数，排除一半不可能的位置。">
  <lookup method="binary" items={[2,6,9,13,21,35]} target={13}/>
</card>
''',
  LearningExample.quadratic: r'''
{@state x = 2}
{@const y = x*x}
<card title="抛物线 y = x²" subtitle="拖动滑块，比较 x 互为相反数时的高度。">
  <svg viewBox="0 0 340 198">
    <line x1="8" y1="168" x2="332" y2="168" stroke="gray"/>
    <line x1="170" y1="8" x2="170" y2="178" stroke="gray"/>
    {#each [-3,-2,-1,0,1,2,3] as v}
      <text x={170+50*v} y="189" textAnchor="middle">{v}</text>
    {/each}
    <polyline points={Array.from({length:61},(_,i)=>[20+i*5,168-16*(i/10-3)*(i/10-3)])}
      stroke="blue" strokeWidth={3} fill="none"/>
    <line x1={170+50*x} x2={170+50*x} y1="168" y2={168-16*y}
      stroke="orange" strokeDasharray="4 3"/>
    <line x1={170-50*x} x2={170-50*x} y1="168" y2={168-16*y}
      stroke="purple" strokeDasharray="4 3"/>
    <circle cx={170-50*x} cy={168-16*y} r="6" fill="purple"/>
    <circle cx={170+50*x} cy={168-16*y} r="6" fill="orange"/>
  </svg>
  <slider label="横坐标 x" min={-3} max={3} step={1} bind:value={x}/>
  <row gap={3} wrap>
    <text>x =</text><text color="orange" weight="semibold">{x}</text>
    <text>与 x =</text><text color="purple" weight="semibold">{-x}</text>
    <text>时，y 都等于</text><text color="green" weight="bold">{y}</text>
  </row>
</card>
''',
};

/// 仅替换内置走法枚举的呈现。模型文档沿用通用注册表，不能指定这个视图。
final pathLessonRegistry = createDefaultGugaComponentRegistry()
  ..register(
    GugaComponentSpec.fromSchema('text', (context, node, render) {
      if (node.id != 'routes') {
        return defaultGugaComponentRegistry
            .lookup('text')!
            .builder(context, node, render);
      }
      final index = (render.controller.get('i') as num).toInt();
      return _Routes(stairRoutes[index]);
    }),
  );

class _Routes extends StatelessWidget {
  const _Routes(this.routes);
  final List<List<int>> routes;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final secondary = IosColors.of(context).secondary;
    Widget tile(int step) {
      final color = step == 1 ? 'blue' : 'purple';
      return Container(
        alignment: Alignment.center,
        width: step * 27,
        padding: const EdgeInsets.symmetric(vertical: 3),
        decoration: BoxDecoration(
          color: gugaSeriesColor(
            color,
            dark: dark,
          ).withValues(alpha: dark ? .2 : .11),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          '$step',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: gugaTextColor(color, dark: dark),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, route) in routes.indexed)
          Semantics(
            label: '第${i + 1} 种，${route.map((v) => '走 $v 级').join('，')}',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 34,
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        color: secondary,
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Wrap(
                      spacing: 5,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [for (final step in route) tile(step)],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 自测只更新当前会话的本地选项，不发送问题、不记录到学习记忆。
class StairsCheck extends StatelessWidget {
  const StairsCheck({super.key, required this.choice, required this.onSelect});
  final int? choice;
  final ValueChanged<int> onSelect;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ios = IosColors.of(context);
    final accent = gugaTextColor('blue', dark: dark);
    final feedback = switch (choice) {
      3 => '这三种是原来的走法。现在可以从地面一步跨 3 级，还能多走一条路。',
      4 => '答对了。原来的三种走法都保留，再加上一步跨 3 级，共有 4 种。',
      6 => '试着按最后一步分组。走 1 级有两种，走 2 级和 3 级各有一种，总共 4 种。',
      _ => null,
    };
    return Container(
      margin: const EdgeInsets.only(top: 16, bottom: 4),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ios.cell,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ios.separator, width: .8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '试一试',
            style: TextStyle(
              color: accent,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '如果每次可以走 1、2 或 3 级，到第 3 级有几种走法？',
            style: TextStyle(
              fontSize: 16,
              height: 1.45,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final n in const [3, 4, 6]) ...[
                if (n != 3) const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    selected: choice == n,
                    child: OutlinedButton(
                      key: ValueKey('stairs-answer-$n'),
                      onPressed: () => onSelect(n),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                        backgroundColor: choice == n
                            ? accent.withValues(alpha: .09)
                            : null,
                        foregroundColor: choice == n
                            ? accent
                            : Theme.of(context).colorScheme.onSurface,
                        side: BorderSide(
                          color: choice == n ? accent : ios.separator,
                        ),
                      ),
                      child: Text('$n 种'),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (feedback != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  feedback,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: gugaTextColor(
                      choice == 4 ? 'green' : 'orange',
                      dark: dark,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
