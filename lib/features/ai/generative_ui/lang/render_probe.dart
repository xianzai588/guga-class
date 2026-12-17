import 'dart:ui' show FlutterView;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../workspaces/workspace.dart';
import '../../security/capabilities.dart';
import 'lang_view.dart';

/// 每帧使用独立渲染树和只读状态，不注册控件回调，不向窗口提交画面。
class GugaRenderProbe {
  GugaRenderProbe({
    required this.view,
    required this.width,
    required this.theme,
    required this.media,
    this.term,
    this.onPlotWarning,
    this.capabilities = AiCapabilityPolicy.allowAll,
  });

  final FlutterView view;
  final double width;
  final ThemeData theme;
  final MediaQueryData media;
  final LocalTerm? term;
  final ValueChanged<String>? onPlotWarning;
  final _reported = <String>{};
  final AiCapabilityPolicy capabilities;

  String? check(String source, [Map<String, Object?> state = const {}]) {
    final log = GugaLangDiagnostics(
      checkBounds: true,
      onPlotWarning: (message) {
        if (_reported.add(message)) onPlotWarning?.call(message);
      },
    );
    final owner = PipelineOwner();
    final focus = FocusManager();
    final builder = BuildOwner(focusManager: focus);
    final boundary = RenderRepaintBoundary();
    final constraints = BoxConstraints.tight(Size(width, media.size.height));
    final root = RenderView(
      view: view,
      configuration: ViewConfiguration(
        logicalConstraints: constraints,
        physicalConstraints: constraints,
      ),
      child: boundary,
    );
    owner.rootNode = root;
    root.prepareInitialFrame();
    RenderObjectToWidgetElement<RenderBox>? element;
    try {
      element = RenderObjectToWidgetAdapter<RenderBox>(
        container: boundary,
        child: MediaQuery(
          data: media,
          child: Localizations(
            locale: const Locale('en'),
            delegates: const [
              DefaultWidgetsLocalizations.delegate,
              DefaultMaterialLocalizations.delegate,
            ],
            child: Theme(
              data: theme,
              child: Overlay(
                initialEntries: [
                  OverlayEntry(
                    builder: (_) => OverflowBox(
                      alignment: Alignment.topLeft,
                      minHeight: 0,
                      maxHeight: double.infinity,
                      child: Material(
                        child: GugaLangView(
                          source,
                          initialControls: state,
                          diagnostics: log,
                          term: term,
                          capabilities: capabilities,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ).attachToRenderTree(builder);
      builder.buildScope(element);
      owner.flushLayout();
      owner.flushCompositingBits();
      owner.flushPaint();
      if (log.current == null) return '状态无法求值';
      // release 下 RenderFlex 不上报 debug 溢出，按实际子框尺寸复核主轴。
      void checkFlex(RenderObject object) {
        if (object is RenderFlex && object.hasSize) {
          final horizontal = object.direction == Axis.horizontal;
          object.visitChildren((child) {
            if (child is! RenderBox || !child.hasSize) return;
            final offset = (child.parentData! as FlexParentData).offset;
            final start = horizontal ? offset.dx : offset.dy;
            final end =
                start + (horizontal ? child.size.width : child.size.height);
            final extent = horizontal ? object.size.width : object.size.height;
            if (start < -0.01 || end > extent + 0.01) {
              log.renderErrors.add('RenderFlex 主轴溢出');
            }
          });
        }
        if (log.renderErrors.isEmpty) object.visitChildren(checkFlex);
      }

      if (log.renderErrors.isEmpty) checkFlex(boundary);
      return log.renderErrors.firstOrNull;
    } finally {
      if (element != null) {
        RenderObjectToWidgetAdapter<RenderBox>(
          container: boundary,
        ).attachToRenderTree(builder, element);
        builder.buildScope(element);
        builder.finalizeTree();
      }
      owner.rootNode = null;
      root.child = null;
      boundary.dispose();
      root.dispose();
      owner.dispose();
      focus.dispose();
    }
  }
}
