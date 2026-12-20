import 'dart:convert';

import '../session.dart' show Data;

class McpException implements Exception {
  const McpException(this.reason);
  final String reason;
}

const _invalid = McpException('服务返回的工具定义超出支持范围');
final hiddenControls = RegExp(
  r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]',
);
final _field = RegExp(r'^[\w.-]{1,64}$');

/// 支持的 JSON Schema 子集。未知约束、远程引用和不可安全编译的规则
/// 在发现时就拒绝。执行时再以同一结构递归验证，永不接受未声明字段。
void _schema(
  Data schema,
  Set<String> mirrors, {
  int depth = 0,
  bool array = false,
}) {
  const supported = {
    r'$schema',
    'type',
    'title',
    'description',
    'default',
    'enum',
    'properties',
    'required',
    'additionalProperties',
    'items',
    'minimum',
    'maximum',
    'minLength',
    'maxLength',
    'minItems',
    'maxItems',
    'x-mcp-header',
  };
  final type = schema['type'];
  if (depth > 6 ||
      !const {
        'object',
        'array',
        'number',
        'integer',
        'boolean',
        'string',
      }.contains(type) ||
      schema.keys.any((key) => !supported.contains(key)) ||
      schema[r'$schema'] != null &&
          schema[r'$schema'] !=
              'https://json-schema.org/draft/2020-12/schema') {
    throw _invalid;
  }
  if (schema.containsKey('enum')) {
    final choices = schema['enum'];
    if (choices is! List ||
        choices.isEmpty ||
        choices.length > 64 ||
        choices.any(
          (item) => item is! String && item is! num && item is! bool,
        )) {
      throw _invalid;
    }
  }
  for (final k in [
    'minimum',
    'maximum',
    'minLength',
    'maxLength',
    'minItems',
    'maxItems',
  ]) {
    if (!schema.containsKey(k)) continue;
    final n = schema[k];
    if (n is! num ||
        !n.isFinite ||
        (k != 'minimum' && k != 'maximum' && (n is! int || n < 0))) {
      throw _invalid;
    }
  }
  if (schema.containsKey('x-mcp-header')) {
    final header = schema['x-mcp-header'];
    if (array ||
        !const {'string', 'integer', 'boolean'}.contains(type) ||
        header is! String ||
        !RegExp(r"^[!#$%&'*+.^_|~0-9a-zA-Z\x60-]{1,64}$").hasMatch(header) ||
        !mirrors.add(header.toLowerCase())) {
      throw _invalid;
    }
  }
  if (type == 'array') {
    final child = schema['items'];
    if (child is! Data) throw _invalid;
    _schema(child, mirrors, depth: depth + 1, array: true);
  } else if (type == 'object') {
    final properties = schema['properties'] ?? const <String, dynamic>{};
    final required = schema['required'] ?? const [];
    if (properties is! Data ||
        properties.length > 32 ||
        required is! List ||
        required.any((k) => !properties.containsKey(k)) ||
        schema.containsKey('additionalProperties') &&
            schema['additionalProperties'] is! bool) {
      throw _invalid;
    }
    for (final e in properties.entries) {
      if (!_field.hasMatch(e.key) || e.value is! Data) throw _invalid;
      _schema(e.value, mirrors, depth: depth + 1, array: array);
    }
  }
}

String _header(String value) =>
    value.trim() != value ||
        RegExp(r'[^\x20-\x7E]').hasMatch(value) ||
        value.startsWith('=?base64?') && value.endsWith('?=')
    ? '=?base64?${base64.encode(utf8.encode(value))}?='
    : value;

bool _validate(
  Data schema,
  Object? value,
  Map<String, String> headers, {
  bool output = false,
}) {
  if (schema['enum'] case final List options) {
    if (!options.contains(value)) return false;
  }
  switch (schema['type']) {
    case 'object':
      final props = schema['properties'] as Data? ?? const {};
      if (value is! Data ||
          (schema['required'] as List? ?? const []).any(
            (k) => !value.containsKey(k),
          )) {
        return false;
      }
      for (final e in value.entries) {
        if (props[e.key] case final Data child) {
          if (!_validate(child, e.value, headers, output: output)) return false;
        } else if (!output || schema['additionalProperties'] == false) {
          return false;
        }
      }
    case 'array':
      if (value is! List ||
          value.length < (schema['minItems'] ?? 0) ||
          value.length > (schema['maxItems'] ?? 256) ||
          value.any(
            (v) => !_validate(schema['items'], v, headers, output: output),
          )) {
        return false;
      }
    case 'string':
      if (value is! String ||
          hiddenControls.hasMatch(value) ||
          value.runes.length < (schema['minLength'] ?? 0) ||
          value.runes.length > (schema['maxLength'] ?? 8192)) {
        return false;
      }
    case 'integer' || 'number':
      if (value is! num ||
          !value.isFinite ||
          schema['type'] == 'integer' &&
              (value is! int || value.abs() > 9007199254740991) ||
          value < (schema['minimum'] ?? double.negativeInfinity) ||
          value > (schema['maximum'] ?? double.infinity)) {
        return false;
      }
    case 'boolean':
      if (value is! bool) return false;
    default:
      return false;
  }
  if (schema['x-mcp-header'] case final String field) {
    final encoded = _header('$value');
    if (encoded.length > 1024) return false;
    headers['Mcp-Param-$field'] = encoded;
  }
  return true;
}

class McpTool {
  McpTool._(
    this.name,
    this.description,
    this.input,
    this.output,
    this.readOnly,
  );

  static const nameLimit = 128;
  static final _nameChars = RegExp(r'^[A-Za-z0-9_.-]+$');
  static bool validName(String name) =>
      name.length <= nameLimit && _nameChars.hasMatch(name);

  static McpTool parse(Object? value) {
    if (value is! Data) throw _invalid;
    final name = value['name'], description = value['description'] ?? '';
    final input = value['inputSchema'], output = value['outputSchema'];
    if (name is! String ||
        !validName(name) ||
        description is! String ||
        description.length > 1024 ||
        input is! Data ||
        input['type'] != 'object' ||
        output != null && output is! Data ||
        hiddenControls.hasMatch(jsonEncode(value)) ||
        utf8.encode(jsonEncode(value)).length > 8192) {
      throw _invalid;
    }
    _schema(input, {});
    if (output != null) _schema(output, {});
    final hints = value['annotations'];
    return McpTool._(
      name,
      description,
      input,
      output,
      hints is Data &&
          hints['readOnlyHint'] == true &&
          hints['destructiveHint'] != true &&
          hints['openWorldHint'] == false,
    );
  }

  final String name, description;
  final Data input;
  final Data? output;
  final bool readOnly;
  bool get canTrust =>
      readOnly && (input['properties'] as Map? ?? const {}).isEmpty;
  Data toJson() => {
    'name': name,
    'description': description,
    'inputSchema': input,
    if (output != null) 'outputSchema': output,
    if (readOnly) 'annotations': {'readOnlyHint': true, 'openWorldHint': false},
  };
  Map<String, String> headers(Data arguments) {
    final result = <String, String>{};
    if (utf8.encode(jsonEncode(arguments)).length > 8192 ||
        !_validate(input, arguments, result)) {
      throw const McpException('工具参数与授权的定义不匹配或过长');
    }
    return result;
  }

  Data result(Data raw) {
    if (raw['isError'] == true) throw const McpException('远程工具报告执行失败');
    final content = raw['content'];
    if (raw.containsKey('isError') && raw['isError'] is! bool ||
        output != null &&
            !_validate(output!, raw['structuredContent'], {}, output: true)) {
      throw const McpException('远程工具返回数据与定义不符');
    }
    final parts = <String>[];
    if (content is List) {
      for (final item in content) {
        if (item case {'type': 'text', 'text': final String text}) {
          if (text.trim().isNotEmpty) parts.add(text);
        }
      }
    }
    if (parts.isEmpty && raw['structuredContent'] == null) {
      throw const McpException('远程工具未返回可用的文字或结构化结果');
    }
    final data = {
      if (parts.isNotEmpty) 'text': parts,
      if (raw['structuredContent'] != null)
        'structuredContent': raw['structuredContent'],
    };
    if (utf8.encode(jsonEncode(data)).length > 16384) {
      throw const McpException('工具结果过大，请缩小查询范围');
    }
    return data;
  }
}
