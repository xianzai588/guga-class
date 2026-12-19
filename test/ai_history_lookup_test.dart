import 'package:flutter_test/flutter_test.dart';
import 'package:guga_schedule/features/ai/history_lookup.dart';
import 'package:guga_schedule/features/ai/session.dart';

const _origin = 'https://example.org';

void main() {
  late ChatSession s;
  setUp(() => s = ChatSession('term'));

  void pair(String user, String answer, {String? language}) {
    s.record('user', user)
      ..['historyOrigin'] = _origin
      ..['reviewOrigin'] = _origin;
    final a = s.record('assistant', answer);
    if (language != null) a['uiLanguage'] = language;
  }

  Data ask(String question, String basis, {bool figure = false}) {
    s.record('user', question);
    return lookupHistory(s, basis, sceneStart: 0, figure: figure);
  }

  String chart(String title, String curve) =>
      '```guga\n<card title="$title"><plot x={[0,2]} y={[0,4]} '
      'curves={[x=>$curve]}/></card>\n```';

  group('多词项回查', () {
    test('当轮带指代修饰时，按区分性词项找到唯一问答', () {
      pair('帮我排一下每周健身，周一三五练腿和背', '周一深蹲，周三硬拉，周五划船。');
      pair('解释一下汇率是怎么决定的', '汇率主要由供求关系决定。');
      final data = ask('上回你列的那个健身安排，周三练什么？', '那个健身安排');
      expect(data['priorUserStatements'], ['帮我排一下每周健身，周一三五练腿和背']);
      expect((data['assistantSegments'] as List).join(), contains('周三硬拉'));
    });

    test('换说法时，助手正文里的词项也能定位', () {
      pair('下个月去青岛玩四天，帮我算算钱', '费用汇总如下：住宿 1200 元，交通 600 元，预算合计 2400 元。');
      pair('讲讲光的折射', '光从一种介质进入另一种介质时传播方向改变。');
      final data = ask('之前的预算表总共多少？', '之前的预算表');
      expect((data['assistantSegments'] as List).join(), contains('2400'));
    });

    test('两个相近候选只给目录，不读正文', () {
      pair('给我一个去杭州两天的旅行方案', '杭州两天方案，预算约 900 元。');
      pair('再给我一个去苏州两天的旅行方案', '苏州两天方案，预算约 800 元。');
      pair('讲讲惯性', '惯性是物体保持运动状态的性质。');
      final data = ask('那个旅行方案预算多少？', '那个旅行方案');
      expect(data['status'], '多项匹配，请用户明确目标');
      expect(data['candidates'].map((c) => c['label']), [
        '再给我一个去苏州两天的旅行方案',
        '给我一个去杭州两天的旅行方案',
      ]);
      expect(data.toString(), isNot(contains('900')));
      expect(data.toString(), isNot(contains('800')));
    });

    test('全无相关词项时返回未找到', () {
      pair('解释一下光合作用', '光合作用把光能转化为化学能。');
      pair('什么是区块链', '区块链是分布式账本。');
      expect(ask('你之前推荐的那家面馆叫什么？', '那家面馆')['status'], '未找到');
    });

    test('只命中一个两字片段时标为弱匹配', () {
      pair('那家店几点关门？', '一般晚上十点关门。');
      pair('解释一下光合作用', '光合作用把光能转化为化学能。');
      final data = ask('你推荐的那家面馆叫什么？', '那家面馆');
      expect(data['match'], contains('弱匹配'));
    });

    test('命中多个区分词项时不标弱匹配', () {
      pair('帮我做个每周健身安排', '周一深蹲，周三硬拉，周五划船。');
      pair('解释一下汇率是怎么决定的', '汇率主要由供求关系决定。');
      expect(ask('那个健身安排呢？', '那个健身安排'), isNot(contains('match')));
    });

    test('助手正文含凭据或复述私密输入时整组不回查', () {
      const key = 'sk-test-CANARY-9xq2';
      pair('帮我检查一下接口配置', '你的配置里密钥是 $key，地址正确。');
      s.record('user', '我的身份证号是 CANARY-PRIVATE-77')['hasImages'] = true;
      s.record('assistant', '收到');
      pair('再核对一下我的证件', '你提供的号码 CANARY-PRIVATE-77 格式正确。');
      s.record('user', '之前的接口配置检查结果是什么？');
      final config = lookupHistory(
        s,
        '接口配置',
        sceneStart: 0,
        credentials: {key},
      );
      expect(config.toString(), isNot(contains(key)));
      expect(config['status'], '未找到');
      s.record('user', '之前核对证件的结果？');
      final id = lookupHistory(s, '核对证件', sceneStart: 0);
      expect(id.toString(), isNot(contains('CANARY-PRIVATE-77')));
      expect(id['status'], '未找到');
    });
  });

  group('图解原件', () {
    test('按内容称呼不命中时，范围内唯一图解兜底返回原件', () {
      pair('画 y = x^2 在 0 到 2 的图', chart('二次函数', 'x*x'), language: 'v2');
      pair('新话题：DNA 是什么', 'DNA 是遗传物质。');
      final data = ask('把之前那张抛物线图改成红色', '那张抛物线图', figure: true);
      expect(data['source'], contains('x=>x*x'));
      expect(data['match'], contains('弱匹配'));
    });

    test('有两张图解时不兜底，只给目录', () {
      pair('画 y = x^2 的图', chart('二次函数', 'x*x'), language: 'v2');
      pair('画 y = x^3 的图', chart('三次函数', 'x*x*x'), language: 'v2');
      final data = ask('把之前那张抛物线图改成红色', '那张抛物线图', figure: true);
      expect(data, isNot(contains('source')));
      expect(data['status'], isNot('未找到'));
      expect(data['candidates'], hasLength(2));
    });
  });

  group('rankLookup', () {
    test('区分词项拉开两倍分差且证据扎实才唯一', () {
      final r = rankLookup(['方案 杭州 西湖', '方案 苏州', '方案 惯性'], ['方案', '杭州', '西湖']);
      expect(r.order.first, 0);
      expect(r.unique, isTrue);
      expect(r.weak, isFalse);
    });

    test('只有一个两字区分片段、其他候选也沾边时只给目录', () {
      final r = rankLookup(['方案 杭州', '方案 苏州'], ['方案', '杭州']);
      expect(r.unique, isFalse);
    });

    test('只有一个候选沾边时唯一但标弱', () {
      final r = rankLookup(['那家店几点关门', '光合作用'], ['那家', '家面', '面馆']);
      expect(r.unique, isTrue);
      expect(r.weak, isTrue);
    });

    test('原话整串只出现在一个候选里时直接唯一', () {
      final r = rankLookup(
        ['练习记录 第二次', '练习记录 可见'],
        ['练习', '记录', '可见'],
        key: '练习记录 可见',
      );
      expect(r.order, [1]);
      expect(r.unique, isTrue);
      expect(r.weak, isFalse);
    });

    test('共有主题词下偶然的指代片段不足以判唯一', () {
      final r = rankLookup(
        ['旅行方案 成都 那个', '旅行方案 西安'],
        ['旅行', '方案', '旅行方案', '那个'],
      );
      expect(r.unique, isFalse);
    });

    test('只有共同词项时全部候选进入目录', () {
      final r = rankLookup(['方案 一', '方案 二'], ['方案']);
      expect(r.order, [0, 1]);
      expect(r.unique, isFalse);
    });

    test('最高分不到第二名两倍时不算唯一', () {
      final r = rankLookup(['甲乙 丙丁', '甲乙 戊己', '庚辛'], ['甲乙', '丙丁', '戊己']);
      expect(r.unique, isFalse);
    });

    test('按日期查找时范围内候选同等对待', () {
      expect(rankLookup(['一'], null).unique, isTrue);
      expect(rankLookup(['一', '二'], null).unique, isFalse);
    });
  });
}
