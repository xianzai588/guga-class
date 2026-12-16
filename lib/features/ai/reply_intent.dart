/// 只处理用户对输出格式的限制，不推断题型和出图需求。
abstract final class ReplyIntent {
  static bool requestsTextDrawing(String text) {
    final intent = RegExp(
      r'(?:用|要|给我|输出|生成|保留|画|返回|only|draw|show|use|give me|as)\s*(?:一[个幅张])?\s*(?:纯文本[图树]|字符[画图树]|ascii\b|mermaid\b)|^(?:字符画|ascii\b|mermaid\b)',
      caseSensitive: false,
    );
    return intent.hasMatch(text.trim()) &&
        !RegExp(
          r'(?:不要|别|不用|无需|不想|禁止|不需要|不许|no |without |not ).{0,10}(?:字符|ascii|mermaid|纯文本)',
          caseSensitive: false,
        ).hasMatch(text);
  }

  static bool requestsSvgSource(String text) =>
      RegExp(r'svg', caseSensitive: false).hasMatch(text) &&
      RegExp(
        r'源码|源代码|代码|源文件|标记文本|\b(?:source|code|markup)\b',
        caseSensitive: false,
      ).hasMatch(text) &&
      !RegExp(
        r'(?:不要|不用|无需|别|不想要|no |without ).{0,8}(?:源码|源代码|代码|source|code)',
        caseSensitive: false,
      ).hasMatch(text);

  static bool keepSvgCode(String text) =>
      requestsSvgSource(text) ||
      RegExp(
        r'(?:只|仅)(?:给我|给|要|输出|返回|写|提供|需)?\s*(?:源)?代码|code only',
        caseSensitive: false,
      ).hasMatch(text);

  static bool declined(String text) =>
      requestsSvgSource(text) ||
      requestsTextDrawing(text) ||
      RegExp(
        r'(?:不要|不用|无需|别|禁止|不需要|不想要|不必)(?:再|给我|做|使用|生成|展示|提供|用|画|任何|添加|显示|输出|的|来|\s)*(?:图|表格|可视化|交互|演示|动画|卡片|组件|UI)|(?:纯|仅|只)(?:要|需|用|给我|给|返回|提供|输出|看|写)?\s*(?:纯|python|java|c\+\+|js|dart)?\s*(?:文字|文本|代码|答案|公式|结论)|text only|code only|no (?:visuals?|charts?|diagrams?|interactive)|without (?:a |any )?(?:visuals?|charts?|diagrams?|interactive)',
        caseSensitive: false,
      ).hasMatch(text);
}
