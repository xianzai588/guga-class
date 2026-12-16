import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Flutter 会在子 RenderObject 内部捕获异常并上报，外层 try/catch 看不到它。
/// 按实际出错对象的祖先归属分流，独立重新布局或重绘的子树也适用。
class GugaRenderBoundary extends SingleChildRenderObjectWidget {
  const GugaRenderBoundary({
    super.key,
    required super.child,
    required this.onError,
  });

  final ValueChanged<String> onError;

  @override
  RenderObject createRenderObject(BuildContext context) => _Boundary(onError);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    renderObject as _Boundary;
    renderObject.onError = onError;
    if (renderObject.failed) {
      renderObject.failed = false;
      renderObject.markNeedsLayout();
    }
  }
}

class _Boundary extends RenderProxyBox {
  _Boundary(this.onError);
  ValueChanged<String> onError;
  bool failed = false;
  static int _attached = 0;
  static FlutterExceptionHandler? _previous;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_attached++ == 0) {
      _previous = FlutterError.onError;
      FlutterError.onError = _route;
    }
  }

  @override
  void detach() {
    super.detach();
    if (--_attached == 0 && FlutterError.onError == _route) {
      FlutterError.onError = _previous;
      _previous = null;
    }
  }

  static void _route(FlutterErrorDetails details) {
    if (details.library == 'rendering library' &&
        details.informationCollector != null) {
      for (final node in details.informationCollector!()) {
        final origin = node.value;
        if (origin is! RenderObject) continue;
        for (
          RenderObject? current = origin;
          current != null;
          current = current.parent
        ) {
          if (current is _Boundary) {
            current._fail(details.exceptionAsString());
            return;
          }
        }
      }
    }
    _previous?.call(details);
  }

  void _fail(String message) {
    if (failed) return; // 保留首因，不用后续未布局等连锁断言覆盖。
    failed = true;
    onError(message);
  }

  @override
  void performLayout() {
    if (!failed) {
      try {
        super.performLayout();
      } on Object catch (e) {
        _fail(e.toString());
      }
    }
    if (failed) size = constraints.constrain(const Size(0, 48));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!failed) super.paint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      !failed && super.hitTestChildren(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!failed) super.visitChildrenForSemantics(visitor);
  }
}
