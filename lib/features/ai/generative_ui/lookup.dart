import 'protocol.dart';

/// 可复用的有限整数序列查找。算法、数据、目标全部由图解作者指定。
/// 不识别自然语言题名，不提供默认数组或默认目标。
const lookupLimit = 999999;

int lookupIndexFrom(Map data) {
  if (!data.containsKey('indexFrom')) return 0;
  final value = data['indexFrom'];
  if (value is int && (value == 0 || value == 1)) return value;
  throw const GugaUiProtocolException('查找下标只能从 0 或 1 开始');
}

List<int> lookupValues(Object? input, Object? method) {
  if (input is! List ||
      input.isEmpty ||
      input.length > 16 ||
      input.any((v) => v is! int || v.abs() > lookupLimit) ||
      !const {'binary', 'linear'}.contains(method)) {
    throw const GugaUiProtocolException('查找需要 1 至 16 个整数和有效的查找方式');
  }
  final items = input.cast<int>();
  if (method == 'binary') {
    for (var i = 1; i < items.length; i++) {
      if (items[i] < items[i - 1]) {
        throw const GugaUiProtocolException('二分查找需要升序排列的数据');
      }
    }
  }
  return items;
}

class LookupFrame {
  const LookupFrame(this.left, this.right, this.current, this.hit, this.note);
  final int left, right, current;
  final bool hit;
  final String note;
  bool get empty => left > right;
}

List<LookupFrame> lookupTrace(
  List<int> items,
  int target, {
  required bool binary,
  int indexFrom = 0,
}) {
  final frames = <LookupFrame>[];
  var lo = 0, hi = items.length - 1;
  while (lo <= hi) {
    final i = binary ? (lo + hi) ~/ 2 : lo;
    final value = items[i];
    final hit = value == target;
    final goLeft = binary && value > target;
    final next = goLeft
        ? '右边界移到 ${i - 1 + indexFrom}'
        : binary
        ? '左边界移到 ${i + 1 + indexFrom}'
        : '继续向后找';
    final emptyNext = goLeft ? i == lo : i == hi;
    final why = hit
        ? '找到 $target，对应下标 ${i + indexFrom}。'
        : '$value ${value < target ? '小于' : '大于'} $target，${emptyNext ? '剩余候选位置全部排除' : next}。';
    frames.add(LookupFrame(lo, hi, i, hit, why));
    if (hit) return frames;
    if (goLeft) {
      hi = i - 1;
    } else {
      lo = i + 1;
    }
  }
  frames.add(LookupFrame(lo, hi, -1, false, '已没有候选位置。序列中找不到 $target。'));
  return frames;
}
