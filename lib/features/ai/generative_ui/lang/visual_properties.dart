part of 'guga_lang.dart';

// 在表达式求值后校验。首帧、状态抽样和用户操作共用同一份组件契约。
extension _VisualProperties on _Runtime {
  void _validateVisual(String type, Map<String, Object?> p, int at) {
    Never invalid(String field, String reason) =>
        fail(at, '<$type> $field $reason');

    void icon(Object? name) {
      if (name is! String || !gugaIconPaths.containsKey(name)) {
        invalid('图标名', '无效，请用内置名称，如 cpu、globe、check-circle');
      }
    }

    void dataColor(Object? value) {
      if (!gugaUiAllowedColors.contains(value) &&
          !const {'success', 'danger', 'warning'}.contains(value)) {
        invalid(
          'color',
          '只支持语义色 gray、${gugaFigureTones.join("、")} 或 success、danger、warning',
        );
      }
    }

    void boolean(String key) {
      if (p.containsKey(key) && p[key] is! bool) invalid(key, '应为布尔值');
    }

    void text(String key) {
      if (p.containsKey(key) && p[key] is! String) invalid(key, '应为字符串');
    }

    num? maximum() {
      if (!p.containsKey('max')) return null;
      final v = p['max'];
      if (v is! num || !v.isFinite || v <= 0) invalid('max', '应为正的有限数');
      return v;
    }

    void check(String field, Object? value, num? max) {
      if (value is! num ||
          !value.isFinite ||
          value < 0 ||
          max != null && value > max) {
        invalid(field, '须为非负有限数且不超过 max');
      }
    }

    final tile =
        type == 'grid-item' &&
        (p.containsKey('icon') || p.containsKey('title'));
    if (delivery || tile) {
      if (p.containsKey('background') &&
          !const {
            'surface-secondary',
            'surface-tertiary',
            'transparent',
          }.contains(p['background'])) {
        invalid('background', '容器请留白或使用 surface-secondary、surface-tertiary');
      }
      final border = p['border'];
      final edge = border is Map ? border['color'] : border;
      if (edge is String &&
          !const {
            'gray',
            'secondary',
            'default',
            'transparent',
          }.contains(edge)) {
        invalid('border.color', '请用 border 或中性语义色');
      }
      final heading =
          type == 'text' && const {'heading', 'section'}.contains(p['style']);
      if (p.containsKey('color') &&
          (heading || const {'title', 'button'}.contains(type)) &&
          !const {
            'default',
            'secondary',
            'currentColor',
            'gray',
          }.contains(p['color'])) {
        invalid('color', '标题和按钮请使用默认色');
      }
      if (const {'text', 'caption', 'divider'}.contains(type) &&
          p.containsKey('color') &&
          !const {
            'default',
            'secondary',
            'currentColor',
          }.contains(p['color'])) {
        dataColor(p['color']);
      }
    }
    switch (type) {
      case 'icon':
        icon(p['name']);
        if (delivery &&
            p.containsKey('color') &&
            !const {
              'default',
              'secondary',
              'currentColor',
            }.contains(p['color'])) {
          dataColor(p['color']);
        }
      case 'grid-item':
        text('title');
        if (p.containsKey('icon')) icon(p['icon']);
      case 'list':
        if (delivery &&
            p.containsKey('connector') &&
            !const {'solid', 'divider', 'arrow'}.contains(p['connector'])) {
          invalid('connector', '应为 solid、divider 或 arrow');
        }
      case 'list-item':
        text('title');
        text('tag');
        text('label');
        boolean('current');
      case 'callout':
        boolean('inline');
        if ((delivery || p['inline'] == true) &&
            p.containsKey('tone') &&
            !const {
              'info',
              'success',
              'warning',
              'danger',
            }.contains(p['tone'])) {
          invalid('tone', '应为 info、success、warning 或 danger');
        }
      case 'metric':
        if (delivery && p.containsKey('color')) dataColor(p['color']);
      case 'progress':
        if (delivery || p.containsKey('before') || p.containsKey('showMax')) {
          if (p.containsKey('color')) dataColor(p['color']);
          boolean('showMax');
          final max = maximum() ?? 100;
          check('value', p['value'], max);
          if (p.containsKey('before')) check('before', p['before'], max);
        }
      case 'bar_chart':
        final series = p['series'];
        if (!p.containsKey('labels')) {
          if (series is List) {
            for (final s in series) {
              if (s is! Map) continue;
              if (s.containsKey('values')) invalid('labels', '分组柱图需要横轴标签');
              if (delivery && s.containsKey('color')) dataColor(s['color']);
            }
          }
          return;
        }
        final labels = p['labels'];
        bool isLabel(Object? v) =>
            v is String && v.trim().isNotEmpty && v.length <= 256;
        if (labels is! List ||
            labels.isEmpty ||
            labels.length > 16 ||
            !labels.every(isLabel)) {
          invalid('labels', '需要 1 至 16 个非空横轴标签，每项至多 256 字');
        }
        if (series is! List || series.isEmpty || series.length > 4) {
          invalid('series', '需要 1 至 4 组数据');
        }
        final digits = p['digits'];
        if (p.containsKey('digits') &&
            (digits is! num || digits < 0 || digits > 6 || digits % 1 != 0)) {
          invalid('digits', '应为 0 至 6 的整数');
        }
        text('title');
        text('unit');
        final max = maximum();
        tick(at, labels.length * series.length * 32);
        for (final (i, s) in series.indexed) {
          if (s is! Map || !isLabel(s['label'])) {
            invalid('series[$i].label', '需要非空系列名，至多 256 字');
          }
          if (s.containsKey('color')) dataColor(s['color']);
          final values = s['values'];
          if (values is! List || values.length != labels.length) {
            invalid('series[$i].values', '应与 labels 等长');
          }
          for (final (j, v) in values.indexed) {
            check('series[$i].values[$j]', v, max);
          }
        }
    }
  }
}
