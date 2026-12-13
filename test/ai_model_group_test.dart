import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/model_picker.dart';

void main() {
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
