// Pure, immutable op application — a Dart port of
// frontend/src/lib/diagram-reducer.ts (apply direction only, no history).
// Every inbound `diagram:op` is applied exactly once by the viewer: the web
// dedupes its own echoed ops only because it applies optimistically before
// emitting; this viewer applies nothing optimistic.

import 'diagram_types.dart';

List<T> _upsertList<T extends Object>(List<T> list, T item, String Function(T) idOf) {
  final idx = list.indexWhere((x) => idOf(x) == idOf(item));
  if (idx >= 0) {
    final next = list.toList();
    next[idx] = item;
    return next;
  }
  return [...list, item];
}

DiagramDocument applyOp(DiagramDocument doc, DiagramOp op) {
  switch (op.op) {
    case DiagramOp.upsertElement:
      if (op.element == null) return doc;
      return doc.replace(
        elements: _upsertList(
          doc.elements,
          op.element!,
          (e) => e.id,
        ),
      );
    case DiagramOp.upsertRelationship:
      if (op.relationship == null) return doc;
      return doc.replace(
        relationships: _upsertList(
          doc.relationships,
          op.relationship!,
          (r) => r.id,
        ),
      );
    case DiagramOp.move:
      if (op.id == null || op.x == null || op.y == null) return doc;
      return doc.replace(
        elements: doc.elements
            .map((e) =>
                e.id == op.id ? e.copyWith(x: op.x, y: op.y) : e)
            .toList(),
      );
    case DiagramOp.updateMeta:
      // Partial update: only the fields provided on the op are applied.
      // Both fields are always sent together from the palette.
      return doc.replace(
        packageName: op.packageName,
        diagramName: op.diagramName,
      );
    case DiagramOp.deleteOp:
      if (op.id == null) return doc;
      return _delete(doc, op.id!);
    default:
      return doc;
  }
}

DiagramDocument _delete(DiagramDocument doc, String id) {
  // Association-class delete closure, iterated to a fixed point and
  // identical to the web reducer: removing a relationship also removes its
  // tied association class; removing an element removes relationships tied
  // to it as an association class and relationships referencing it as
  // source/target, each taking its tied class along.
  final removedElements = <String>{id};
  final removedRelationships = <String>{};
  var changed = true;
  while (changed) {
    changed = false;
    for (final rel in doc.relationships) {
      if (removedRelationships.contains(rel.id)) {
        continue;
      }
      final endpointGone =
          removedElements.contains(rel.sourceId) ||
              removedElements.contains(rel.targetId);
      final tiedClassGone = rel.associationClassId != null &&
          removedElements.contains(rel.associationClassId!);
      if (rel.id == id || endpointGone || tiedClassGone) {
        removedRelationships.add(rel.id);
        if (rel.associationClassId != null) {
          removedElements.add(rel.associationClassId!);
        }
        changed = true;
      }
    }
  }
  return doc.replace(
    elements:
        doc.elements.where((e) => !removedElements.contains(e.id)).toList(),
    relationships: doc.relationships
        .where((r) => !removedRelationships.contains(r.id))
        .toList(),
  );
}
