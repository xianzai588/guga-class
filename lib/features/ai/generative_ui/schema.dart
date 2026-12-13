import 'protocol.dart';

const Set<String> gugaUiAllowedColors = {
  'blue',
  'teal',
  'purple',
  'orange',
  'gray',
  'green',
  'red',
};

const Set<String> gugaUiAllowedActions = {
  'copy',
  'set_state',
  'reset_state',
  'send_prompt',
  'open_schedule',
  'open_exam',
  'preview_plan',
  'save_plan',
};

class GugaSchema {
  const GugaSchema(this.fields, {this.container = false, this.binding});
  final Map<String, String> fields;
  final bool container;
  final GugaStateKind? binding;
  String describe(String name) =>
      '$name${container ? " +children" : ""}{${fields.entries.map((e) => "${e.key}:${e.value}").join(",")}}';
  void check(Map<String, dynamic> props) {
    for (final key in props.keys) {
      if (!fields.containsKey(key)) {
        throw GugaUiProtocolException('不支持属性 $key', code: 'unknown_prop');
      }
    }
    for (final field in fields.entries) {
      final value = props[field.key];
      final optional = field.value.startsWith('?');
      if (!props.containsKey(field.key)) {
        if (optional) continue;
        throw GugaUiProtocolException(
          '缺少属性 ${field.key}',
          code: 'missing_prop',
        );
      }
      final kind = field.value.replaceFirst('?', '');
      if (value == null ||
          (kind == 'color' && !gugaUiAllowedColors.contains(value)) ||
          (kind.contains('|') && !kind.split('|').contains(value)) ||
          (kind == 'str' && value is! String) ||
          (kind == 'bool' && value is! bool)) {
        throw GugaUiProtocolException(
          '${field.key} 应为 $kind',
          code: 'prop_type',
        );
      }
    }
  }
}

const _option = GugaSchema({
  'label': 'str',
  'bind': 'stringId',
  'options': '[{label,value}]',
}, binding: GugaStateKind.string);
const _chart = {
  'title': '?str',
  'digits': '?0..6',
  'unit': '?str',
  'color': '?color',
};
const gugaSchemas = <String, GugaSchema>{
  'card': GugaSchema({}, container: true),
  'column': GugaSchema({}, container: true),
  'row': GugaSchema({}, container: true),
  'grid': GugaSchema({'columns': '1..4'}, container: true),
  'tabs': GugaSchema({'labels': '[str]'}, container: true),
  'divider': GugaSchema({}),
  'text': GugaSchema({
    'value': 'expr',
    'subtitle': '?str',
    'style': '?heading|section|caption|body',
  }),
  'metric': GugaSchema({
    'label': 'str',
    'value': 'expr',
    'digits': '?0..6',
    'unit': '?str',
    'accent': '?bool',
  }),
  'progress': GugaSchema({
    'label': 'str',
    'value': 'expr',
    'max': '?expr',
    'unit': '?str',
    'digits': '?0..6',
    'color': '?color',
  }),
  'callout': GugaSchema({
    'title': '?str',
    'value': 'expr',
    'tone': '?info|warning|success|danger',
  }),
  'table': GugaSchema({
    'caption': '?str',
    'columns': '[str]',
    'rows': '[[expr]]',
  }),
  'slider': GugaSchema({
    'label': 'str',
    'bind': 'numberId',
    'unit': '?str',
  }, binding: GugaStateKind.number),
  'segmented': _option,
  'select': _option,
  'checkbox': GugaSchema({
    'label': 'str',
    'bind': 'booleanId',
  }, binding: GugaStateKind.boolean),
  'donut_chart': GugaSchema({
    'center': 'expr',
    'centerLabel': '?str',
    'unit': '?str',
    'digits': '?0..6',
    'series': 'series',
  }),
  'bar_chart': GugaSchema({
    'title': '?str',
    'digits': '?0..6',
    'unit': '?str',
    'series': 'series',
    'scale': '?relative|fixed',
    'max': '?expr',
  }),
  'line_chart': GugaSchema({..._chart, 'points': '[{label,value:expr}]'}),
  'button': GugaSchema({'label': 'str', 'action': 'action'}),
};
final gugaUiKnownTypes = Set<String>.unmodifiable(gugaSchemas.keys);
final gugaUiContainerTypes = Set<String>.unmodifiable(
  gugaSchemas.keys.where((k) => gugaSchemas[k]!.container),
);
