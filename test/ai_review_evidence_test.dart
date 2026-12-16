import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/generative_ui/replay_decoder.dart';
import 'package:guga_schedule/features/ai/generative_ui/replay_validation.dart';

void main() {
  test('语法修订不能携带题面或文档中的敏感片段', () async {
    for (final field in [
      'Bearer protected-value',
      'contact@example.org',
      '学号 12345678',
      'https://private.example.org/a',
    ]) {
      for (final inside in [true, false]) {
        final input = wrapReplay(
          jsonEncode({'kind': 'start', 'broken': inside ? field : 'unknown'}),
        );
        final result = ReplayDecoder(
          question: inside ? '绘制关系' : '绘制关系 $field',
        ).present(input, streaming: false);
        expect(result, uiFallback);
      }
    }
  });
}
