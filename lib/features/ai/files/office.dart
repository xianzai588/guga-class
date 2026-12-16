part of 'document.dart';

extension on XmlStartElementEvent {
  String? attr(String key) =>
      attributes.where((a) => a.localName == key).firstOrNull?.value;
}

/// Reads only the explicitly supported parts. No ZIP entry is ever extracted
/// to disk, and relationship targets cannot become URLs or filesystem paths.
class _Office {
  _Office(Uint8List bytes) {
    final headers = ZipDirectory().headers(
      InputMemoryStream(bytes),
      verify: true,
    );
    for (final h in headers) {
      final path = h.filename;
      if (_entries.length >= 1024 ||
          _entries.containsKey(path) ||
          path.contains(r'\') ||
          path.startsWith('/') ||
          path.split('/').contains('..') ||
          path.contains(':') ||
          h.generalPurposeBitFlag.isOdd ||
          (h.externalFileAttributes >> 16) & 0xf000 == 0xa000) {
        throw const DocumentException('文档结构不受支持');
      }
      _entries[path] = h;
    }
  }
  final _entries = <String, ZipFileHeader>{};
  int _remaining = 12 * 1024 * 1024;

  Iterable<XmlEvent> _read(String path) sync* {
    final file = _entries[path]?.file;
    if (file == null ||
        file.filename != path ||
        file.flags.isOdd ||
        file.unsupportedMethod != null ||
        !const {
          CompressionType.deflate,
          CompressionType.none,
        }.contains(file.compressionMethod) ||
        file.uncompressedSize <= 0 ||
        file.uncompressedSize > _remaining) {
      throw const DocumentException('文档结构不支持或解压内容超过限制');
    }
    _remaining -= file.uncompressedSize;
    file.verify = file.throwOnError = true;
    final xml = utf8.decode(file.getStream().toUint8List());
    if (xml.contains('<!DOCTYPE') || xml.contains('<!ENTITY')) {
      throw const DocumentException('不读取含外部实体声明的文档');
    }
    var depth = 0;
    for (final e in parseEvents(
      xml,
      validateDocument: true,
      validateNesting: true,
    )) {
      if (e is XmlStartElementEvent && ++depth > 64) {
        throw const DocumentException('文档嵌套过深');
      }
      if (e is XmlEndElementEvent) depth--;
      yield e is XmlCDATAEvent ? XmlTextEvent(e.value) : e;
      if (e is XmlStartElementEvent && e.isSelfClosing) {
        depth--;
        yield XmlEndElementEvent(e.name);
      }
    }
  }

  SelectedDocument word() {
    final result = SelectedDocument._('段落');
    final paragraph = StringBuffer();
    var inText = false, index = 0;
    for (final e in _read('word/document.xml')) {
      if (e is XmlStartElementEvent) {
        switch (e.localName) {
          case 't':
            inText = true;
          case 'tab':
            paragraph.write('\t');
          case 'br' || 'cr':
            paragraph.writeln();
        }
      } else if (e is XmlTextEvent && inText) {
        paragraph.write(e.value);
      } else if (e is XmlEndElementEvent) {
        if (e.localName == 't') inText = false;
        if (e.localName == 'p') {
          index++;
          if (paragraph.isNotEmpty) result._add(index, paragraph.toString());
          paragraph.clear();
        }
      }
    }
    return result;
  }

  List<String> _strings() {
    const path = 'xl/sharedStrings.xml';
    if (!_entries.containsKey(path)) return const [];
    final result = <String>[];
    var inText = false;
    final text = StringBuffer();
    for (final e in _read(path)) {
      if (e is XmlStartElementEvent && e.localName == 't') inText = true;
      if (e is XmlTextEvent && inText) text.write(e.value);
      if (e is XmlEndElementEvent) {
        if (e.localName == 't') inText = false;
        if (e.localName == 'si') {
          if (result.length >= 200000) throw const DocumentException('共享文本过多');
          result.add(text.toString());
          text.clear();
        }
      }
    }
    return result;
  }

  SelectedDocument spreadsheet() {
    final result = SelectedDocument._('表格行');
    final refs = <String, String>{};
    for (final e in _read(
      'xl/_rels/workbook.xml.rels',
    ).whereType<XmlStartElementEvent>()) {
      if (e.localName != 'Relationship' || e.attr('TargetMode') == 'External') {
        continue;
      }
      final path = e.attr('Target') ?? '';
      if (RegExp(r'^(?:/xl/)?worksheets/[\w.-]+\.xml$').hasMatch(path)) {
        refs[e.attr('Id')!] = path.startsWith('/')
            ? path.substring(1)
            : 'xl/$path';
      }
    }
    final shared = _strings();
    var sheets = 0;
    for (final e in _read(
      'xl/workbook.xml',
    ).whereType<XmlStartElementEvent>()) {
      if (e.localName != 'sheet' ||
          (e.attr('state') ?? 'visible') != 'visible') {
        continue;
      }
      final name = e.attr('name')!;
      final path = refs[e.attr('id')];
      if (++sheets > 32 || name.length > 64 || path == null) {
        throw const DocumentException('仅支持 32 张以内的常规工作表');
      }
      _sheet(path, name, shared, result);
    }
    return result;
  }

  static int _column(String reference) {
    if (!RegExp(r'^[A-Z]{1,3}[1-9]\d{0,6}$').hasMatch(reference)) {
      throw const DocumentException('工作表单元格位置有误');
    }
    var column = 0;
    for (final ch in reference.codeUnits) {
      if (ch < 65) break;
      column = 26 * column + ch - 64;
    }
    return column;
  }

  void _sheet(
    String path,
    String sheet,
    List<String> shared,
    SelectedDocument result,
  ) {
    final hidden = <int>{};
    final buffer = StringBuffer();
    var row = <String>[];
    var index = 0, column = 0, rowSize = 0;
    var inCell = false, reading = false, visible = false;
    String? type;
    for (final e in _read(path)) {
      if (e is XmlStartElementEvent) {
        switch (e.localName) {
          case 'col':
            if (const {'1', 'true'}.contains(e.attr('hidden'))) {
              final min = int.parse(e.attr('min')!),
                  max = int.parse(e.attr('max')!);
              if (min < 1 || max < min) throw const FormatException();
              for (var i = min; i <= max && i <= _maxColumns; i++) {
                hidden.add(i);
              }
            }
          case 'row':
            index = int.tryParse(e.attr('r') ?? '') ?? index + 1;
            row = [];
            rowSize = 0;
            visible = !const {'1', 'true'}.contains(e.attr('hidden'));
          case 'c' when visible:
            final ref = e.attr('r');
            column = ref == null ? row.length + 1 : _column(ref);
            if (column > _maxColumns || column <= row.length) {
              throw const DocumentException('列号异常或超过 1024 列');
            }
            type = e.attr('t');
            inCell = true;
            buffer.clear();
          case 'v' || 't':
            reading = inCell;
        }
      } else if (e is XmlTextEvent && reading) {
        buffer.write(e.value);
      } else if (e is XmlEndElementEvent) {
        switch (e.localName) {
          case 'v' || 't':
            reading = false;
          case 'c' when inCell:
            inCell = false;
            while (row.length + 1 < column) {
              row.add('');
            }
            var value = hidden.contains(column) ? '' : buffer.toString();
            if (type == 's' && value.isNotEmpty) {
              value = shared[int.parse(value)];
            }
            if ((rowSize += value.length) > _maxChars) {
              throw const DocumentException('单行数据过长');
            }
            row.add(value);
          case 'row' when visible:
            if (row.isNotEmpty) result._addRow(index, row, sheet: sheet);
            visible = false;
        }
      }
    }
  }
}
