import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/ai_endpoint.dart';
import 'package:guga_schedule/features/ai/model_picker.dart';

void main() {
  test('Ultra 只对支持 max 的模型显示和发送，切换型号不沿用越界档位', () {
    AiEndpoint model(String id) =>
        (model: id, url: 'https://example.org', key: 'test', effort: 'max');
    for (final id in ['gpt-6.3-astra', 'vendor/GPT-6.1-Sol-2026-12-01']) {
      expect(effortOptions(model(id)), effortLabels.keys);
      expect(effortFields(model(id))['reasoning_effort'], 'max');
    }
    for (final (id, highest) in [
      ('gpt-5.4', 'xhigh'),
      ('gpt-5.1', 'high'),
      ('third-party/gpt-6.3-astra-mini', 'high'),
      ('unknown', 'high'),
      ('gpt-4o', null),
    ]) {
      expect(effortOptions(model(id)), isNot(contains('max')));
      expect(effortFields(model(id))['reasoning_effort'], highest);
    }
    final deepSeek = model('deepseek-ai/DeepSeek-V4-Flash');
    expect(effortOptions(deepSeek), ['low', 'high', 'max']);
    expect(effortFields(deepSeek), {
      'thinking': {'type': 'enabled'},
      'reasoning_effort': 'max',
    });
  });

  test('选模型：去掉非聊天模型，同系列只留最新', () {
    final g = groupModels([
      'deepseek-ai/DeepSeek-V3.2',
      'deepseek-ai/DeepSeek-V3.1-Terminus',
      'deepseek-ai/DeepSeek-V3',
      'deepseek-ai/DeepSeek-R1',
      'Qwen/Qwen3.5-35B-A3B',
      'Qwen/Qwen3.5-27B',
      'Qwen/Qwen3-VL-32B-Instruct',
      'BAAI/bge-m3',
      'FunAudioLLM/CosyVoice2-0.5B',
      'Kwai-Kolors/Kolors',
      'LoRA/Qwen/Qwen2.5-14B-Instruct',
    ], current: 'deepseek-ai/DeepSeek-V3.2');
    expect(g.latest, contains('deepseek-ai/DeepSeek-V3.2'));
    expect(g.rest, contains('deepseek-ai/DeepSeek-R1'));
    expect(g.latest.length, lessThanOrEqualTo(6));
    expect(g.latest, isNot(contains('deepseek-ai/DeepSeek-V3')));
    expect([...g.latest, ...g.rest], isNot(contains('BAAI/bge-m3')));
    expect([...g.latest, ...g.rest], isNot(contains('Kwai-Kolors/Kolors')));
    expect(g.latest.where((m) => m.startsWith('Qwen/')).length, 1);
    expect(g.latest, isNot(contains('Qwen/Qwen3-VL-32B-Instruct')));
  });
}
