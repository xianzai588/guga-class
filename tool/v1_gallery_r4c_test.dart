import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/answer.dart';
import 'package:guga_schedule/features/ai/generative_ui/lang/lang_view.dart';
import 'package:guga_schedule/features/workspaces/workspace.dart'
    show UiLanguage;

import 'lang_capture.dart';

const _grades = [
  ('高数', 72, 88, '提升第二大。下学期重点检验能否把已有能力迁移到综合题和新题。'),
  ('英语', 80, 85, '起点是四科最高，增幅最小不等于表现差。适合维持练习频率，针对反复出现的失分加练。'),
  ('C++', 65, 90, '从四科最低升到最高。值得回看哪些练习真正帮你独立写对代码，并保留这些练习。'),
  ('大学物理', 70, 78, '确实有进步，但当前分数仍最低。优先检查是概念、建模还是计算失分，再决定怎么补。'),
];

String _table({required bool native, required bool split}) {
  final columns = split ? ['科目', '之前', '现在', '说明'] : ['科目', '成绩变化', '复盘判断'];
  final rows = [
    for (final (name, before, after, note) in _grades)
      [
        name,
        if (split) ...[
          before,
          after,
        ] else
          '$before → $after（+${after - before}）',
        note,
      ],
  ];
  if (native) {
    return '```guga\n<table columns={${jsonEncode(columns)}} rows={${jsonEncode(rows)}}/>\n```';
  }
  return [
    columns,
    ['---', '---:', if (split) '---:', '---'],
    ...rows,
  ].map((row) => '| ${row.join(' | ')} |').join('\n');
}

const _root = 'build/v1-gallery-r4c';
const _before = bool.fromEnvironment('BEFORE');

Future<void> _save(ui.Image image, String name) async {
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('$_root/$name.png');
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes!.buffer.asUint8List());
}

void main() {
  testWidgets('393 宽成绩表 · Markdown 与 Guga Lang', (t) async {
    await t.runAsync(loadFonts);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 3400);
    addTearDown(t.view.reset);

    for (final native in [false, true]) {
      for (final mode in Brightness.values) {
        final name = '${native ? 'guga' : 'markdown'}-${mode.name}';
        final key = GlobalKey();
        await t.pumpWidget(
          MaterialApp(
            theme: previewTheme(mode),
            home: Scaffold(
              body: SingleChildScrollView(
                child: RepaintBoundary(
                  key: key,
                  child: Material(
                    color: mode == Brightness.dark
                        ? const Color(0xff121419)
                        : Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 20,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${_before ? "修改前" : "修改后"}  ·  ${native ? "Guga Lang" : "Markdown"}',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          for (final split in [false, true]) ...[
                            SizedBox(height: split ? 25 : 14),
                            Answer(
                              _table(native: native, split: split),
                              uiLanguage: UiLanguage.v2,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await settlePreview(t);
        expect(t.takeException(), isNull);
        expect(find.byType(GugaLangView), findsNWidgets(native ? 2 : 0));
        expect(find.byType(Table), findsNWidgets(2));
        for (final table in t.renderObjectList<RenderTable>(
          find.byType(Table),
        )) {
          if (!_before) {
            expect(table.size.width, 357);
            for (var i = 0; i < table.rows; i++) {
              final cells = table.row(i).toList();
              final y = cells.first.localToGlobal(Offset.zero).dy;
              for (final cell in cells) {
                expect(cell.localToGlobal(Offset.zero).dy, y);
                if (cell != cells.last) {
                  expect(
                    cell.size.width,
                    greaterThanOrEqualTo(
                      cell.getMaxIntrinsicWidth(double.infinity),
                    ),
                  );
                }
              }
            }
          }
          final columns = [
            for (var i = 0; i < table.columns; i++)
              table.column(i).first.size.width.toStringAsFixed(1),
          ];
          final top = [
            for (final cell in table.row(1))
              cell.localToGlobal(Offset.zero).dy.toStringAsFixed(1),
          ];
          debugPrint('$name  列宽 $columns  首行顶部 $top');
        }
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await boundary.toImage();
          expect(image.width, 393);
          await _save(image, 'frames/$name-${_before ? "before" : "after"}');
          final old = File('$_root/frames/$name-before.png');
          if (!_before && await old.exists()) {
            final codec = await ui.instantiateImageCodec(
              await old.readAsBytes(),
            );
            final first = (await codec.getNextFrame()).image;
            final recorder = ui.PictureRecorder();
            Canvas(recorder)
              ..drawImage(first, Offset.zero, Paint())
              ..drawImage(image, Offset(0, first.height.toDouble()), Paint());
            final picture = recorder.endRecording();
            final pair = await picture.toImage(
              image.width,
              first.height + image.height,
            );
            await _save(pair, name);
            pair.dispose();
            picture.dispose();
            first.dispose();
            codec.dispose();
          }
          image.dispose();
        });
      }
    }
  });
}
