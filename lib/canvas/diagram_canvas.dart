// Read-only canvas renderer (design D4 / task 7.2): a CustomPaint painter
// porting the web canvas geometry from
// frontend/src/app/project/[id]/canvas.tsx:
//   - class boxes (BOX_W 150) with a header compartment and
//     attribute/operation compartments, at their stored coordinates;
//   - the five relationship kinds with kind-specific end decorations, the
//     relationship name at the midpoint, and multiplicity labels near both
//     ends;
//   - the association-class dashed tie from the tied class box to its
//     association's midpoint.
// Constants and colors are ported from canvas.tsx and theme.css. The
// painter renders only; it holds no selection or edit state.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../diagram/diagram_types.dart';

const double boxW = 150;
const double headerH = 22;
const double lineH = 16;
const double pad = 4;

const double fontSizeName = 12;
const double fontSizeLine = 11;

/// Light/dark palettes mirroring theme.css (light values are the
/// `:root` defaults; dark values the prefers-color-scheme overrides).
class CanvasPalette {
  final Color nodeBg;
  final Color nodeHeaderBg;
  final Color nodeBorder;
  final Color nodeText;
  final Color nodeTextSub;
  final Color lineStroke;
  final Color selection;

  const CanvasPalette.light()
      : nodeBg = const Color(0xFFFFFFFF),
        nodeHeaderBg = const Color(0xFFE2E8F0),
        nodeBorder = const Color(0xFF1E293B),
        nodeText = const Color(0xFF0F172A),
        nodeTextSub = const Color(0xFF334155),
        lineStroke = const Color(0xFF334155),
        selection = const Color(0xFF2563EB);

  const CanvasPalette.dark()
      : nodeBg = const Color(0xFF18181B),
        nodeHeaderBg = const Color(0xFF27272A),
        nodeBorder = const Color(0xFF71717A),
        nodeText = const Color(0xFFFAFAFA),
        nodeTextSub = const Color(0xFFD4D4D8),
        lineStroke = const Color(0xFFA1A1AA),
        selection = const Color(0xFF3B82F6);

  static CanvasPalette of(Brightness brightness) =>
      brightness == Brightness.dark
          ? const CanvasPalette.dark()
          : const CanvasPalette.light();
}

double boxHeight(ClassElement el) {
  final attrH =
      math.max(el.attributes.length, 1) * lineH + pad * 2;
  final opH =
      math.max(el.operations.length, 1) * lineH + pad * 2;
  return headerH + attrH + opH;
}

/// Point on the border of a rect (centered at cx,cy, size boxW x h) along
/// the ray toward (tx,ty). Anchors relationship endpoints to box edges.
Offset borderPoint(
  double cx,
  double cy,
  double h,
  double tx,
  double ty,
) {
  final dx = tx - cx;
  final dy = ty - cy;
  if (dx == 0 && dy == 0) return Offset(cx, cy);
  const halfW = boxW / 2;
  final halfH = h / 2;
  final scaleX = dx != 0 ? halfW / dx.abs() : double.infinity;
  final scaleY = dy != 0 ? halfH / dy.abs() : double.infinity;
  final scale = math.min(scaleX, scaleY);
  return Offset(cx + dx * scale, cy + dy * scale);
}

/// End decorations per kind (canvas.tsx lineStyleFor): the diamond sits at
/// the target end for composition/aggregation; realization draws a dashed
/// line with a hollow triangle at the target end; generalization a hollow
/// arrow.
enum EndpointMarker { arrow, diamondFilled, diamondHollow, triangleHollow }

EndpointMarker? markerForKind(String kind) {
  switch (kind) {
    case RelationshipKind.generalization:
      return EndpointMarker.arrow;
    case RelationshipKind.composition:
      return EndpointMarker.diamondFilled;
    case RelationshipKind.aggregation:
      return EndpointMarker.diamondHollow;
    case RelationshipKind.realization:
      return EndpointMarker.triangleHollow;
    default:
      return null;
  }
}

bool isDashedKind(String kind) => kind == RelationshipKind.realization;

/// Bounding box of all diagram content (classes + relationship ink),
/// used to clamp panning (task 7.3).
Rect contentBounds(DiagramDocument doc, {double margin = 60}) {
  Rect? bounds;
  for (final el in doc.elements) {
    final r = Rect.fromLTWH(el.x, el.y, boxW, boxHeight(el));
    bounds = null == bounds ? r : bounds.expandToInclude(r);
  }
  // relationship ink extends past boxes: include endpoint circles by union
  // of box pairs midpoint (conservative span).
  for (final rel in doc.relationships) {
    final src = _find(doc, rel.sourceId);
    final tgt = _find(doc, rel.targetId);
    if (src == null || tgt == null) continue;
    bounds = bounds!.expandToInclude(Rect.fromPoints(
      Offset(src.x, src.y),
      Offset(tgt.x + boxW, tgt.y + boxHeight(tgt)),
    ));
  }
  if (bounds == null) {
    return _defaultBoundsFallback.inflate(margin);
  }
  return bounds.inflate(margin);
}

const double boxHDefault = 70;

const Rect _defaultBoundsFallback = Rect.fromLTWH(0, 0, boxW * 2, boxHDefault * 2);

ClassElement? _find(DiagramDocument doc, String id) {
  for (final el in doc.elements) {
    if (el.id == id) return el;
  }
  return null;
}

class DiagramPainter extends CustomPainter {
  final DiagramDocument document;
  final CanvasPalette palette;

  DiagramPainter({required this.document, required this.palette});

  void _drawText(
    Canvas canvas,
    String text,
    Offset anchor, {
    required double fontSize,
    required Color color,
    bool bold = false,
    bool center = false,
    bool verticallyCentered = false,
  }) {
    if (text.isEmpty) return;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          color: color,
          fontWeight: bold ? FontWeight.bold : null,
        ),
      ),
      textAlign: center ? TextAlign.center : TextAlign.left,
      textDirection: TextDirection.ltr,
    )..layout();
    var dx = anchor.dx;
    var dy = anchor.dy;
    final baselineDelta =
        tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    if (center) {
      dx -= tp.width / 2;
    }
    if (verticallyCentered) {
      dy -= tp.height / 2 - baselineDelta / 2;
    } else {
      // anchor is the alphabetic baseline (SVG parity)
      dy -= baselineDelta;
    }
    tp.paint(canvas, Offset(dx, dy));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = palette.nodeBg;
    final headerFill = Paint()..color = palette.nodeHeaderBg;
    final border = Paint()
      ..color = palette.nodeBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final line = Paint()
      ..color = palette.lineStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    // relationships first, then their ties, then class boxes on top
    // (canvas.tsx render order).
    for (final rel in document.relationships) {
      final src = _find(document, rel.sourceId);
      final tgt = _find(document, rel.targetId);
      if (src == null || tgt == null) continue;
      final srcH = boxHeight(src);
      final tgtH = boxHeight(tgt);
      final sc = Offset(
        src.x + boxW / 2,
        src.y + srcH / 2,
      );
      final tc = Offset(
        tgt.x + boxW / 2,
        tgt.y + tgtH / 2,
      );
      final sp = borderPoint(sc.dx, sc.dy, srcH, tc.dx, tc.dy);
      final tp = borderPoint(tc.dx, tc.dy, tgtH, sc.dx, sc.dy);
      final mid = Offset((sp.dx + tp.dx) / 2, (sp.dy + tp.dy) / 2);

      canvas.drawLine(sp, tp, line);

      final marker = markerForKind(rel.kind);
      if (marker != null) {
        _drawMarker(canvas, marker, sp, tp, line);
      }

      if (rel.name.isNotEmpty) {
        _drawText(
          canvas,
          rel.name,
          Offset(mid.dx, mid.dy - 4),
          fontSize: fontSizeLine,
          color: palette.nodeTextSub,
          center: true,
        );
      }

      // Multiplicity label anchors (canvas.tsx labelPos): a short distance
      // along the line plus a perpendicular offset; the target label is
      // pushed past the diamond decoration with extraAlong=12.
      Offset labelPos(Offset from, Offset to, [double extraAlong = 0]) {
        final d = to - from;
        final len = d.distance;
        final dir = len == 0 ? Offset.zero : d / len;
        final along = math.min(len * 0.15, 24) + extraAlong;
        final perp = Offset(-dir.dy, dir.dx) * 16;
        return from + dir * along + perp;
      }

      if (rel.sourceMultiplicity.isNotEmpty) {
        _drawText(
          canvas,
          rel.sourceMultiplicity,
          labelPos(sp, tp),
          fontSize: fontSizeLine,
          color: palette.nodeTextSub,
          center: true,
          verticallyCentered: true,
        );
      }
      if (rel.targetMultiplicity.isNotEmpty) {
        _drawText(
          canvas,
          rel.targetMultiplicity,
          labelPos(tp, sp, 12),
          fontSize: fontSizeLine,
          color: palette.nodeTextSub,
          center: true,
          verticallyCentered: true,
        );
      }
    }

    // Association-class tie: dashed line from the tied class box to the
    // association's midpoint.
    for (final rel in document.relationships) {
      if (rel.associationClassId == null) continue;
      final src = _find(document, rel.sourceId);
      final tgt = _find(document, rel.targetId);
      final box = _find(document, rel.associationClassId!);
      if (src == null || tgt == null || box == null) continue;
      final srcH = boxHeight(src);
      final tgtH = boxHeight(tgt);
      final sc = Offset(src.x + boxW / 2, src.y + srcH / 2);
      final tc = Offset(tgt.x + boxW / 2, tgt.y + tgtH / 2);
      final sp = borderPoint(sc.dx, sc.dy, srcH, tc.dx, tc.dy);
      final tp = borderPoint(tc.dx, tc.dy, tgtH, sc.dx, sc.dy);
      final mid = Offset((sp.dx + tp.dx) / 2, (sp.dy + tp.dy) / 2);
      final boxH = boxHeight(box);
      final anchor = borderPoint(
        box.x + boxW / 2,
        box.y + boxH / 2,
        boxH,
        mid.dx,
        mid.dy,
      );
      final tie = Paint()
        ..color = palette.lineStroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      final dashedPath = _dashedLine(anchor, mid, 4, 4);
      for (final seg in dashedPath) {
        canvas.drawLine(seg.$1, seg.$2, tie);
      }
    }

    // class boxes
    for (final el in document.elements) {
      final h = boxHeight(el);
      final rect = Rect.fromLTWH(el.x, el.y, boxW, h);
      canvas.drawRect(rect, fill);
      canvas.drawRect(rect, border);
      // header compartment
      canvas.drawRect(
        Rect.fromLTWH(el.x, el.y, boxW, headerH),
        headerFill,
      );
      _drawText(
        canvas,
        el.name.isEmpty ? '«unnamed»' : el.name,
        Offset(el.x + boxW / 2, el.y + headerH - 6),
        fontSize: fontSizeName,
        color: palette.nodeText,
        bold: true,
        center: true,
      );
      // divider below header
      canvas.drawLine(
        Offset(el.x, el.y + headerH),
        Offset(el.x + boxW, el.y + headerH),
        border,
      );
      final attrH =
          math.max(el.attributes.length, 1) * lineH + pad * 2;
      // attributes
      for (var i = 0; i < el.attributes.length; i++) {
        final a = el.attributes[i];
        _drawText(
          canvas,
          a.type.isEmpty ? a.name : '${a.name} : ${a.type}',
          Offset(
            el.x + pad,
            el.y + headerH + pad + 12 + i * lineH,
          ),
          fontSize: fontSizeLine,
          color: palette.nodeTextSub,
        );
      }
      // divider between compartments
      canvas.drawLine(
        Offset(el.x, el.y + headerH + attrH),
        Offset(el.x + boxW, el.y + headerH + attrH),
        border,
      );
      // operations
      for (var i = 0; i < el.operations.length; i++) {
        final o = el.operations[i];
        _drawText(
          canvas,
          o.returnType.isEmpty ? o.name : '${o.name} : ${o.returnType}',
          Offset(
            el.x + pad,
            el.y + headerH + attrH + pad + 12 + i * lineH,
          ),
          fontSize: fontSizeLine,
          color: palette.nodeTextSub,
        );
      }
    }
  }

  void _drawMarker(
    Canvas canvas,
    EndpointMarker marker,
    Offset sp,
    Offset tp,
    Paint line,
  ) {
    final dir = (tp - sp);
    final len = dir.distance;
    final u = len == 0 ? Offset.zero : dir / len;
    final perp = Offset(-u.dy, u.dx);

    Paint fillPaint;
    switch (marker) {
      case EndpointMarker.arrow:
      case EndpointMarker.triangleHollow:
        // viewBox 0 0 12 12, refX 11, refY 6: tip at endpoint, base 11 px
        // back, half-width 6 (path M0,0 L11,6 L0,12 z).
        fillPaint = Paint()
          ..color = marker == EndpointMarker.arrow
              ? palette.nodeBg
              : palette.nodeBg
          ..style = PaintingStyle.fill;
        final tip = tp;
        final base = tp - u * 11;
        final path = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(base.dx + perp.dx * 6, base.dy + perp.dy * 6)
          ..lineTo(tip.dx - u.dx * 11 - perp.dx * 3, tip.dy - u.dy * 11 - perp.dy * 3)
          ..lineTo(base.dx - perp.dx * 6, base.dy - perp.dy * 6)
          ..close();
        canvas.drawPath(path, fillPaint);
        canvas.drawPath(path, line..strokeWidth = 1);
        return;
      case EndpointMarker.diamondFilled:
      case EndpointMarker.diamondHollow:
        // viewBox 0 0 16 10, refX 15, refY 5: the far tip at the endpoint,
        // the diamond spanning 14 px along the line, half-height 5
        // (path M1,5 L8,1 L15,5 L8,9 z).
        fillPaint = Paint()
          ..color = marker == EndpointMarker.diamondFilled
              ? palette.nodeBorder
              : palette.nodeBg
          ..style = PaintingStyle.fill;
        final path = Path()
          ..moveTo(tp.dx, tp.dy)
          ..lineTo(
            tp.dx - u.dx * 7 + perp.dx * 4,
            tp.dy - u.dy * 7 + perp.dy * 4,
          )
          ..lineTo(
            tp.dx - u.dx * 14,
            tp.dy - u.dy * 14,
          )
          ..lineTo(
            tp.dx - u.dx * 7 - perp.dx * 4,
            tp.dy - u.dy * 7 - perp.dy * 4,
          )
          ..close();
        canvas.drawPath(path, fillPaint);
        canvas.drawPath(path, line..strokeWidth = 1);
        return;
    }
  }

  /// Dashed line segments (SVG stroke-dasharray parity, e.g. '4 4').
  List<(Offset, Offset)> _dashedLine(Offset from, Offset to, double dash,
      double gap) {
    final dir = to - from;
    final len = dir.distance;
    if (len == 0) return const [];
    final u = dir / len;
    final segments = <(Offset, Offset)>[];
    var t = 0.0;
    var drawing = true;
    while (t < len) {
      final segLen = math.min(drawing ? dash : gap, len - t);
      if (drawing) {
        segments.add((from + u * t, from + u * (t + segLen)));
      }
      t += segLen;
      drawing = !drawing;
    }
    return segments;
  }

  @override
  bool shouldRepaint(DiagramPainter oldDelegate) {
    return oldDelegate.document != document ||
        oldDelegate.palette != palette;
  }
}

/// The read-only canvas widget: the [CustomPaint] sized to the diagram
/// content box, wrapped by [InteractiveViewer] in the screen (task 7.3).
class DiagramCanvas extends StatelessWidget {
  final DiagramDocument document;
  final Brightness brightness;

  const DiagramCanvas({
    super.key,
    required this.document,
    required this.brightness,
  });

  @override
  Widget build(BuildContext context) {
    final bounds = contentBounds(document);
    return CustomPaint(
      size: bounds.size,
      painter: DiagramPainter(
        document: document,
        palette: CanvasPalette.of(brightness),
      ),
    );
  }
}
