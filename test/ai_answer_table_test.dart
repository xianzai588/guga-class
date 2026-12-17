import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart'
    show UiLanguage;

Future<RenderTable> _show(
  WidgetTester t,
  String text, {
  double width = 393,
  bool streaming = false,
  double scale = 1,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: width,
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Answer(
              text,
              uiLanguage: UiLanguage.v2,
              streaming: streaming,
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
  return t.renderObject<RenderTable>(find.byType(Table));
}

const _grades = '''
| 科目 | 成绩变化 | 复盘判断 |
| --- | ---: | --- |
| 高数 | 72 → 88（+16） | 提升第二大。下学期重点检验能否把已有能力迁移到综合题和新题。 |
| 大学物理 | 70 → 78（+8） | 确实有进步，但当前分数仍最低。优先检查是概念、建模还是计算失分，再决定怎么补。 |
''';

void main() {
  testWidgets('Markdown 成绩变化不折行，科目按最长单元格收窄，判断占剩余宽度', (t) async {
    // 测试字体 Ahem 的数字与空格都占一个汉字宽。
    final table = await _show(t, _grades, scale: .8);
    final row = table.row(1).toList();
    expect(
      row[1].size.height,
      row[0].size.height,
      reason: '72 → 88（+16）应与高数一样只占一行',
    );
    final longest = table.column(0).last;
    expect(
      row[0].size.width,
      closeTo(longest.getMaxIntrinsicWidth(double.infinity), 1),
    );
    expect(row[2].size.width, greaterThan(393 / 3));
    expect(table.size.width, closeTo(393, .01));
  });

  testWidgets('Markdown 的右对齐和居中标记也按左上对齐，流式与回放相同', (t) async {
    for (final streaming in [false, true]) {
      final grades = _grades.replaceFirst('--- |', ':---: |');
      final table = await _show(
        t,
        streaming ? '分科对比\n\n$grades' : grades,
        streaming: streaming,
      );
      final row = table.row(1).toList();
      for (final cell in row) {
        expect(
          cell.localToGlobal(Offset.zero).dy,
          row[0].localToGlobal(Offset.zero).dy,
        );
      }
      for (final label in ['科目', '成绩变化', '70 → 78（+8）']) {
        final text = find.text(label, findRichText: true).first;
        final col = label == '科目' ? 0 : 1;
        expect(
          t.getTopLeft(text).dx,
          closeTo(row[col].localToGlobal(Offset.zero).dx + 6, .1),
        );
      }
    }
  });

  testWidgets('图解四列混排的科目和数值不折行，说明占一半以上', (t) async {
    final table = await _show(t, '''
```guga
<table columns={["科目","之前","现在","说明"]} rows={[
  ["高数",72,88,"提升第二大。下学期重点检验能否把已有能力迁移到综合题和新题。"],
  ["大学物理",70,78,"确实有进步，但当前分数仍最低。优先检查是概念、建模还是计算失分，再决定怎么补。"]
]}/>
```
''', width: 357);
    final row = table.row(2).toList();
    expect(row[0].size.height, row[1].size.height, reason: '大学物理与分数应同为单行');
    expect(row[3].size.width, greaterThan(357 / 2));
    for (final cell in row) {
      expect(
        cell.localToGlobal(Offset.zero).dy,
        row[0].localToGlobal(Offset.zero).dy,
      );
    }
  });

  testWidgets('多个长文字列按内容比例使用余宽，差异大时仍能在屏内读完', (t) async {
    for (final ratio in [2, 4]) {
      final table = await _show(t, '''
| 科目 | 分析 | 建议 |
| --- | --- | --- |
| 物理 | ${'检验概念和建模步骤' * 3} | ${'先订正再独立回做题' * 3 * ratio} |
''');
      final row = table.row(1).toList();
      expect(table.size.width, closeTo(393, .01));
      expect(
        row[2].size.width / row[1].size.width,
        closeTo(ratio.toDouble(), .2),
      );
    }
  });

  testWidgets('五列宽表和短列总宽超出视口时，可以横滑到最右列', (t) async {
    for (final source in [
      '''
| 科目 | 前 | 后 | 变化 | 说明 |
| --- | --- | --- | --- | --- |
| 物理 | 70 | 78 | +8 | 优先检查是概念、建模还是计算失分，再决定怎么补。 |
''',
      '''
| 课程 | 进展 | 诊断 | 下一步 |
| --- | --- | --- | --- |
| 高数 | ${'综合题迁移' * 16} | ${'分步检查' * 18} | ${'独立回做' * 16} |
''',
      '''
```guga
<table columns={["科目","成绩变化","提升目标","说明"]} rows={[["大学物理","70 → 78（+8）","78 → 92（+14）","先检查概念和建模，再决定怎么补。"]]}/>
```
''',
      '''
```guga
<table columns={["科目","之前","现在","变化","说明"]} rows={[["物理",70,78,"+8","优先检查是概念、建模还是计算失分，再决定怎么补。"]]}/>
```
''',
    ]) {
      // 各表从自己的起点开始，避免复用上一张表已滑到底的 ScrollPosition。
      await t.pumpWidget(const SizedBox.shrink());
      final table = await _show(t, source);
      expect(table.size.width, greaterThan(393), reason: source);
      final end = table.row(1).last;
      double right() => end.localToGlobal(end.size.topRight(Offset.zero)).dx;
      expect(right(), greaterThan(393));
      await t.dragFrom(const Offset(280, 40), const Offset(-600, 0));
      await t.pumpAndSettle();
      expect(right(), closeTo(393, .1));
    }
  });

  testWidgets('试行频次能完整显示，放大后只允许超过半宽的内容折行', (t) async {
    for (final scale in [.75, 1.4]) {
      final table = await _show(
        t,
        '''
| 方向 | 试行频次 | 怎么检查 |
| --- | --- | --- |
| 物理 | 每周 2 次 × 45 分钟 | 一次订正归因，一次独立做同类新题。 |
''',
        width: 340,
        scale: scale,
      );
      final row = table.row(1).toList();
      expect(table.size.width, closeTo(340, .01));
      if (scale < 1) {
        expect(row[1].size.height, row[0].size.height);
        expect(
          row[1].size.width,
          closeTo(row[1].getMaxIntrinsicWidth(double.infinity), 1),
        );
      } else {
        expect(row[1].size.height, greaterThan(row[0].size.height));
      }
    }
  });
}
