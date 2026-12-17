import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/guga_lang.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/handbook.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/render_probe.dart';
import 'package:guga_schedule/features/ai/generative_ui/renderer.dart';
import 'package:guga_schedule/features/ai/generative_ui/teaching.dart';

const grouped = '''
{@state n=2}
<bar_chart unit="s" labels={["甲","乙"]} max={20}
  series={[{label:"旧",values:[5,10]},{label:"当前",values:[n*4,15]}]}/>
<button onClick={()=>n=4}>更新</button>''';
const doubleBar = '''
{@state n=5}
<progress label="得分" max={20} value={n*2} before={n}/>
<progress label="耗时" showMax={false} value={n} unit="秒"/>
<button onClick={()=>n=8}>更新</button>''';

Future<void> show(WidgetTester t, String source, {bool dark = false}) async {
  final log = GugaLangDiagnostics(checkBounds: true);
  await t.pumpWidget(
    MaterialApp(
      theme: dark ? ThemeData.dark() : ThemeData.light(),
      home: Scaffold(
        body: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: GugaLangView(source, diagnostics: log),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  expect(log.current, isNotNull);
  expect(log.warnings, isEmpty);
  expect(log.renderErrors, isEmpty);
  expect(find.text('图解暂时无法显示'), findsNothing);
  expect(t.takeException(), isNull);
}

void main() {
  testWidgets('图标目录、手册和实际绘制一致，覆盖所有旧名', (t) async {
    const required = '''
cpu message brain wrench globe calendar calculator file database plug search clock user users book code chart layers shield lock
check-circle alert-circle info x-circle arrow-right arrow-down trend-up trend-down lightbulb target flag star heart map image link settings zap cloud home
rotate-ccw refresh chevron-right chevron-left arrow-left play pause check plus minus circle square''';
    final names = gugaIconPaths.keys;
    expect(names, containsAll(required.split(RegExp(r'\s+'))));
    expect(gugaHandbook, contains(names.join(' ')));
    await show(
      t,
      '<grid columns={6}>${names.map((n) => '<icon name="$n"/>').join()}</grid>',
    );
    final icons = t
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<GugaIconPainter>();
    expect(icons.map((p) => p.name), orderedEquals(names));
  });

  testWidgets('旧色值可通过交付检查并完成渲染', (t) async {
    for (final source in [
      '<icon name="check" color="#123456"/>',
      '<card background="#ff0000">文字</card>',
      '<box background={"#fff"}>文字</box>',
      '<grid-item icon="cpu" background="rgba(1,2,3,0.1)"/>',
      '<progress value={1} before={0} color="#7bd"/>',
      '<metric value={1} color="lime"/>',
      '<text color="#faa">读数</text>',
      '<title color="red">标题</title>',
      '<button color="green">操作</button>',
      '<card border={{color:"#fc0"}}>说明</card>',
      '<callout inline tone="lime" value="否"/>',
      '<bar_chart labels={["a"]} series={[{label:"a",values:[1],color:"#abc"}]}/>',
      '<bar_chart series={[{label:"旧",value:1,color:"pink"}]}/>',
    ]) {
      final report = inspectGuga(source);
      expect(report.failed, isFalse, reason: '$source · ${report.summary}');
      await show(t, source);
      expect(find.text('组件数据不完整'), findsNothing);
    }
  });

  test('检查表达式结果，错误定位到属性或系列', () {
    for (final e in {
      '<icon name="not-an-icon"/>': '图标',
      '<grid-item icon="no-such-icon">A</grid-item>': '图标',
      '<grid-item title={false}/>': 'title',
      '<list-item current="true" label="v2"/>': 'current',
      '<list-item label="v2" tag={[]}/>': 'tag',
      '<list connector="arow"><list-item>甲</list-item></list>': 'connector',
      '<progress before={12} value={3} max={5}/>': 'before',
      '<progress before={2} value={4} max={0}/>': 'max',
      '<progress before={2} value={4} showMax="false"/>': 'showMax',
      '<bar_chart labels={["a"]} series={[]}/>': 'series',
      '<bar_chart labels={["a"]} digits={20} series={[{label:"甲",values:[2]}]}/>':
          'digits',
      '<bar_chart labels={["a"]} series={[{label:"a",values:[1,2]}]}/>':
          'values',
      '<bar_chart labels={["a"]} series={[{label:"a",values:[-1]}]}/>':
          'values',
      '<bar_chart max={1} labels={["a"]} series={[{label:"a",values:[2]}]}/>':
          'max',
    }.entries) {
      expect(
        inspectGuga(e.key).error?.message,
        contains(e.value),
        reason: e.key,
      );
    }
    final result = inspectGuga('''{@state x=0}<slider max={2} bind:value={x}/>
      <grid-item icon={x===2?"oops":"cpu"}>核对</grid-item>''');
    expect(result.stage, '运行抽样');
    expect(result.error?.message, contains('图标'));
  });

  test('新属性参与依赖与修订核对，手册不鼓励自绘色块', () {
    for (final src in [doubleBar, grouped]) {
      final report = inspectGuga(src);
      expect(report.failed, isFalse, reason: report.summary);
      expect(report.ignoredAttributes, isEmpty);
      expect(report.warnings, isEmpty);
    }
    final report = inspectGuga(
      '<progress label="值" value={7} before={5} max={8}/>',
    );
    expect(
      report.anchors.keys,
      containsAll([startsWith('before '), startsWith('max ')]),
    );
    expect(inspectGuga(grouped).anchors.keys, contains(startsWith('labels ')));
    expect(gugaHandbook, isNot(matches(RegExp(r'#[\da-fA-F]{3,8}\b'))));
    for (final name in [
      'before',
      'arrow',
      'divider',
      'check-circle',
      'brain',
      'inline',
      'values',
    ]) {
      expect(gugaHandbook, contains(name));
    }
  });

  testWidgets('双条同量程，读数和比例均跟随状态，单条可隐藏分母', (t) async {
    await show(t, doubleBar);
    List<LinearProgressIndicator> bars() => t
        .widgetList<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        )
        .toList();
    expect(find.text('5 → 10'), findsOneWidget);
    expect(find.text('5 秒'), findsOneWidget);
    expect(bars().map((b) => b.value), [.25, .5, .05]);
    expect(bars()[0].color, gugaSeriesColor('gray', dark: false));
    expect(bars()[1].color, gugaSeriesColor('blue', dark: false));
    await t.tap(find.text('更新'));
    await t.pumpAndSettle();
    expect(find.text('8 → 16'), findsOneWidget);
    expect(bars().map((b) => b.value), [.4, .8, .08]);
  });

  testWidgets('点按分组查读、换组、取消和联动，刻度与量程一致', (t) async {
    await show(t, grouped);
    List<double> heights(String token) {
      final color = gugaSeriesColor(token, dark: false);
      final bars = find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).shape == BoxShape.rectangle &&
            (w.decoration as BoxDecoration).color?.withValues(alpha: 1) ==
                color,
      );
      return bars
          .evaluate()
          .map((e) => (e.findRenderObject()! as RenderBox).size.height)
          .toList();
    }

    expect(heights('gray'), [44, 88]);
    expect(heights('blue'), [closeTo(70.4, .01), 132]);
    expect(find.text('20 s'), findsOneWidget);
    expect(find.text('8 s'), findsNothing);
    Future<void> tap(String label) async {
      await t.tap(find.text(label).first);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await tap('甲');
    expect(find.text('8 s'), findsOneWidget);
    expect(find.text('5 s'), findsNWidgets(2));
    expect(
      t.getTopRight(find.text('5 s').last).dx,
      closeTo(t.getTopRight(find.text('8 s')).dx, .01),
    );
    await tap('更新');
    expect(find.text('16 s'), findsOneWidget);
    expect(heights('blue').first, closeTo(140.8, .01));
    await tap('乙');
    expect(find.text('16 s'), findsNothing);
    expect(find.text('15 s'), findsNWidgets(2));
    await tap('乙');
    expect(find.text('15 s'), findsOneWidget);
  });

  testWidgets('多组长标签滑动后仍能点按，完整读数换行展示', (t) async {
    final label = '这是放不下的一段很长的说明文字' * 3;
    await show(t, '''
      <bar_chart labels={["甲","乙","丙","丁","戊","己","庚","辛"]}
          unit="秒" series={[{label:"$label",values:[1,2,3,4,5,6,7,8]}]}/>''');
    await t.drag(find.text('乙'), const Offset(-420, 0));
    await t.pumpAndSettle();
    await t.tap(find.text('辛'));
    await t.pumpAndSettle();
    expect(find.text(label), findsNWidgets(2));
    expect(find.text('8 秒'), findsNWidgets(2));
    expect(t.takeException(), isNull);
  });

  testWidgets('普通提示标题保持中性，显式状态沿用对应样式', (t) async {
    await show(t, '<callout title="核对" value="两次测量环境不同"/>');
    final title = find.text('核对');
    expect(
      t.widget<Text>(title).style!.color,
      Theme.of(t.element(title)).colorScheme.onSurface,
    );
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).color ==
                gugaTint('blue', dark: false),
      ),
      findsNothing,
    );
  });

  const panel = '''
    <card title="总览">
      <list connector="arrow">
        <text>输入</text><list-item>核实</list-item>
        <grid>
          <grid-item title="引擎" icon="cpu">说明</grid-item>
          <grid-item title="联网" icon="globe">这里有需要换行的长说明文字</grid-item>
        </grid>
      </list>
      <list connector="divider">
        <list-item title="检查" tag="程序负责">逐项核对</list-item>
        <list-item title="修订" label="4.1" current>最后一项</list-item>
      </list>
      <callout inline tone="success" value="正确"/>
      <callout inline tone="danger" value="结论错误"/>
    </card>''';
  for (final dark in [true, false]) {
    testWidgets('主题 $dark · 标题中性，状态与当前版本对比度达标', (t) async {
      await show(t, panel, dark: dark);
      final bg = gugaCellFill(dark).computeLuminance();
      Color ink(String s) {
        final label = find.text(s, skipOffstage: false);
        final text = t.widget<Text>(label);
        final c =
            text.style?.color ??
            DefaultTextStyle.of(t.element(label)).style.color!;
        final l = c.computeLuminance();
        expect(
          ((l > bg ? l : bg) + .05) / ((l > bg ? bg : l) + .05),
          greaterThanOrEqualTo(4.5),
          reason: s,
        );
        return c;
      }

      expect(ink('检查'), ink('引擎'));
      expect(ink('总览'), ink('引擎'));
      for (final label in ['说明', '程序负责', '逐项核对']) {
        ink(label);
      }
      expect(ink('4.1'), gugaTextColor('blue', dark: dark));
      expect(ink('正确'), gugaTextColor('green', dark: dark));
      expect(ink('结论错误'), gugaTextColor('red', dark: dark));
      expect(
        t.getTopLeft(find.text('程序负责')).dx,
        greaterThan(t.getTopLeft(find.text('检查')).dx),
      );
      expect(
        t.getTopLeft(find.text('4.1')).dx,
        lessThan(t.getTopLeft(find.text('修订')).dx),
      );
      expect(find.byType(Divider), findsOneWidget);
    });

    testWidgets('主题 $dark · 340 宽、长标签和放大字体通过正式离屏布局', (t) async {
      final long = '混合中文 English 内容需要换行' * 5;
      final probe = GugaRenderProbe(
        view: t.view,
        width: 340,
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        media: MediaQueryData.fromView(
          t.view,
        ).copyWith(textScaler: const TextScaler.linear(1.4)),
      );
      for (final src in [
        panel.replaceAll(RegExp('程序负责|4.1|核实|说明|检查|结论错误'), long),
        '<grid columns={4}>{#each [1,2,3,4] as n}<metric value={n} label="$long"/>{/each}</grid>',
        doubleBar.replaceFirst('得分', long).replaceFirst('秒', long),
        grouped.replaceAll(RegExp('甲|当前'), long),
        '<table columns={["优先级","工作","目标"]} rows={[["P0","$long","$long"]]}/>',
      ]) {
        final report = inspectGuga(src);
        expect(report.failed, isFalse, reason: '${report.summary}\n$src');
        expect(probe.check(src), isNull);
      }
      await t.pump();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('旧色块、横向图、编号与底色提示仍能回放', (t) async {
    await show(t, '''
      <box size={12} background="#1265aa"/>
      <icon name="check" color="#1265aa"/>
      <list marker="number"><list-item>旧项</list-item></list>
      <bar_chart series={[{label:"原数据",value:7,color:"#123456"}]}/>
      <callout title="传统提示" value="继续" tone="success"/>''');
    for (final s in ['1', '旧项', '原数据', '传统提示', '继续']) {
      expect(find.text(s), findsOneWidget);
    }
  });
}
