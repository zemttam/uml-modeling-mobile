// Unit tests ported from the observable behaviors of the web reducer
// (frontend/src/lib/diagram-reducer.ts / backend reducer): upsert by id,
// move, partial meta update, and the association-class delete closure —
// identical results for identical inputs.

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/diagram/diagram_reducer.dart';
import 'package:mobile/diagram/diagram_types.dart';

ClassElement el(
  String id, {
  String name = 'Class',
  double x = 0,
  double y = 0,
  List<ClassAttribute> attributes = const [],
  List<ClassOperation> operations = const [],
}) =>
    ClassElement(
      id: id,
      name: name,
      x: x,
      y: y,
      attributes: attributes,
      operations: operations,
    );

RelationshipElement rel(
  String id, {
  String kind = RelationshipKind.association,
  String name = '',
  required String sourceId,
  required String targetId,
  String sourceMultiplicity = '',
  String targetMultiplicity = '',
  String? associationClassId,
}) =>
    RelationshipElement(
      id: id,
      kind: kind,
      name: name,
      sourceId: sourceId,
      targetId: targetId,
      sourceMultiplicity: sourceMultiplicity,
      targetMultiplicity: targetMultiplicity,
      associationClassId: associationClassId,
    );

void main() {
  test('upsertElement inserts then replaces by id', () {
    final a = el('a', name: 'A', x: 1, y: 2);
    var doc = const DiagramDocument(
      packageName: '',
      diagramName: '',
      elements: [],
      relationships: [],
    );

    doc = applyOp(
      doc,
      DiagramOp(op: DiagramOp.upsertElement, element: a),
    );
    expect(doc.elements, [a]);

    final aPrime = el('a', name: 'A2', x: 9, y: 9);
    doc = applyOp(
      doc,
      DiagramOp(op: DiagramOp.upsertElement, element: aPrime),
    );
    expect(doc.elements, [aPrime], reason: 'upsert replaces by id');
    expect(doc.elements.length, 1);
  });

  test('upsertRelationship inserts then replaces by id', () {
    var doc = const DiagramDocument(
      packageName: '',
      diagramName: '',
      elements: [],
      relationships: [],
    );
    final r = rel('r1', sourceId: 'a', targetId: 'b', name: 'has');
    doc = applyOp(
      doc,
      DiagramOp(op: DiagramOp.upsertRelationship, relationship: r),
    );
    expect(doc.relationships, [r]);

    final rPrime =
        rel('r1', sourceId: 'a', targetId: 'b', name: 'renamed');
    doc = applyOp(
      doc,
      DiagramOp(op: DiagramOp.upsertRelationship, relationship: rPrime),
    );
    expect(doc.relationships, [rPrime]);
  });

  test('move changes only coordinates of the target element', () {
    var doc = DiagramDocument(
      packageName: '',
      diagramName: '',
      elements: [el('a', x: 5, y: 6), el('b', x: 7, y: 8)],
      relationships: const [],
    );
    doc = applyOp(doc, const DiagramOp(op: DiagramOp.move, id: 'a', x: 11, y: 22));
    expect(doc.elements[0].x, 11);
    expect(doc.elements[0].y, 22);
    expect(doc.elements[1].x, 7, reason: 'other elements are untouched');
    expect(doc.elements[1].y, 8);
  });

  test('move of an unknown id is a no-op', () {
    var doc = DiagramDocument(
      packageName: '',
      diagramName: '',
      elements: [el('a', x: 5, y: 6)],
      relationships: const [],
    );
    doc = applyOp(doc, const DiagramOp(op: DiagramOp.move, id: 'zzz', x: 0, y: 0));
    expect(doc.elements[0].x, 5);
    expect(doc.elements[0].y, 6);
  });

  test('updateMeta applies only provided fields', () {
    var doc = const DiagramDocument(
      packageName: 'base.pkg',
      diagramName: 'MyDiagram',
      elements: [],
      relationships: [],
    );
    doc = applyOp(
      doc,
      const DiagramOp(op: DiagramOp.updateMeta, packageName: 'new.pkg'),
    );
    expect(doc.packageName, 'new.pkg');
    expect(doc.diagramName, 'MyDiagram');

    doc = applyOp(
      doc,
      const DiagramOp(op: DiagramOp.updateMeta, diagramName: 'OtherDiagram'),
    );
    expect(doc.packageName, 'new.pkg');
    expect(doc.diagramName, 'OtherDiagram');
  });

  test('delete removes the element and referencing relationships', () {
    final doc = DiagramDocument(
      packageName: '',
      diagramName: '',
      elements: [el('a'), el('b')],
      relationships: [
        rel('r1', sourceId: 'a', targetId: 'b'),
      ],
    );
    final next = applyOp(doc, const DiagramOp(op: DiagramOp.deleteOp, id: 'a'));
    expect(next.elements.map((e) => e.id), ['b']);
    expect(next.relationships, isEmpty);
  });

  test('delete closure: removing a relationship removes its tied class', () {
    final doc = DiagramDocument(
      packageName: '',
      diagramName: '',
      elements: [el('a'), el('b'), el('tied')],
      relationships: [
        rel('r1', sourceId: 'a', targetId: 'b', associationClassId: 'tied'),
      ],
    );
    final next = applyOp(doc, const DiagramOp(op: DiagramOp.deleteOp, id: 'r1'));
    expect(next.elements.map((e) => e.id), ['a', 'b']);
    expect(next.relationships, isEmpty);
  });

  test(
      'delete closure: deleting a tied class also removes its relationships',
      () {
    final doc = DiagramDocument(
      packageName: '',
      diagramName: '',
      elements: [el('a'), el('b'), el('tied')],
      relationships: [
        rel('r1', sourceId: 'a', targetId: 'b', associationClassId: 'tied'),
      ],
    );
    final next = applyOp(
      doc,
      const DiagramOp(op: DiagramOp.deleteOp, id: 'tied'),
    );
    expect(next.elements.map((e) => e.id), ['a', 'b']);
    expect(next.relationships, isEmpty);
  });

  test('delete closure iterates to a fixed point (chained ties)', () {
    final doc = DiagramDocument(
      packageName: '',
      diagramName: '',
      elements: [el('a'), el('b'), el('tied1'), el('tied2')],
      relationships: [
        rel('r1', sourceId: 'a', targetId: 'b', associationClassId: 'tied1'),
        rel('r2', sourceId: 'a', targetId: 'b', associationClassId: 'tied2'),
      ],
    );
    // Deleting `a` cascades to both relationships and both tied classes;
    // the unrelated endpoint `b` survives (matches the web reducer).
    final next = applyOp(doc, const DiagramOp(op: DiagramOp.deleteOp, id: 'a'));
    expect(next.elements.map((e) => e.id), ['b']);
    expect(next.relationships, isEmpty);
  });

  test('ops applied to unrelated fields leave the document otherwise equal',
      () {
    final doc = DiagramDocument(
      packageName: 'p',
      diagramName: 'd',
      elements: [el('a')],
      relationships: const [],
    );
    final next = applyOp(
      doc,
      DiagramOp(op: DiagramOp.upsertElement, element: el('b')),
    );
    expect(next.packageName, 'p');
    expect(next.diagramName, 'd');
    expect(next.elements.length, 2);
  });

  test('op JSON parsing round-trips op payloads', () {
    const payload = {
      'op': 'upsertElement',
      'element': {
        'id': 'a',
        'kind': 'class',
        'name': 'A',
        'x': 3,
        'y': 4,
        'attributes': [
          {'id': 'at1', 'name': 'age', 'type': 'int'}
        ],
        'operations': [
          {'id': 'op1', 'name': 'grow', 'returnType': 'void'}
        ],
      },
    };
    final op = DiagramOp.fromJson(payload);
    var doc = const DiagramDocument(
      packageName: '',
      diagramName: '',
      elements: [],
      relationships: [],
    );
    doc = applyOp(doc, op);
    expect(doc.elements.single.name, 'A');
    expect(doc.elements.single.x, 3);
    expect(doc.elements.single.attributes.single.type, 'int');
    expect(doc.elements.single.operations.single.returnType, 'void');
  });
}
