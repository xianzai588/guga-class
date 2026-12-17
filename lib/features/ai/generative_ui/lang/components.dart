part of 'guga_lang.dart';

/// 解析、属性诊断和组件手册共用。原生数据组件沿用既有字段定义，
/// 布局、事件及 SVG 只登记 v2 真正接受的属性。
const _layout =
    'align justify gap padding width height size minHeight flex background radius border clip';
const _type = 'value size weight color textAlign tabularNums';
const _control = 'label value bind:value onChange';
const _commonPaint =
    'color fill stroke strokeWidth fillOpacity strokeOpacity opacity strokeDasharray strokeLinecap strokeLinejoin';
const _paint = '$_commonPaint transform markerStart markerEnd';
const _textStyle = 'fontSize fontWeight textAnchor dominantBaseline';
const _svgText = 'x y dx dy $_textStyle';
const gugaAttributeGroups = {'paint': _commonPaint, 'svgText': _textStyle};
const _figures = {
  'plot': 'x y curves marks guides',
  'plane': 'points segments polygons circles angles lengths vectors tones',
  'tiles': 'values matrix index arcs highlight pointer from result focus pending tones',
  'network': 'nodes edges tree directed highlight pointer from result focus pending tones',
};

/// 图中数据元素可用的颜色，含义固定：蓝紫为两个来源或左右边界，绿为结果，
/// 橙为当前焦点，红为错误或冲突，青为第三类数据。
const gugaFigureTones = ['blue', 'purple', 'green', 'orange', 'red', 'teal'];
final gugaFigureNames = Set<String>.unmodifiable(_figures.keys);
const _tags = {
  'card': 'title subtitle $_layout',
  'box': _layout,
  'row': '$_layout wrap',
  'col': '$_layout wrap',
  'column': '$_layout wrap',
  'grid': '$_layout columns',
  'grid-item': _layout,
  'title': _type,
  'caption': _type,
  'text': '$_type subtitle tag style $_paint $_svgText',
  'icon': 'name color size',
  'spacer': 'size flex',
  'divider': 'color height',
  'button': 'variant label color block disabled onClick',
  'list': 'marker connector gap',
  'list-item': 'marker gap',
  'math': 'value block tex vars display',
  'slider': '$_control min max step unit marks',
  'lookup': '$_control items method indexFrom min max target',
  'stepper': '$_control min max step unit',
  'segmented': '$_control options',
  'select': '$_control options',
  'checkbox': _control,
  'svg': 'viewBox width height $_paint $_svgText',
  ..._figures,
  'g': '$_paint $_svgText',
  'defs': '',
  'marker': 'id viewBox refX refY markerWidth markerHeight orient $_paint',
  'rect': 'x y width height rx ry $_paint',
  'circle': 'cx cy r $_paint',
  'ellipse': 'cx cy rx ry $_paint',
  'line': 'x1 x2 y1 y2 $_paint',
  'polyline': 'points $_paint',
  'polygon': 'points $_paint',
  'path': 'd $_paint',
  'arrow': 'from to x1 y1 x2 y2 label $_paint $_svgText',
  'label': 'value text at $_svgText $_paint',
};

final Map<String, Set<String>> gugaComponentProperties = Map.unmodifiable({
  for (final name in {...gugaSchemas.keys, ..._tags.keys})
    name: Set<String>.unmodifiable({
      'flex',
      if (_tags.containsKey(name))
        ..._tags[name]!.split(' ').where((s) => s.isNotEmpty)
      else
        ...gugaSchemas[name]!.fields.keys,
    }),
});

final Set<String> gugaComponentNames = Set.unmodifiable(
  gugaComponentProperties.keys,
);

/// 允许独立出现在正文行首的根节点；非容器只能跟在显式声明后。
final gugaInlineRoots = Set<String>.unmodifiable(
  {
    ...gugaUiContainerTypes,
    'box',
    'col',
    'list',
    'svg',
    'table',
  }.intersection(gugaComponentNames),
);

/// 组件手册的用途列，与上面的属性登记按组件名相连。
const gugaComponentUses = {
  'card': '带标题的分组卡片',
  'box': '通用容器或色块',
  'row': '水平排列',
  'col': '垂直排列',
  'column': '同 col',
  'grid': '等宽网格',
  'grid-item': '单元格',
  'title': '标题',
  'caption': '辅助说明',
  'text': '正文或 SVG 文字',
  'icon': '内置图标',
  'spacer': '弹性留白',
  'divider': '分隔线',
  'button': '操作按钮',
  'list': '编号或圆点列表',
  'list-item': '一项内容',
  'math': '排版 TeX 公式',
  'slider': '滑轨调参',
  'lookup': '演示 linear 或 binary 查找',
  'stepper': '逐步调节数值',
  'segmented': '分段选择',
  'select': '下拉选择',
  'checkbox': '布尔开关',
  'svg': '矢量画布',
  'plot': '自动坐标、刻度与裁剪，函数或轨迹',
  'plane': '等比例几何与向量，自动避让标注',
  'tiles': '二维网格或矩阵',
  'network': '树或关系图，自动排列节点',
  'g': '分组继承样式',
  'defs': '存放标记定义',
  'marker': '定义箭头标记',
  'rect': '矩形',
  'circle': '圆',
  'ellipse': '椭圆',
  'line': '线段',
  'polyline': '折线',
  'polygon': '多边形',
  'path': '路径',
  'arrow': '带箭头的连线',
  'label': '图内标注',
  'tabs': '分页，labels 与子项对应',
  'metric': '单项读数',
  'progress': '进度条',
  'callout': '提示框',
  'table': '表格，rows 是二维数组',
  'bar_chart': '条形图，series 项为 {label,value,color}',
  'donut_chart': '环形图，series 项同上',
  'line_chart': '折线图，points 项为 {label,value}',
  'cells': '数组格，可标指针与区间',
  'code': '代码与高亮行',
  'diagram': '台阶示意，kind 为 stairs',
  'function_plot': '函数图，fns 的 y 用 {ref:"x"} 或 {op,args} 运算树',
  'geometry': '具名点与几何图形',
  'vector': '平面矢量示意',
  'matrix': '二维矩阵',
  'graph': '节点与边，坐标为 0 到 1',
  'timeline': '本机考试时间线，需考试权限',
  'week_grid': '本机周课表与调课预览，需课表权限',
};
