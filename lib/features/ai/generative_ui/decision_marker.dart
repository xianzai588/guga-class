const String gugaUiDecisionMarker = '[[GUGA_UI_CANDIDATE]]';
String stripGugaUiDecisionMarker(String text, {bool streaming = false}) {
  final clean = text.replaceAll(gugaUiDecisionMarker, '').trimRight();
  // 流中隐藏逐字到达的前缀。中断保存时只剥离可辨认的协议残片，保留普通方括号。
  final index = clean.lastIndexOf('[');
  if (index < 0) return clean;
  final start = index > 0 && clean[index - 1] == '[' ? index - 1 : index;
  final tail = clean.substring(start);
  if ((streaming || tail.startsWith('[[GUGA_')) &&
      gugaUiDecisionMarker.startsWith(tail)) {
    return clean.substring(0, start).trimRight();
  }
  return clean;
}
