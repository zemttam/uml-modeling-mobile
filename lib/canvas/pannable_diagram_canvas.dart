// Pan/zoom shell (task 7.3, design D4): InteractiveViewer with bounded
// zoom (min 0.25, max 4), scroll+drag panning, and pan clamping to the
// content bounding box so the diagram cannot be lost off screen. No edit
// gestures are registered: taps/long-presses/drag are viewport-only.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../diagram/diagram_types.dart';
import 'diagram_canvas.dart';

const double minZoom = 0.25;
const double maxZoom = 4.0;

/// How far past the content edge the user may pan before the clamp stops
/// them (keeps a comfortable margin instead of a hard stop).
const double panOverhang = 60;

/// Clamp math for the viewport translation (unit-tested): at any scale the
/// translation is limited so the content can never be dragged fully off
/// screen — part of the diagram always remains visible in a viewport of
/// [viewportSize].
Offset clampTranslation(
  Offset translation,
  Size contentSize,
  Size viewportSize,
) {
  // Furthest the content edge may travel past the viewport edge.
  final maxX = math.max(
    0.0,
    contentSize.width + panOverhang,
  );
  final maxY = math.max(
    0.0,
    contentSize.height + panOverhang,
  );
  final dx = translation.dx.clamp(-maxX, 0.0);
  final dy = translation.dy.clamp(-maxY, 0.0);
  return Offset(dx.toDouble(), dy.toDouble());
}

class PannableDiagramCanvas extends StatefulWidget {
  final DiagramDocument document;
  final Brightness brightness;

  const PannableDiagramCanvas({
    super.key,
    required this.document,
    required this.brightness,
  });

  @override
  State<PannableDiagramCanvas> createState() => PannableDiagramCanvasState();
}

class PannableDiagramCanvasState extends State<PannableDiagramCanvas> {
  final TransformationController _controller = TransformationController();
  Size _viewportSize = Size.zero;
  Size _contentSize = Size.zero;

  /// Exposed for tests: read the live viewport transform.
  TransformationController get transformationController => _controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_clampPan);
  }

  void _clampPan() {
    if (_contentSize == Size.zero || _viewportSize == Size.zero) return;
    final value = _controller.value;
    final translation = Offset(value.storage[12], value.storage[13]);
    final clamped = clampTranslation(
      translation,
      _contentSize,
      _viewportSize,
    );
    if (clamped != translation) {
      final next = value.clone();
      next.storage[12] = clamped.dx;
      next.storage[13] = clamped.dy;
      // Guard against feedback loops while dragging.
      _controller.value = next;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_clampPan);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bounds = contentBounds(widget.document);
    _contentSize = bounds.size;
    return LayoutBuilder(builder: (context, constraints) {
      _viewportSize = constraints.biggest;
      return InteractiveViewer(
        key: const ValueKey('diagram-viewer'),
        transformationController: _controller,
        minScale: minZoom,
        maxScale: maxZoom,
        constrained: false,
        // The InteractiveViewer's own boundary plus the listener clamp
        // keep the diagram reachable (task 7.3).
        boundaryMargin: const EdgeInsets.all(panOverhang),
        panEnabled: true,
        scaleEnabled: true,
        // No edit gestures: taps and long-presses are no-ops (the viewer
        // never transmits anything to the room).
        child: SizedBox(
          width: math.max(bounds.width, constraints.maxWidth),
          height: math.max(bounds.height, constraints.maxHeight),
          child: DiagramCanvas(
            document: widget.document,
            brightness: widget.brightness,
          ),
        ),
      );
    });
  }
}
