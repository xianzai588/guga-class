// flutter test --no-pub tool/v1_gallery_test.dart
// 在 fda5769 上只放入本文件，加 --dart-define=V1_BEFORE=true 可复现基线。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';

import 'lang_capture.dart';

const before = bool.fromEnvironment('V1_BEFORE');
const down = '<caption textAlign="center">↓</caption>';
const arrow = before ? down : '<icon name="arrow-down" color="secondary"/>';
const comparison = '''
{#each [["应记忆内容成功写入",3,12],["用户纠正成功生效",0,3]] as r}
  <title>{r[0]}</title>
  <progress label="对照版" value={r[1]} max={r[2]} color="gray"/>
  <progress label="AI 4.1 候选版" value={r[2]} max={r[2]}/>
{/each}
<divider/>
<grid columns={3} gap={8}>
  <metric label="误记忆" value="0/9"/>
  <metric label="跨会话召回" value="10/10"/>
  <metric label="学科偏好隔离" value="2/2"/>
</grid>
<caption>监督方记录的有限样本结果，候选提交为 2c7fc45，未经独立复测。</caption>''';
const flow =
    '''
<card gap={9}>
  ${before ? '<col gap={9}>' : '<list connector="arrow">'}
    <text>用户　我主要学习算法，平时用 C++，不过做数据分析的时候用 Python。</text>
    {#each ["模型自主识别值得记忆的信息","本机检查原话、主体、否定、假设、范围"] as s}
      ${before ? '$down<box border padding={9} radius="md" align="center">{s}</box>' : '<list-item>{s}</list-item>'}
    {/each}
    ${before ? down : ''}
    <grid gap={8}>
      {#each [["编程偏好","算法学习使用 C++"],["条件偏好","数据分析使用 Python"]] as r}
        ${before ? '<box border padding={9} radius="md"><title>{r[0]}</title><caption>{r[1]}</caption></box>' : '<grid-item title={r[0]}>{r[1]}</grid-item>'}
      {/each}
    </grid>
  ${before ? '</col>' : '</list>'}
  <caption>目标记忆行为示意，具体归纳仍须符合原话核验规则。</caption>
</card>''';

const engines =
    '''[["cpu","模型适配","能力画像、超时、上下文"],["message","上下文引擎","历史、实时图解状态"],["brain","记忆引擎","画像、召回、原话证据"],["wrench","工具运行时","权限、预算、调用反馈"]]''';
const tools =
    '''[["globe","联网"],["calendar","课表"],["calculator","计算"],["file","文件"],["database","记忆"],["plug","MCP"]]''';
const architecture =
    '''
<card gap={10}>
  <title size="lg" textAlign="center">Guga AI 4.1</title>
  <caption textAlign="center">统一智能体运行时</caption>
  <divider/>
  <grid gap={7}>
    {#each $engines as r,i}
      ${before ? '<box border radius="md" padding={9} gap={4}><icon name={["settings","layers","star","refresh"][i]} color="blue"/><title>{r[1]}</title><caption>{r[2]}</caption></box>' : '<grid-item icon={r[0]} title={r[1]}>{r[2]}</grid-item>'}
    {/each}
  </grid>
  $arrow
  <title textAlign="center">模型自主决策循环</title>
  <caption textAlign="center">理解任务 → 调用工具 → 观察结果 → 继续执行</caption>
  <grid columns={3} gap={6}>
    {#each $tools as r,i}
      ${before ? '<box border radius="md" align="center" padding={7}><icon name={["circle","square","plus","layers","settings","refresh"][i]} color="secondary"/><text>{r[1]}</text></box>' : '<grid-item icon={r[0]}>{r[1]}</grid-item>'}
    {/each}
  </grid>
  $arrow
  <box border radius="md" padding={10} align="center" gap={4}>
    <title>统一交付引擎</title><caption>求值 · 布局 · 安全 · 修复 · 流式事件</caption>
  </box>
  <title textAlign="center">Guga Intelligent UI</title>
  <caption textAlign="center">文字、图解、交互工具、来源、业务卡片</caption>
</card>''';

const rowsStart = before ? '<col gap={12}>' : '<list connector="divider">';
const rowsEnd = before ? '</col>' : '</list>';
const layers =
    '''
<card>
  $rowsStart
  {#each [["L1 · 确定性检查","程序负责","检查语法、空图、求值、资源、权限和布局。"],["L2 · 任务完整性检查","轻量诊断","检查不存在的控件、悬空的操作引导、未交付的内容。"],["L3 · 受限修订","模型参与","对存在缺陷的图解最多修订一次，失败后保留有效内容并说明原因。"]] as r,i}
    ${before ? '{#if i}<divider/>{/if}<text style="heading" tag={r[1]}>{r[0]}</text><text>{r[2]}</text>' : '<list-item title={r[0]} tag={r[1]}>{r[2]}</list-item>'}
  {/each}
  $rowsEnd
</card>''';

// 第二组只给出约数，两版画廊共用同一组示意值。
const chart = '''
<title>整批任务耗时</title>
<bar_chart labels={["GPT-6.1-sol","GPT-6.3-astra"]} unit="s" max={1800}
  series={[{label:"对照版",values:[556,1640]},{label:"4.1 候选版",values:[482,1496]}]}/>
<caption>点按任一组柱子，查看两版的耗时。</caption>''';
const oldChart = '''
<title>整批任务耗时</title>
<svg viewBox="0 0 340 220">
  {#each [0,450,900,1350,1800] as v,i}
    <line x1={53} x2={336} y1={190-i*45} y2={190-i*45} stroke="currentColor" opacity={0.16} strokeDasharray="3 3"/>
    <text x={47} y={194-i*45} textAnchor="end" fill="currentColor" fontSize={11}>{v} s</text>
  {/each}
  {#each [[556,482],[1640,1496]] as row,i}
    {#each row as v,j}
      <rect x={64+i*142+j*60} y={190-v/10} width={56} height={v/10} rx={5} fill={j?"blue":"gray"}/>
    {/each}
    <text x={122+i*142} y={211} textAnchor="middle" fill="currentColor" fontSize={12}>{["GPT-6.1-sol","GPT-6.3-astra"][i]}</text>
  {/each}
</svg>
<row justify="center"><box radius="full" size={9} background="gray"/><caption>对照版</caption><box radius="full" size={9} background="blue"/><caption>4.1 候选版</caption></row>
<caption>两版耗时分别为 556 / 482 s 和 1640 / 1496 s。</caption>''';

const energy =
    '''
{@state m=2}{@state v=4}
<card title="为什么渲染通过不等于内容正确？" subtitle="以动能为例，两套公式都可以正常联动。">
  <slider label="质量" unit="kg" min={1} max={10} bind:value={m}/>
  <slider label="速度" unit="m/s" min={1} max={10} bind:value={v}/>
  <divider/>
  <grid gap={12}>
    {#each ["正确公式","模型错误公式"] as label,i}
      <col gap={7}>
        <caption>{label}</caption>
        {#if i}<text>\\(E_k=mv^2\\)</text>{:else}<text>\\(E_k=\\frac12 mv^2\\)</text>{/if}
        <metric value={m*v*v*(i?1:0.5)} digits={1} unit="J" color={i?"red":"green"}/>
        ${before ? '<row gap={4}><icon size={14} name={i?"info":"check"} color={i?"red":"green"}/><text size="sm" color={i?"red":"green"}>{i?"可交互但结论错误":"正确且可交互"}</text></row>' : '<callout inline tone={i?"danger":"success"} value={i?"可交互但结论错误":"正确且可交互"}/>'}
      </col>
    {/each}
  </grid>
  <caption>两者都能通过语法、布局和联动检查，独立验证才能识别公式错误。</caption>
</card>''';

const sizes =
    '''
<title>工程复杂度仍在增长</title>
{#each [["AI 3.0 初期",2192],["上次审查",3451],["最新版本",4718]] as r}
  ${before ? '<row><text>{r[0]}</text><spacer/><caption>{r[1]} 行</caption></row><box height={8} radius="full" background="surface-secondary"><box width={100*r[1]/4718+"%"} height={8} radius="full" background="blue"/></box>' : '<progress label={r[0]} value={r[1]} max={4718} unit="行" showMax={false}/>'}
{/each}''';

const scores =
    '''
<title>各模块工程成熟度变化</title>
{#each [["生成式 UI 引擎",88,93],["Agent 自主编排",78,85],["长期记忆基础设施",80,90],["自动记忆体验",65,82],["模型接口适配",58,83],["连续对话与上下文",65,85],["联网研究",70,82],["文件及 MCP",15,68],["长任务恢复",15,48]] as r}
  ${before ? '<col gap={4}><row><text>{r[0]}</text><spacer/><caption>{r[1]} → {r[2]}</caption></row>{#each [r[1],r[2]] as n,i}<box height={6} radius="full" background="surface-secondary"><box height={6} radius="full" width={n+"%"} background={i?"blue":"gray"}/></box>{/each}</col>' : '<progress label={r[0]} before={r[1]} value={r[2]}/>'}
{/each}''';

const tables = '''
<table columns={["等级","含义","咕嘎状态"]} rows={[["L1","普通聊天客户端","已超越"],["L2","记忆、附件、工具增强助手","已具备"],["L3","自主工具调用的垂直领域 Agent","已具备"],["L4","通用交互式 Agent","已具备主要架构，质量待成熟"],["L5","长时间自主执行的通用 Agent","尚未达到"]]}/>
<table columns={["对照组","目的"]} rows={[["直接调用原始模型 API","测量模型本身能力"],["AI 4.1 以前的冻结版本","测量架构升级收益"],["最新咕嘎","测量实际产品表现"]]}/>''';

const versions =
    '''
$rowsStart
{#each [["AI 2.0","让 AI 拥有更多功能","技能、记忆、课表和固定卡片。"],["AI 3.0","让 AI 可以生成交互界面","原生渲染器、声明式协议、状态联动。"],["AI 4.0","让 AI 成为真正的 Agent","工具循环、联网、上下文、执行过程。"],["AI 4.1","让 AI 在可靠边界内自由发挥","统一语言、模型自主决策、能力适配、分层记忆与交付验证。"]] as r,i}
  ${before ? '{#if i}<divider/>{/if}<row align="start"><box width={56}><text color={i===3?"blue":"secondary"}>{r[0]}</text></box><col flex={1} gap={4}><title>{r[1]}</title><caption>{r[2]}</caption></col></row>' : '<list-item label={r[0]} current={i===3} title={r[1]}>{r[2]}</list-item>'}
{/each}
$rowsEnd''';

const http =
    '''
<title>从排队到多路复用，再到流之间更独立</title>
${before ? '<col gap={8}>' : '<list connector="arrow">'}
{#each [["HTTP/1.1","文本报文 · 持久连接","并发通常依靠多条 TCP 连接"],["HTTP/2","二进制帧 · 多路复用 · HPACK","多个流共享一条 TCP 连接"],["HTTP/3","QUIC 多路复用 · QPACK","传输层按流交付，减少跨流等待"]] as r,i}
  ${before ? '{#if i}<caption textAlign="center">↓</caption>{/if}<box border padding={12} radius="lg" gap={4}><title>{r[0]}</title><text>{r[1]}</text><caption>{r[2]}</caption></box>' : '<list-item title={r[0]}><text>{r[1]}</text><caption>{r[2]}</caption></list-item>'}
{/each}
$rowsEnd''';

void main() {
  testWidgets('V1 · 393 逻辑像素 · 同源明暗对照', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 1300);
    addTearDown(t.view.reset);
    await t.runAsync(loadFonts);
    final out = Directory('build/v1-gallery/${before ? "before" : "after"}')
      ..createSync(recursive: true);
    for (final mode in Brightness.values) {
      for (final e in const {
        '01-comparison': comparison,
        '02-flow': flow,
        '03-grid': architecture,
        '04-layers': layers,
        '05-chart': before ? oldChart : chart,
        '08-status': energy,
        '10-sizes': sizes,
        '11-scores': scores,
        '12-tables': tables,
        '14-versions': versions,
        'http': http,
        if (!before)
          'icons': '''
          <grid columns={4} gap={6}>
            {#each "cpu message brain wrench globe calendar calculator file database plug search clock user users book code chart layers shield lock check-circle alert-circle info x-circle arrow-right arrow-down arrow-left trend-up trend-down lightbulb target flag star heart map image link settings zap cloud home rotate-ccw refresh chevron-right chevron-left play pause check plus minus circle square".split(" ") as name}
              <col align="center" gap={3} padding={[5,0]}>
                <icon name={name} size={21}/>
                <caption size={10} textAlign="center">{name}</caption>
              </col>
            {/each}
          </grid>''',
      }.entries) {
        final log = GugaLangDiagnostics(checkBounds: true);
        final key = await mountPreview(
          t,
          e.value,
          log,
          brightness: mode,
          paper: mode == Brightness.light
              ? Colors.white
              : const Color(0xff14161a),
        );
        Future<void> save(String name) async {
          expect(log.current, isNotNull, reason: name);
          expect(log.renderErrors, isEmpty, reason: name);
          expect(log.warnings, isEmpty, reason: name);
          expect(t.takeException(), isNull);
          expect(find.text('图解暂时无法显示'), findsNothing);
          await savePreview(t, key, File('${out.path}/$name-${mode.name}.png'));
        }

        if (!before) {
          final result = inspectGuga(e.value);
          expect(result.failed, isFalse, reason: '${e.key} ${result.summary}');
        }
        await save(e.key);
        if (!before && e.key == '05-chart') {
          for (final label in ['GPT-6.1-sol', 'GPT-6.3-astra']) {
            await t.tap(find.text(label));
            await t.pumpAndSettle();
            expect(find.text(label), findsNWidgets(2));
            await save(label.endsWith('sol') ? '06-first' : '05-second');
          }
        }
      }
    }
  });
}
