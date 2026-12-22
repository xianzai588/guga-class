import 'document.dart';

typedef LibrarySection = ({int start, int end, String search});

final _spaces = RegExp(r'(?<=[\u3400-\u9fff])\s+(?=[\u3400-\u9fff])');

/// 资料库文件的查找和阅读共用一份全文：各页或各行按顺序相接，
/// 任何一段文字都能换算回原来的页码、行号或工作表。
class LibraryText {
  LibraryText(this.document) {
    final buffer = StringBuffer();
    for (var i = 0; i < document.length; i++) {
      if (i > 0) buffer.write('\n');
      _starts.add(buffer.length);
      buffer.write(_plain(document[i]));
    }
    text = buffer.toString();
    _split();
  }

  final SelectedDocument document;
  final _starts = <int>[];
  late final String text;

  /// 查找和「查看内容」用的段落，一段不跨工作表。
  final sections = <LibrarySection>[];

  static const _target = 700, _limit = 1400;

  static String _plain(DocumentPart p) {
    final cells = p.cells;
    if (cells == null) return p.text;
    var n = cells.length;
    while (n > 0 && cells[n - 1].trim().isEmpty) {
      n--;
    }
    return cells.take(n).join(' | ');
  }

  int _end(int part) =>
      part + 1 < _starts.length ? _starts[part + 1] - 1 : text.length;

  void _add(int start, int end) {
    if (text.substring(start, end).trim().isEmpty) return;
    sections.add((
      start: start,
      end: end,
      // PDF 常在词中间换行，查找时把汉字之间的空白去掉。
      search: text.substring(start, end).toLowerCase().replaceAll(_spaces, ''),
    ));
  }

  void _split() {
    // 一页一段，便于标注页码。行、段落和表格行合并到合适的长度。
    final paged = document.unit == '页';
    var from = 0;
    for (var i = 0; i < document.length; i++) {
      final end = _end(i), start = _starts[from];
      final last = i + 1 == document.length;
      if (!last &&
          !paged &&
          end - start < _target &&
          document[i + 1].sheet == document[i].sheet) {
        continue;
      }
      var at = start;
      while (end - at > _limit) {
        var cut = text.lastIndexOf('\n', at + _limit);
        if (cut <= at + _target) cut = at + _limit;
        // 不切开代理对。
        if ((text.codeUnitAt(cut) & 0xfc00) == 0xdc00) cut--;
        _add(at, cut);
        at = cut;
      }
      _add(at, end);
      from = i + 1;
    }
  }

  int _part(int offset) {
    var low = 0, high = _starts.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (_starts[mid] <= offset) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }

  /// [start] 到 [end] 之间文字的位置，如「第 7 页」「成绩 第 3–20 行」。
  String location(int start, int end) {
    // 段首恰好是换行时，从下一部分算起。
    while (start < end - 1 && text.codeUnitAt(start) == 0x0a) {
      start++;
    }
    final first = document[_part(start)];
    final last = document[_part(end > start ? end - 1 : start)];
    final unit = switch (document.unit) {
      '表格行' || '记录' => '行',
      '段落' => '段',
      final other => other,
    };
    if (first.sheet != last.sheet) {
      return '${first.sheet} 第 ${first.source} $unit 至 '
          '${last.sheet} 第 ${last.source} $unit';
    }
    return [
      ?first.sheet,
      first.source == last.source
          ? '第 ${first.source} $unit'
          : '第 ${first.source}–${last.source} $unit',
    ].join(' ');
  }

  /// 表格片段脱离表头就看不懂，返回所在工作表的第一行。
  String? header(int offset) {
    final part = _part(offset);
    if (document[part].cells == null) return null;
    var first = part;
    while (first > 0 && document[first - 1].sheet == document[part].sheet) {
      first--;
    }
    if (first == part) return null;
    final row = _plain(document[first]);
    return row.length > 240 ? row.substring(0, 240) : row;
  }
}
