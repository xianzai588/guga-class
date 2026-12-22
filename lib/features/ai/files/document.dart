import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:csv/csv.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:pdf_graphics/pdf_graphics.dart' show PdfTextExtractor;
import 'package:xml/xml_events.dart';

part 'office.dart';

const maxDocumentBytes = 8 * 1024 * 1024;
const _maxChars = 2 * 1024 * 1024;
const _maxParts = 50000;
const _maxColumns = 1024;

const textFormats = {
  'md',
  'markdown',
  'txt',
  'csv',
  'tsv',
  'ics',
  'json',
  'jsonl',
  'html',
  'css',
  'xml',
  'yaml',
  'yml',
  'sql',
  'dart',
  'py',
  'js',
  'ts',
  'jsx',
  'tsx',
  'java',
  'c',
  'h',
  'cpp',
  'hpp',
  'cc',
  'cs',
  'kt',
  'go',
  'rs',
  'swift',
  'rb',
  'sh',
  'php',
  'r',
  'tex',
  'log',
};
const documentFormats = {...textFormats, 'pdf', 'docx', 'xlsx'};

/// Only controlled messages from the parser may cross the isolate boundary.
/// FormatException from dependencies may include file contents.
class DocumentException implements Exception {
  const DocumentException(this.message);
  final String message;
}

class DocumentPart {
  DocumentPart(this.source, this.text, {this.cells, this.sheet});

  /// Human-readable location, distinct from the dense tool cursor. For
  /// example, the first visible Excel row may actually be row 17.
  final int source;
  final String text;
  final List<String>? cells;
  final String? sheet;
}

class SelectedDocument {
  SelectedDocument._(this.unit);
  final String unit;
  final _parts = <DocumentPart>[];
  final _sheets = <String>{};
  int _characters = 0, _maxWidth = 0, _cells = 0;

  int get length => _parts.length;
  DocumentPart operator [](int i) => _parts[i];
  int get width => _maxWidth;
  int get characters => _characters;
  Iterable<String> get sheets => _sheets;
  Map<String, Object> get metadata => {
    'unit': unit,
    'parts': length,
    'utf16': _characters,
    if (width > 0) 'columns': width,
    if (_sheets.isNotEmpty) 'sheets': _sheets.toList(),
  };

  /// 资料库只存解析出的文字。单元格保留原始数组，读回后统计与读取不变。
  Map<String, dynamic> encode() => {
    'unit': unit,
    'parts': [
      for (final p in _parts) [p.source, p.cells ?? p.text, ?p.sheet],
    ],
  };

  factory SelectedDocument.restore(Map<String, dynamic> raw) {
    final result = SelectedDocument._(raw['unit'] as String);
    for (final row in raw['parts'] as List) {
      final [source as int, value, ...rest] = row as List;
      final sheet = rest.firstOrNull as String?;
      if (value is List) {
        result._addRow(source, value.cast<String>(), sheet: sheet);
      } else {
        result._add(source, value as String, sheet: sheet);
      }
    }
    if (result.length == 0) throw const DocumentException('文件中没有可读取的正文');
    return result;
  }

  void _add(int source, String text, {List<String>? cells, String? sheet}) {
    _characters += text.length;
    _cells += cells?.length ?? 0;
    if (_parts.length >= _maxParts ||
        _characters > _maxChars ||
        _cells > 200000) {
      throw const DocumentException('文档内容过多，请分拆后重试');
    }
    if (sheet != null) _sheets.add(sheet);
    if (cells != null && cells.length > width) _maxWidth = cells.length;
    _parts.add(DocumentPart(source, text, cells: cells, sheet: sheet));
  }

  void _addRow(int source, List<String> row, {String? sheet}) {
    if (row.length > _maxColumns) {
      throw const DocumentException('单表最多支持 1024 列');
    }
    // Keep strings as-is, including leading zeroes. Never evaluate formulas.
    _add(source, jsonEncode(row), cells: row, sheet: sheet);
  }

  /// No path or URI is accepted by the parsers.
  static SelectedDocument parse(String extension, Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxDocumentBytes) {
      throw const DocumentException('请选择非空且不超过 8 MB 的文件');
    }
    if (!documentFormats.contains(extension)) {
      throw const DocumentException('不支持该文件类型。请将旧版 Office 文件另存为 DOCX 或 XLSX');
    }
    try {
      final SelectedDocument result;
      switch (extension) {
        case 'pdf':
          final pdf = PdfDocument.open(bytes);
          if (pdf.cos.isEncrypted || pdf.pageCount > 200) {
            throw const DocumentException('仅支持 200 页以内未加密的 PDF');
          }
          result = SelectedDocument._('页');
          for (var i = 0; i < pdf.pageCount; i++) {
            result._add(i + 1, PdfTextExtractor.extract(pdf, i).text);
          }
          if (result._parts.every((p) => p.text.trim().isEmpty)) {
            throw const DocumentException('未找到 PDF 文字层，可改用页面截图');
          }
        case 'xlsx':
          result = _Office(bytes).spreadsheet();
        case 'docx':
          result = _Office(bytes).word();
        default:
          final text = utf8.decode(bytes);
          if (text.length > _maxChars || text.contains('\x00')) {
            throw const DocumentException('请使用不超过 200 万字的 UTF-8 文本');
          }
          if (extension == 'csv' || extension == 'tsv') {
            result = SelectedDocument._('记录');
            CsvDecoder(
                fieldDelimiter: extension == 'tsv' ? '\t' : null,
                skipEmptyLines: false,
                fieldTransform: (value, index, _) {
                  if (index >= _maxColumns) {
                    throw const DocumentException('单表最多支持 1024 列');
                  }
                  return value;
                },
              ).startChunkedConversion(_Rows(result))
              ..add(text)
              ..close();
          } else {
            result = SelectedDocument._('行');
            for (final line in const LineSplitter().convert(text)) {
              result._add(result.length + 1, line);
            }
          }
      }
      if (result.length == 0) throw const DocumentException('文件中没有可读取的正文');
      return result;
    } on DocumentException {
      rethrow;
    } catch (_) {
      throw const DocumentException('文件无法解析，请检查格式、编码或加密状态');
    }
  }
}

class _Rows implements Sink<List<dynamic>> {
  _Rows(this.result);
  final SelectedDocument result;

  @override
  void add(List<dynamic> data) =>
      result._addRow(result.length + 1, data.cast<String>());
  @override
  void close() {}
}

typedef _Job = ({SendPort port, String extension, Uint8List bytes});

void _decode(_Job job) {
  try {
    final doc = SelectedDocument.parse(job.extension, job.bytes);
    Isolate.exit(job.port, doc);
  } on DocumentException catch (e) {
    job.port.send(e);
  }
}

/// Leave the UI responsive during extraction. Kill a stale worker instead of
/// retaining its document or allowing a delayed callback to switch sessions.
Future<SelectedDocument?> extractSelection(
  String extension,
  Uint8List bytes,
  bool Function() active,
) async {
  if (!active()) return null;
  final port = ReceivePort();
  Isolate? worker;
  Timer? watch;
  try {
    worker = await Isolate.spawn<_Job>(
      _decode,
      (port: port.sendPort, extension: extension, bytes: bytes),
      onError: port.sendPort,
      onExit: port.sendPort,
    );
    watch = Timer.periodic(const Duration(milliseconds: 150), (_) {
      if (!active()) worker?.kill(priority: Isolate.immediate);
    });
    final value = await port.first.timeout(
      const Duration(seconds: 12),
      onTimeout: () => const DocumentException('文档解析超时，请缩小文件'),
    );
    if (!active()) return null;
    if (value is DocumentException) throw value;
    if (value is SelectedDocument) return value;
    throw const DocumentException('无法解析该文件');
  } finally {
    watch?.cancel();
    worker?.kill(priority: Isolate.immediate);
    port.close();
  }
}
