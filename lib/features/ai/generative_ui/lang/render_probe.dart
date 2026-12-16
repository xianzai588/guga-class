import 'dart:ui' show FlutterView;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../workspaces/workspace.dart';
import '../../security/capabilities.dart';
import 'lang_view.dart';

/// 在独立的渲染树里检查首帧。即使回复不在视口内也能校验，不向窗口提交画面。
class GugaRenderProbe {
  GugaRenderProbe({
    required this.view,
    required this.width,
    required this.theme,
    required this.media,
    this.term,
    this.capabilities = AiCapabilityPolicy.allowAll,
  });

  final FlutterView view;
  final double width;
  final ThemeData theme;
  final MediaQueryData media;
  final LocalTerm? term;
  final AiCapabilityPolicy capabilities;

  String? check(String source) {
    final log = GugaLangDiagnostics();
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
