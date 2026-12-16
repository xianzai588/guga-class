import 'package:flutter/widgets.dart';

import '../../workspaces/workspace.dart';
import '../security/capabilities.dart';
import 'actions.dart';
import 'protocol.dart';
import 'state.dart';
import 'schema.dart';

typedef GugaChildRenderer = Widget Function(String nodeId);

class GugaRenderContext {
  const GugaRenderContext({
    required this.controller,
    required this.dispatcher,
    required this.renderChild,
    required this.streaming,
    this.v2 = false,
    this.confirmedRefs = const {},
    this.stepExplanation,
    this.term,
    this.capabilities = AiCapabilityPolicy.allowAll,
  });

  final GugaUiController controller;
  final GugaActionDispatcher dispatcher;
  final GugaChildRenderer renderChild;
  final bool streaming;
  final bool v2;

  /// 仅有一段与当前步骤相关的说明时，一起提供给读屏。
  final String? stepExplanation;

  /// 与命中格关联的变量，供同一卡片内的读数和公式同步切换角色。
  final Set<String> confirmedRefs;
  bool isConfirmed(Object? expr) =>
      expr is Map && confirmedRefs.contains(expr['ref']);

  /// 本机当前课表。timeline、week_grid 只从这里读取日期与时间，不信任模型给出的数据。
  final LocalTerm? term;
  final AiCapabilityPolicy capabilities;
}

typedef GugaComponentBuilder =
    Widget Function(
      BuildContext context,
      GugaUiNodeRecord node,
      GugaRenderContext render,
    );

/// 组件注册描述：声明组件类型名、容器能力、状态绑定、允许动作与原生 Flutter 渲染器。
class GugaComponentSpec {
  factory GugaComponentSpec.fromSchema(
    String type,
    GugaComponentBuilder builder,
  ) {
    final schema = gugaSchemas[type]!;
    return GugaComponentSpec(
      type: type,
      builder: builder,
      isContainer: schema.container,
      boundStateKind: schema.binding,
      allowedActions: type == 'button' ? gugaUiAllowedActions : const {},
    );
  }
  const GugaComponentSpec({
    required this.type,
    required this.isContainer,
    required this.builder,
    this.boundStateKind,
    this.allowedActions = const {},
    this.defaults = const {},
  });

  final String type;
  final bool isContainer;
  final GugaStateKind? boundStateKind;
  final Set<String> allowedActions;
  final Map<String, Object?> defaults;
  final GugaComponentBuilder builder;
}

/// 通用组件注册中心：模型输出只引用注册表中的组件名，绝不生成可执行代码。
class GugaComponentRegistry {
  GugaComponentRegistry([Iterable<GugaComponentSpec> initial = const []]) {
    for (final spec in initial) {
      register(spec);
    }
  }

  final Map<String, GugaComponentSpec> _specs = {};

  void register(GugaComponentSpec spec) {
    _specs[spec.type] = spec;
  }

  GugaComponentSpec? lookup(String type) => _specs[type];

  bool supports(String type) => _specs.containsKey(type);

  Set<String> get registeredTypes => Set.unmodifiable(_specs.keys);
}
