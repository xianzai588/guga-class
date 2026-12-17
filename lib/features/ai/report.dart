import 'generative_ui/lang/reply_blocks.dart';
import 'reply_intent.dart';
import 'turn_shape.dart';

/// 本轮的写作要求。只影响表达与输出预留，不改变工具权限。
abstract final class ReportWriting {
  static const prompt = '''报告写法（仅本轮）
先在心里规划 5–7 个编号小节，按题选取和排序，不照搬目录。可选总览指标、分项变化、逐项诊断、目标设定、时间或资源分配、行动清单或打卡、总结。开篇一句话给出核心判断。
小节标题用「## 一、标题」并连续编号。每节先给结论，数据或结构允许时用一个独立的 guga 围栏呈现支撑结论的图，图后用 2–4 句解读依据、影响或取舍。别只列标题和一句话，别用图重复正文。对比多项时逐项给判断，覆盖全部对象，不能只评最好和最差。
建议写明频次、时长或检查方式。用户未提供的数值只可作示例，先写明假设，如「按四科等权估算」「以每周 20 小时为例」。学分、目标和可用时间都不能当作已知事实。最后一节简短总结最重要的下一步，不复述前文。''';

  static final _intent = RegExp(
    r'报告|复盘|梳理|(?<![核校针])对比(?!度)|发展历程|发展阶段|学习规划|评估|'
    r'分析(?:一下|下)?\s*我(?:的|这|本|上|下|最近)|'
    r'(?:做|写|给|来)(?:一?[个份次篇])?(?:可视化|学期|年度|学习|详细)?总结|'
    r'比较(?!喜欢|擅长|倾向|适合|推荐).{0,60}(?:差异|优缺点|异同|优劣|利弊|方案)|'
    r'\b(?:report|retrospective|comparison|timeline)\b',
    caseSensitive: false,
  );
  // 在既有简答、输出形式限制之外，尊重篇幅要求和对报告本身的否定。
  static final _limit = RegExp(
    r'(?:不[要用必需想许]?|无需|别|拒绝|禁止)(?:要|做|写|给我|生成|来|讲|说|回答|回复|任何|看|画|出|配|插|加|带|太|很|过|那么|这么|\s)*(?:长|图|报告|复盘|展开|详细|多字|那么多|这么多|太多)|'
    r'简单(?:地)?(?:对比|比较|分析|评估|总结|梳理|复盘)|简明|简略|短答|精简|短一?点|只[给说看需].{0,4}(?:结果|要点|结论)|'
    r'(?:只|仅)(?:需要|想要)(?:纯)?(?:文本|文字)|(?:不超过|限|控制在)\s*[一二三四五六七八九十百\d]+\s*[字句行]|[一二三四五六七八九十百\d]+\s*[字句]以?内|'
    r'\b(?:brief|concise|short|no long answer|(?:no|without) (?:any )?(?:images?|graphs?|figures?)|plain text)\b',
    caseSensitive: false,
  );
  // 查单个值、问词义和处理已有报告，不按多节写作处理。
  static final _other = RegExp(
    r'^(?:(?:请)?记住[，,:：]?\s*)?我(?:更|平时|一般|比较|通常|一直)?(?:喜欢|偏好|习惯|常用)[^，。；\n]+[。！!]?$|'
    r'发展阶段(?:分为|有|包括)(?:哪些|哪几[个种步]|几[个种步])(?:阶段)?[呢吗]?[？?。]?$|'
    r'(?:谢谢|感谢|多谢).{0,8}(?:报告|复盘|总结|评估)|'
    r'(?:翻译|润色|校对|修改|发送|提交|下载|打开).{0,10}报告|报告(?:天气|位置|日期)|生成报告的程序|'
    r'^(?:请问|请解释一下)?(?:什么是|何为)|(?:什么意思|是什么|怎么[读写拼]|怎么拼音|什么时候|几点|哪天|在哪[里儿]?|几[个页]字?|多少(?:分|页|字|天|个)?|对不对)[^，。；\n]{0,8}[？?。]?$|'
    r'(?:哪个|哪一个|谁|哪[边方项个种]|哪个数)(?:比较|更|最)?[大小高低多少快慢长短早晚]|'
    r'(?:对比|比较)(?:一下|下)?\s*(?:[a-z]|[\d.+-]+)\s*(?:和|与|及|、|,|，)\s*(?:[a-z]|[\d.+-]+)(?:的?大小)?[？?。]?$|'
    r'^(?:what (?:is|are)|who|when|where)\b',
    caseSensitive: false,
  );

  static bool requested(String input) {
    final text = input.trim();
    return _intent.hasMatch(text) &&
        !TurnShape.concise(text) &&
        !ReplyIntent.declined(text) &&
        !_limit.hasMatch(text) &&
        !_other.hasMatch(text);
  }

  static final _heading = RegExp(
    r'^[ \t]{0,3}(?<markdown>#{1,6}[ \t]*)?(?:\*\*)?'
    r'(?:第[一二三四五六七八九十\d]+(?:节|章|部分)|[（(][一二三四五六七八九十\d]+[）)]|'
    r'[一二三四五六七八九十\d]{1,3}(?:[、.．:：)）](?!\d)|(?<space>[ \t]+))|[①-⑩])[ \t]*(?<title>\S[^\r\n]*)'
    r'|^[ \t]{0,3}#{1,6}[ \t]+(?<unnumbered>\S[^\r\n]*)',
    multiLine: true,
  );
  static final _closing = RegExp(
    r'^(?:\*\*|__)?(?:总结|小结|结语|结论|收尾|下一步|行动起点|(?:今天|今日|今晚|本周|这周)先)',
  );

  /// 只看本次回答的结构。代码示例、协议和图解内部的标题不计入正文。
  static String? supplement(String text) {
    var cursor = 0, titled = 0, plain = 0, figures = 0;
    var lastTitle = '';
    void count(String prose) {
      for (final match in _heading.allMatches(prose)) {
        // 未编号的标题能说明最后一节是否收尾，但不计入编号小节数。
        if (match.namedGroup('unnumbered') case final title?) {
          lastTitle = title;
          continue;
        }
        if (match.namedGroup('markdown') != null) {
          titled++;
        } else if (titled == 0 && match.namedGroup('space') == null) {
          plain++;
        } else {
          continue;
        }
        lastTitle = match.namedGroup('title')!;
      }
    }

    for (final block in replyBlocks(text)) {
      count(text.substring(cursor, block.start));
      if (!block.raw &&
          !block.incomplete &&
          const {'guga', 'guga-card', 'guga_card'}.contains(block.language) &&
          block.source.trim().isNotEmpty) {
        figures++;
      }
      cursor = block.end;
    }
    count(text.substring(cursor));
    // 已有带编号的 Markdown 标题时，节内的普通有序列表不另算小节。
    final sections = titled == 0 ? plain : titled;
    if (sections >= 4 && figures >= 2) return null;
    final bridge = _closing.hasMatch(lastTitle)
        ? '上一节已收尾。承接其中的结论或行动，另开新分析小节说明如何落实或检验。最后给出新的简短收尾，用一句话点明下一步。'
        : '';
    return '接着上文补齐报告，当前有 $sections 个编号小节、$figures 个图解围栏。'
        '沿用已有编号，补充缺少的分析和可执行建议，用独立 guga 围栏展示有依据的比较、结构或行动。'
        '$bridge'
        '只输出新增内容，不重复已写段落，不重新写开头，不提续写过程。只用已有资料，不调用工具、不输出操作或记忆协议。';
  }
}
