// Canvas tests (tasks 7.2/7.3): a golden rendering a fixture document,
// geometry unit checks against the web canvas math, the clamp math, and
// gesture tests proving pan/pinch change the viewport only.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/canvas/diagram_canvas.dart';
import 'package:mobile/canvas/pannable_diagram_canvas.dart';
import 'package:mobile/diagram/diagram_types.dart';

const fixtureDoc = DiagramDocument(
  packageName: 'com.acme',
  diagramName: 'Orders',
  elements: [
    ClassElement(
      id: 'a',
      name: 'Order',
      x: 20,
      y: 30,
      attributes: [
        ClassAttribute(id: 'at1', name: 'total', type: 'int'),
      ],
      operations: [
        ClassOperation(id: 'op1', name: 'recalc', returnType: 'void'),
      ],
    ),
    ClassElement(
      id: 'b',
      name: 'Customer',
      x: 240,
      y: 90,
      attributes: [],
      operations: [],
    ),
    ClassElement(
      id: 'assoc',
      name: 'PlaceInfo',
      x: 120,
      y: 220,
      attributes: [],
      operations: [],
    ),
  ],
  relationships: [
    RelationshipElement(
      id: 'r1',
      kind: RelationshipKind.association,
      name: 'places',
      sourceId: 'b',
      targetId: 'a',
      sourceMultiplicity: '1',
      targetMultiplicity: '0..*',
      associationClassId: 'assoc',
    ),
    RelationshipElement(
      id: 'r2',
      kind: RelationshipKind.generalization,
      name: '',
      sourceId: 'a',
      targetId: 'b',
      sourceMultiplicity: '',
      targetMultiplicity: '',
    ),
    RelationshipElement(
      id: 'r3',
      kind: RelationshipKind.composition,
      name: 'owns',
      sourceId: 'a',
      targetId: 'b',
      sourceMultiplicity: '1',
      targetMultiplicity: '1',
    ),
    RelationshipElement(
      id: 'r4',
      kind: RelationshipKind.aggregation,
      name: 'groups',
      sourceId: 'b',
      targetId: 'a',
      sourceMultiplicity: '',
      targetMultiplicity: '*',
    ),
    RelationshipElement(
      id: 'r5',
      kind: RelationshipKind.realization,
      name: 'impl',
      sourceId: 'a',
      targetId: 'b',
      sourceMultiplicity: '',
      targetMultiplicity: '',
    ),
  ],
);

Widget _canvas(Widget child) => MediaQuery(
      data: const MediaQueryData(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: child,
      ),
    );

void main() {
  group('geometry parity with canvas.tsx', () {
    test('box constants and height formula match the web', () {
      expect(boxW, 150);
      expect(headerH, 22);
      expect(lineH, 16);
      expect(pad, 4);

      final el = fixtureDoc.elements.first;
      // header(22) + attrs(1*16 + 8) + ops(1*16 + 8)
      expect(boxHeight(el), 22 + 16 + 8 + 16 + 8);
    });

    test('borderPoint anchors endpoints to box edges like the web', () {
      final srcH = boxHeight(fixtureDoc.elements[0]);
      final point = borderPoint(
        20 + 75,
        30 + srcH / 2,
        srcH,
        240 + 75,
        90 + 70 / 2,
      );
      // x lands on the box's right edge
      expect(point.dx, closeTo(20 + boxW, 0.001));
      // y between the box's top and bottom
      expect(point.dy, greaterThan(30));
      expect(point.dy, lessThan(30 + srcH));
    });
  });

  testWidgets('golden: fixture document renders with web proportions',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(480, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_canvas(
      const RepaintBoundary(
        key: ValueKey('gold'),
        child: ColoredBox(
          color: Color(0xFFF1F5F9),
          child: SizedBox(
            width: 480,
            height: 640,
            child: DiagramCanvas(
              document: fixtureDoc,
              brightness: Brightness.light,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await expectLater(
      find.byKey(const ValueKey('gold')),
      matchesGoldenFile('goldens/canvas_fixture.png'),
    );
  });

  group('clamp math (task 7.3)', () {
    test('translation is clamped so content cannot be lost off screen', () {
      const content = Size(1000, 800);
      const viewport = Size(400, 600);

      // pan far beyond the top-left: clamped to overhang
      final clamped = clampTranslation(
        const Offset(-5000, -5000),
        content,
        viewport,
      );
      expect(clamped.dx, greaterThan(-1200));
      expect(clamped.dy, greaterThan(-1200));

      // pan beyond bottom-right is never positive (content stays reachable)
      final clamped2 = clampTranslation(
        const Offset(500, 500),
        content,
        viewport,
      );
      expect(clamped2.dx, 0);
      expect(clamped2.dy, 0);

      // within bounds: unchanged
      final unchanged =
          clampTranslation(const Offset(-120, -80), content, viewport);
      expect(unchanged, const Offset(-120, -80));
    });

    test('small content still keeps at least part of it visible', () {
      const content = Size(100, 80);
      const viewport = Size(400, 600);
      final clamped = clampTranslation(
        const Offset(-9999, -9999),
        content,
        viewport,
      );
      expect(clamped.dx, -(100 + panOverhang));
      expect(clamped.dy, -(80 + panOverhang));
    });
  });

  testWidgets('pan and pinch change the viewport only (no edits possible)',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(480, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_canvas(
      const PannableDiagramCanvas(
        document: fixtureDoc,
        brightness: Brightness.light,
      ),
    ));
    await tester.pumpAndSettle();

    final viewerFinder = find.byType(InteractiveViewer);
    expect(viewerFinder, findsOneWidget);
    final state = tester.state<PannableDiagramCanvasState>(
      find.byType(PannableDiagramCanvas),
    );
    final controller = state.transformationController;

    // drag the canvas: viewport translates, document unchanged
    final gesture = await tester.startGesture(tester.getCenter(viewerFinder));
    await gesture.moveBy(const Offset(-60, -40));
    await gesture.moveBy(const Offset(-60, -40));
    await gesture.up();
    await tester.pumpAndSettle();

    final afterPan = controller.value.clone();
    expect(afterPan.storage[12], lessThan(0), reason: 'panned left');
    expect(afterPan.storage[13], lessThan(0), reason: 'panned up');

    // pinch-zoom: viewport scales within [0.25, 4]
    final scaleGesture = await tester.startGesture(
      tester.getCenter(viewerFinder),
      pointer: 7,
    );
    final scaleGesture2 = await tester.startGesture(
      tester.getCenter(viewerFinder) + const Offset(60, 60),
      pointer: 8,
    );
    await tester.pump();
    // spread the pointers apart to zoom in (sequential moves)
    await scaleGesture.moveBy(const Offset(-40, -40));
    await tester.pump();
    await scaleGesture2.moveBy(const Offset(40, 40));
    await tester.pump();
    await scaleGesture.moveBy(const Offset(-20, -20));
    await tester.pump();
    await scaleGesture2.moveBy(const Offset(20, 20));
    await tester.pump();
    await scaleGesture.up();
    await scaleGesture2.up();
    await tester.pumpAndSettle();

    final scale = controller.value.getMaxScaleOnAxis();
    expect(scale, greaterThan(1.0));
    expect(scale, lessThanOrEqualTo(maxZoom));

    // document content was never mutated by any gesture
    final painterWidget = tester.widget<DiagramCanvas>(
      find.byType(DiagramCanvas),
    );
    expect(painterWidget.document, same(fixtureDoc));
    expect(painterWidget.document.elements.first.x, 20);
  });
}
