// flutter test --no-pub tool/v1_gallery_r2_test.dart --dart-define=V1_CMP=../_tasks/v1-cmp
// 首轮 HTTP / 柱图基线读取 build/v1-gallery/after 下的原始截图。
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';

import 'lang_capture.dart';
import 'v1_gallery_test.dart' as first show http, chart;

const refs = String.fromEnvironment('V1_CMP', defaultValue: '../_tasks/v1-cmp');
const gallery = 'build/v1-gallery-r2';
typedef _Crop = (String, int, int);
typedef _Example = ({String name, List<_Crop> crops, String source});

const _cases = <_Example>[
  (
    name: 'q1-stack',
    crops: [('q1-http-chatgpt-3', 430, 724)],
    source: '''
<card gap={8}>
  <grid columns={3} gap={6}>
    {#each ["HTTP/1.1","HTTP/2","HTTP/3"] as p}<title size={14} textAlign="center">{p}</title>{/each}
  </grid>
  <grid columns={3} gap={6}>
    {#each [["HTTP/1.1","gray"],["HTTP/2","blue"],["HTTP/3","green"],["TLS（可选）","purple"],["TLS（通常）","purple"],["QUIC + TLS 1.3","green"],["TCP","blue"],["TCP","blue"],["UDP","green"],["IP","gray"],["IP","gray"],["IP","gray"]] as p}
      <grid-item tone={p[1]}>{p[0]}</grid-item>
    {/each}
  </grid>
</card>''',
  ),
  (
    name: 'q1-status',
    crops: [('q1-http-chatgpt-4', 282, 681)],
    source: '''
{@state mode="正常传输"}
{@const ok=mode==="正常传输"}
<card gap={10}>
  <title tone={ok?"green":"red"} tag={ok?"正常网络":"发生丢包"}>资源传输模拟</title>
  <segmented options={["正常传输","模拟丢包"]} bind:value={mode}/>
  <row gap={6}>
    {#each ["HTML","CSS","JS","阻塞"] as label,i}
      <box size={9} radius={2} background={["blue","green","orange","red"][i]}/><caption>{label}</caption>
    {/each}
  </row>
  {#each [["HTTP/1.1 · 顺序响应",[0,1,2]],["HTTP/2 · 多路复用，共用 TCP",[0,1,2,0,1,2,0,1,2]]] as r}
    <box border radius="lg" gap={8} padding={10}>
      <title size={14}>{r[0]}</title>
      <grid columns={r[1].length} gap={3}>
        {#each r[1] as v,i}<box background={!ok && i===1?"red":["blue","green","orange"][v]} radius={4} height={22}/>{/each}
      </grid>
      <caption>{ok?r[1].length===3?"前一个响应结束，再交付下一个响应":"不同请求的数据帧可以交错传输":"红色位置缺失，后续字节等待重传"}</caption>
    </box>
  {/each}
</card>''',
  ),
  (
    name: 'q1-handshake',
    crops: [('q1-http-chatgpt-6', 210, 753)],
    source: '''
{@state rtt=200}
<card gap={12}>
  <caption>首次建立 HTTPS 连接，假设使用 TLS 1.3，无重试。RTT 表示一次网络往返时间。</caption>
  <grid columns={3} gap={6}>
    <title size={14}>协议</title><caption textAlign="center">第 1 RTT</caption><caption textAlign="center">第 2 RTT</caption>
    {#each ["HTTP/1.1","HTTP/2"] as p}
      <title size={14}>{p}</title>
      <grid-item tone="gray">TCP 握手</grid-item>
      <grid-item tone="purple">TLS 握手</grid-item>
    {/each}
    <title size={14}>HTTP/3</title>
    <grid-item tone="green">QUIC + TLS</grid-item>
    <caption color="green" textAlign="center">可发请求</caption>
  </grid>
  <caption>符合条件的 HTTP/3 会话恢复可尝试 0-RTT，仅适用于可安全重放的请求。</caption>
  <divider/>
  <slider label="模拟网络 RTT" min={10} max={300} step={10} unit="ms" bind:value={rtt}/>
  <grid columns={3}>
    <metric label="HTTP/1.1" value={2*rtt} unit="ms"/>
    <metric label="HTTP/2" value={2*rtt} unit="ms"/>
    <metric label="HTTP/3" value={rtt} unit="ms" color="green"/>
  </grid>
  <caption>读数只估算能发出首个请求前的握手时间。</caption>
</card>''',
  ),
  (
    name: 'q1-scenes',
    crops: [('q1-http-chatgpt-8', 55, 415)],
    source: '''
<list connector="divider">
  <list-item icon="layers" tone="blue" title="HTTP/2　性能与兼容的平衡">
    <caption>现代网站、资源丰富的 Web 应用、微服务、高并发 API。</caption>
    <text>适合网络相对稳定、需要并发请求的场景。</text>
  </list-item>
  <list-item icon="phone" tone="green" title="HTTP/3　弱网与移动场景">
    <caption>移动端、短视频、CDN、频繁切换网络的设备。</caption>
    <text>在丢包或切换网络时可能更有优势，需要确认 UDP 连通性。</text>
  </list-item>
</list>''',
  ),
  (
    name: 'q1-summary',
    crops: [('q1-http-chatgpt-9', 269, 608)],
    source: '''
<card>
  <list connector="divider">
    <list-item label="HTTP/1.1" tone="gray" title="复用连接">不必每次请求都重新连接。</list-item>
    <list-item label="HTTP/2" tone="blue" title="复用数据流">一个连接同时处理多个请求。</list-item>
    <list-item label="HTTP/3" tone="green" title="独立传输流">减少不同请求因丢包产生的相互影响。</list-item>
  </list>
</card>''',
  ),
  (
    name: 'q2-ranking',
    crops: [('q2-grades-chatgpt-3', 140, 447)],
    source: '''
{@const scores=[["高数",72,88],["英语",80,85],["C++",65,90],["大学物理",70,78]]}
<card>
  <bar_chart ranked title="单科进步幅度排名" unit="分" series={scores.map(r=>({label:r[0],value:r[2]-r[1]}))}/>
</card>''',
  ),
  (
    name: 'q2-labels-1.4x',
    crops: [('q2-grades-chatgpt-3', 140, 447)],
    source: '''
{@const scores=[["C++",65,90],["高数",72,88],["大学物理",70,78],["英语",80,85]]}
<card padding={9.5}>
  <bar_chart title="单科进步幅度" unit="分" series={scores.map(r=>({label:r[0]+" "+r[1]+"→"+r[2],value:r[2]-r[1],color:"green"}))}/>
</card>''',
  ),
  (
    name: 'q2-review',
    crops: [('q2-grades-chatgpt-4', 139, 539)],
    source: '''
<list connector="divider">
  <list-item icon="trend-up" tone="blue" title="优势科目　高数">
    提升 {88-72} 分，离 90 分还差 {90-88} 分。下学期可重点训练解题效率、计算准确率和综合题。
  </list-item>
  <list-item icon="book" tone="gray" title="稳定科目　英语">
    目前达到 85 分，适合少量、多次、长期积累。
  </list-item>
  <list-item icon="target" tone="orange" title="重点突破　大学物理">
    提升了 {78-70} 分，仍是唯一低于 80 分的科目。下一阶段优先安排专项练习。
  </list-item>
</list>''',
  ),
  (
    name: 'q2-targets',
    crops: [('q2-grades-chatgpt-5', 40, 329)],
    source: '''
<card gap={12}>
  {#each [["高数",88,92],["英语",85,90],["C++",90,93],["大学物理",78,85]] as r}
    <progress label={r[0]} value={r[1]} target={r[2]} color="green"/>
  {/each}
  <divider/>
  <row justify="center"><caption color="green">● 当前成绩</caption><caption>浅色段为目标提升空间</caption></row>
</card>''',
  ),
  (
    name: 'q2-hours',
    crops: [('q2-grades-chatgpt-5', 462, 746)],
    source: '''
{@const plan=[{label:"大学物理",value:7,color:"orange"},{label:"高数",value:5,color:"blue"},{label:"C++",value:4,color:"green"},{label:"英语",value:4,color:"purple"}]}
<card><donut_chart percent center={plan.reduce((n,r)=>n+r.value,0)} centerLabel="每周自习" unit="h" series={plan}/></card>''',
  ),
  (
    name: 'q2-checklist',
    crops: [('q2-grades-chatgpt-6', 279, 759)],
    source: '''
{@const tasks=["完成大学物理专项训练","完成高数限时刷题","独立完成一次 C++ 编程练习","坚持英语每日积累","整理本周错题及知识盲区","进行一次自测并记录成绩","复盘本周表现，制定下周计划"]}
{@state done=tasks.map(x=>false)}
{@const n=done.filter(x=>x).length}
<card gap={6}>
  <title tag={Math.round(100*n/tasks.length)+"%"} tone="green">每周学习任务</title>
  <progress label="完成" value={n} max={tasks.length} color="green"/>
  {#each tasks as s,i}
    <checkbox label={s} value={done[i]} onChange={v=>done=done.map((x,j)=>j===i?v:x)}/>
  {/each}
  <divider/>
  <button variant="outline" onClick={()=>done=done.fill(false)}>重置打卡</button>
</card>''',
  ),
  (
    name: 'q3-route',
    crops: [('q3-url-chatgpt-1', 526, 735), ('q3-url-chatgpt-2', 40, 479)],
    source: '''
<card gap={8}>
  <box border padding={7} align="center">https://example.com</box>
  <list connector="arrow" marker="number" gap={1}>
    {#each [["网络连接","blue","解析 URL，检查缓存","识别协议、域名与路径"],["网络连接","blue","DNS 域名解析","域名 → IP 地址"],["网络连接","blue","建立连接","本例使用 TCP 与 TLS"],["资源传输","orange","发送 HTTP 请求","浏览器向服务器请求资源"],["资源传输","orange","服务器处理并响应","返回 HTML、状态码等"],["页面渲染","green","解析页面资源","HTML、CSS、JavaScript"],["页面渲染","green","构建渲染树、布局","计算元素的大小与位置"],["页面渲染","green","绘制与合成","将页面转换为屏幕像素"]] as r}
      <list-item group={r[0]} tone={r[1]} title={r[2]}>{r[3]}</list-item>
    {/each}
    <box tone="green" align="center"><callout inline tone="success" value="网页显示出来"/></box>
  </list>
  <caption>以首次访问、没有可直接使用的缓存为例。</caption>
</card>''',
  ),
  (
    name: 'q3-tcp',
    crops: [('q3-url-chatgpt-4', 88, 386)],
    source: '''
<card gap={6}>
  <sequence actors={["浏览器","服务器"]} messages={[[0,1,"SYN","blue","我想与你建立连接"],[1,0,"SYN + ACK","green","收到，我也准备好了"],[0,1,"ACK","blue","确认，开始通信"]]}/>
  <box tone="green" padding={7}><text color="green" textAlign="center" weight="bold">TCP 连接建立成功</text></box>
</card>''',
  ),
  (
    name: 'q3-request',
    crops: [('q3-url-chatgpt-5', 332, 571)],
    source: '''
<card gap={7}>
  <sequence actors={["浏览器","服务器"]} messages={[[0,1,"HTTP Request"]]}/>
  <box background="surface-secondary" radius="md" padding={10}>
    <text>GET /index HTTP/1.1</text>
    <text>Host: example.com</text>
    <text>Accept: text/html</text>
  </box>
</card>''',
  ),
  (
    name: 'q3-dns',
    crops: [('q3-url-chatgpt-3', 342, 632)],
    source: '''
<card gap={6}>
  <sequence actors={["浏览器","解析器","上游 DNS","服务器"]} messages={[[0,1,"查询域名"],[1,2,"逐级查询"],[2,1,"返回记录"],[1,0,"返回 IP"],[0,3,"连接服务器","green"]]}/>
  <caption>省略已命中缓存的情况。上游 DNS 查询合并示意。</caption>
</card>''',
  ),
  (
    name: 'q4-roadmap',
    crops: [
      ('q4-aihistory-chatgpt-1', 606, 755),
      ('q4-aihistory-chatgpt-2', 70, 364),
    ],
    source: '''
<card gap={10}>
  <list connector="arrow" marker="number" gap={2}>
    {#each [["1943—1970 年代初","理论奠基与符号主义","逻辑推理","blue"],["1970 年代—1990 年代初","专家系统与 AI 寒冬","知识驱动","orange"],["1990 年代—2011 年","统计机器学习","数据驱动","blue"],["2012—2016 年","深度学习革命","特征学习","blue"],["2017—2023 年","大模型与生成式 AI","内容生成","purple"],["2024 年至今","推理、多模态与智能体","任务执行","green"]] as r}
      <list-item label={r[0]} title={r[1]} tag={r[2]} tone={r[3]}/>
    {/each}
  </list>
  <caption>技术演进路线图。阶段划分为概括性归纳，时间并非严格分界。</caption>
</card>''',
  ),
  (
    name: 'q4-stages',
    crops: [('q4-aihistory-chatgpt-3', 108, 564)],
    source: '''
<list connector="divider">
  <list-item icon="network" tone="orange" label="1970 年代—1990 年代初" title="2. 专家系统与 AI 寒冬" gap={7}>
    <text>**核心思想**　将人类专家的知识转化为知识库和推理规则。</text>
    <text color="green" weight="semibold">代表成果</text>
    <text>• DENDRAL 辅助分析化学分子结构。</text>
    <text>• MYCIN 辅助判断细菌感染。</text>
    <text>• XCON 用于计算机系统自动配置。</text>
    <text color="red" weight="semibold">主要局限</text>
    <text>知识获取成本高、规则维护困难、跨领域应用能力弱。</text>
  </list-item>
</list>''',
  ),
  (
    name: 'q5-scale',
    crops: [('q5-kinetic-guga-6.2sol', 26, 437)],
    source: '''
{@state m=2}{@state v=2}
{@const e=m*v*v/2}
<card title="动能与质量、速率">
  <slider label="质量" unit="kg" min={1} max={4} bind:value={m}/>
  <slider label="速率" unit="m/s" min={0} max={4} bind:value={v}/>
  <metric label="当前动能" value={e} unit="J" color="green"/>
  <bar_chart title="与起始动能比较" unit="J" digits={2} series={[{label:"起始动能",value:4,color:"blue"},{label:"当前动能",value:e,color:"green"}]}/>
  <caption>同一帧以两者较大值为量程，观察相对大小。</caption>
  <button variant="outline" onClick={()=>(m=2,v=2)}>恢复起始值</button>
</card>''',
  ),
  (name: 'r1-http', crops: [('http', 0, 0)], source: first.http),
  (name: 'r1-chart', crops: [('05-chart', 0, 0)], source: first.chart),
];

const _width = 393.0;

Future<void> _png(ui.Image image, String file) async {
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$gallery/$file').writeAsBytesSync(bytes!.buffer.asUint8List());
}

Future<void> _pair(
  _Example example,
  Brightness mode,
  ui.Image right,
  Color paper,
) async {
  final regression = example.name.startsWith('r1-');
  final old = example.name.startsWith('q5-');
  final file = '${example.name}-${mode.name}.png';
  await _png(right, 'guga/$file');
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(2);
  const split = _width + 1;
  const header = 38.0;
  const total = split + _width;
  final slices = <ui.Image>[];
  final brush = Paint()..filterQuality = FilterQuality.medium;
  var y = header;
  // 左侧只取原图像素，跨屏时用分隔线标出两张截图的边界。
  for (final (id, top, bottom) in example.crops) {
    final path = regression
        ? 'build/v1-gallery/after/$id-${mode.name}.png'
        : '$refs/$id.${old ? "png" : "jpg"}';
    final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
    final source = (await codec.getNextFrame()).image;
    codec.dispose();
    slices.add(source);
    final rect = regression
        ? Offset.zero & Size(source.width.toDouble(), source.height.toDouble())
        : Rect.fromLTRB(
            old ? 864 : 0,
            top.toDouble(),
            old ? 1296 : source.width.toDouble(),
            bottom.toDouble(),
          );
    if (y > header) {
      canvas.drawRect(
        Rect.fromLTWH(0, y, _width, 6),
        Paint()..color = const Color(0xffe2e5ea),
      );
      y += 6;
    }
    final height = _width * rect.height / rect.width;
    canvas.drawImageRect(
      source,
      rect,
      Rect.fromLTWH(0, y, _width, height),
      brush,
    );
    y += height;
  }
  final height = math.max(y, header + right.height / 2).ceilToDouble();
  canvas.drawRect(
    Rect.fromLTWH(0, y, _width, height - y),
    Paint()..color = regression ? paper : Colors.white,
  );
  canvas.drawRect(
    Rect.fromLTWH(split, header, _width, height - header),
    Paint()..color = paper,
  );
  canvas.drawImageRect(
    right,
    Rect.fromLTWH(0, 0, right.width.toDouble(), right.height.toDouble()),
    Rect.fromLTWH(split, header, _width, right.height / 2),
    brush,
  );
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, total, header),
    Paint()..color = const Color(0xffedf0f4),
  );
  canvas.drawRect(
    Rect.fromLTWH(_width, 0, 1, height),
    Paint()..color = const Color(0xffc3c9d2),
  );
  void label(String text, double x) {
    final p = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontFamily: 'PreviewCJK',
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: Color(0xff343c48),
        ),
      ),
    )..layout();
    p.paint(canvas, Offset(x + 16, (header - p.height) / 2));
    p.dispose();
  }

  label(
    regression
        ? '咕嘎 · 第一轮 1e49d4c'
        : old
        ? '咕嘎 · 旧版实测'
        : 'ChatGPT · 原图节选',
    0,
  );
  label(
    '咕嘎 · 第二轮 ${mode == Brightness.light ? "浅色" : "深色"}     ${example.name}',
    split,
  );
  final picture = recorder.endRecording();
  final joined = await picture.toImage(
    (2 * total).round(),
    (2 * height).round(),
  );
  await _png(joined, file);
  joined.dispose();
  picture.dispose();
  for (final slice in slices) {
    slice.dispose();
  }
}

void main() {
  testWidgets('V1 第二轮 · 393 宽原图对照与回归', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(_width, 1800);
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.runAsync(loadFonts);
    Directory('$gallery/guga').createSync(recursive: true);
    for (final e in _cases) {
      final large = e.name == 'q2-labels-1.4x';
      t.platformDispatcher.textScaleFactorTestValue = large ? 1.4 : 1;
      final result = inspectGuga(e.source);
      expect(result.failed, isFalse, reason: '${e.name} ${result.summary}');
      expect(result.ignoredAttributes, isEmpty, reason: e.name);
      for (final mode in Brightness.values) {
        final log = GugaLangDiagnostics(checkBounds: true);
        final paper = mode == Brightness.light
            ? Colors.white
            : const Color(0xff14161a);
        final key = await mountPreview(
          t,
          e.source,
          log,
          brightness: mode,
          paper: paper,
        );
        await settlePreview(t);
        if (large) {
          final bars = find.byType(AnimatedFractionallySizedBox);
          expect(t.getSize(bars.first).width, closeTo(340, .1));
          for (final text in ['C++ 65→90', '高数 72→88', '大学物理 70→78']) {
            final label = t.renderObject<RenderParagraph>(find.text(text));
            expect(label.textScaler.scale(10), 14);
            expect(label.didExceedMaxLines, isFalse);
          }
        }
        expect(log.current, isNotNull, reason: e.name);
        expect(log.renderErrors, isEmpty, reason: e.name);
        expect(log.warnings, isEmpty, reason: e.name);
        expect(t.takeException(), isNull, reason: e.name);
        expect(find.text('图解暂时无法显示'), findsNothing);
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          expect(image.width, 786);
          await _pair(e, mode, image, paper);
          image.dispose();
        });
      }
    }
    final index = StringBuffer(
      '''<!doctype html><html lang="zh"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>咕嘎 V1 · 第二轮对照</title>
<style>
body{margin:24px auto;padding:0 12px;max-width:787px;font:15px/1.6 system-ui;color:#1c2330}
a{color:#2455a4}img{display:block;max-width:100%;margin:10px 0}pre{background:#f4f5f7;white-space:pre-wrap;overflow-wrap:anywhere;padding:12px}
section{margin:32px 0}summary{cursor:pointer}#dark:checked~section .light,#dark:not(:checked)~section .dark{display:none}
</style><h1>咕嘎 V1 · 第二轮对照</h1>
<p>每侧 393 逻辑像素，点图查看原尺寸。左侧保留网页原图裁片，灰线标记跨屏拼接。Q5 对照旧版实测，末两组对照第一轮同源截图。右侧为本次离屏渲染，q2-labels 以 340 宽绘制横条，字体放大到 1.4 倍。</p>''',
    );
    for (final e in _cases) {
      index.write('<a href="#${e.name}">${e.name}</a> &nbsp; ');
    }
    index.write(
      '<p></p><input type="checkbox" id="dark"> <label for="dark">切换到深色</label>',
    );
    for (final e in _cases) {
      index.write('<section id="${e.name}"><h2>${e.name}</h2>');
      for (final theme in ['light', 'dark']) {
        final path = '${e.name}-$theme.png';
        index.write(
          '<a class="$theme" href="$path"><img width="787" src="$path" alt="${e.name}"></a>',
        );
      }
      index.write(
        '<details><summary>查看 Guga Lang</summary><pre>${const HtmlEscape().convert(e.source.trim())}</pre></details></section>',
      );
    }
    File('$gallery/index.html').writeAsStringSync('$index</html>');
  });
}
