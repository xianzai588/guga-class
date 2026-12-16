// 评测输入和汇总共用同一套 CSV 转义。
Iterable<List<String>> evalCsvRows(String csv) sync* {
  final row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i <= csv.length; i++) {
    final c = i < csv.length ? csv[i] : '\n';
    if (c == '"') {
      if (quoted && i + 1 < csv.length && csv[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (!quoted && (c == ',' || c == '\n' || c == '\r')) {
      row.add(field.toString().trim());
      field.clear();
      if (c != ',') {
        if (row.any((v) => v.isNotEmpty)) yield List.of(row);
        row.clear();
      }
    } else {
      field.write(c);
    }
  }
  if (quoted) throw const FormatException('CSV 引号未闭合');
}

String evalCsvRow(Iterable<Object> fields) =>
    fields.map((v) => '"${v.toString().replaceAll('"', '""')}"').join(',');
