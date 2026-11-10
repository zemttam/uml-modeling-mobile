// Dart mirror of the diagram document model, ported verbatim from
// frontend/src/lib/diagram-types.ts (itself mirrored from
// backend/src/diagrams/diagram.types.ts). Any backend shape change must
// update web + mobile together.

class RelationshipKind {
  static const association = 'association';
  static const generalization = 'generalization';
  static const composition = 'composition';
  static const aggregation = 'aggregation';
  static const realization = 'realization';

  static const known = [
    association,
    generalization,
    composition,
    aggregation,
    realization,
  ];
}

class ClassAttribute {
  final String id;
  final String name;
  final String type;

  const ClassAttribute({
    required this.id,
    required this.name,
    required this.type,
  });

  factory ClassAttribute.fromJson(Map<String, dynamic> json) =>
      ClassAttribute(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        type: json['type'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'type': type};

  @override
  bool operator ==(Object other) =>
      other is ClassAttribute &&
      other.id == id &&
      other.name == name &&
      other.type == type;

  @override
  int get hashCode => Object.hash(id, name, type);
}

class ClassOperation {
  final String id;
  final String name;
  final String returnType;

  const ClassOperation({
    required this.id,
    required this.name,
    required this.returnType,
  });

  factory ClassOperation.fromJson(Map<String, dynamic> json) =>
      ClassOperation(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        returnType: json['returnType'] as String? ?? '',
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'returnType': returnType};

  @override
  bool operator ==(Object other) =>
      other is ClassOperation &&
      other.id == id &&
      other.name == name &&
      other.returnType == returnType;

  @override
  int get hashCode => Object.hash(id, name, returnType);
}

class ClassElement {
  final String id;
  static const kind = 'class';
  final String name;
  final double x;
  final double y;
  final List<ClassAttribute> attributes;
  final List<ClassOperation> operations;

  const ClassElement({
    required this.id,
    required this.name,
    required this.x,
    required this.y,
    required this.attributes,
    required this.operations,
  });

  factory ClassElement.fromJson(Map<String, dynamic> json) => ClassElement(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        x: (json['x'] as num?)?.toDouble() ?? 0,
        y: (json['y'] as num?)?.toDouble() ?? 0,
        attributes: (json['attributes'] as List<dynamic>? ?? const [])
            .map((a) => ClassAttribute.fromJson(a as Map<String, dynamic>))
            .toList(),
        operations: (json['operations'] as List<dynamic>? ?? const [])
            .map((o) => ClassOperation.fromJson(o as Map<String, dynamic>))
            .toList(),
      );

  ClassElement copyWith({
    String? name,
    double? x,
    double? y,
    List<ClassAttribute>? attributes,
    List<ClassOperation>? operations,
  }) =>
      ClassElement(
        id: id,
        name: name ?? this.name,
        x: x ?? this.x,
        y: y ?? this.y,
        attributes: attributes ?? this.attributes,
        operations: operations ?? this.operations,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'name': name,
        'x': x,
        'y': y,
        'attributes': attributes.map((a) => a.toJson()).toList(),
        'operations': operations.map((o) => o.toJson()).toList(),
      };

  @override
  bool operator ==(Object other) =>
      other is ClassElement && other.toJson().toString() == toJson().toString();

  @override
  int get hashCode => id.hashCode;
}

class RelationshipElement {
  final String id;
  final String kind;
  final String name;
  final String sourceId;
  final String targetId;
  final String sourceMultiplicity;
  final String targetMultiplicity;

  /// Association-class tie: id of the class element attached to this
  /// association. Null on every other relationship.
  final String? associationClassId;

  const RelationshipElement({
    required this.id,
    required this.kind,
    required this.name,
    required this.sourceId,
    required this.targetId,
    required this.sourceMultiplicity,
    required this.targetMultiplicity,
    this.associationClassId,
  });

  factory RelationshipElement.fromJson(Map<String, dynamic> json) =>
      RelationshipElement(
        id: json['id'] as String? ?? '',
        kind: json['kind'] as String? ?? RelationshipKind.association,
        name: json['name'] as String? ?? '',
        sourceId: json['sourceId'] as String? ?? '',
        targetId: json['targetId'] as String? ?? '',
        sourceMultiplicity:
            json['sourceMultiplicity'] as String? ?? '',
        targetMultiplicity:
            json['targetMultiplicity'] as String? ?? '',
        associationClassId: json['associationClassId'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'name': name,
        'sourceId': sourceId,
        'targetId': targetId,
        'sourceMultiplicity': sourceMultiplicity,
        'targetMultiplicity': targetMultiplicity,
        if (associationClassId != null)
          'associationClassId': associationClassId,
      };

  @override
  bool operator ==(Object other) =>
      other is RelationshipElement &&
      other.toJson().toString() == toJson().toString();

  @override
  int get hashCode => id.hashCode;
}

class DiagramDocument {
  final String packageName;
  final String diagramName;
  final List<ClassElement> elements;
  final List<RelationshipElement> relationships;

  const DiagramDocument({
    required this.packageName,
    required this.diagramName,
    required this.elements,
    required this.relationships,
  });

  static const empty = DiagramDocument(
    packageName: '',
    diagramName: '',
    elements: [],
    relationships: [],
  );

  factory DiagramDocument.fromJson(Map<String, dynamic> json) =>
      DiagramDocument(
        packageName: json['packageName'] as String? ?? '',
        diagramName: json['diagramName'] as String? ?? '',
        elements: (json['elements'] as List<dynamic>? ?? const [])
            .map((e) => ClassElement.fromJson(e as Map<String, dynamic>))
            .toList(),
        relationships: (json['relationships'] as List<dynamic>? ?? const [])
            .map(
                (r) => RelationshipElement.fromJson(r as Map<String, dynamic>))
            .toList(),
      );

  DiagramDocument replace({
    String? packageName,
    String? diagramName,
    List<ClassElement>? elements,
    List<RelationshipElement>? relationships,
  }) =>
      DiagramDocument(
        packageName: packageName ?? this.packageName,
        diagramName: diagramName ?? this.diagramName,
        elements: elements ?? this.elements,
        relationships: relationships ?? this.relationships,
      );
}

/// Incremental diagram operations (apply direction only — the viewer
/// applies inbound ops; it never generates them).
class DiagramOp {
  static const upsertElement = 'upsertElement';
  static const upsertRelationship = 'upsertRelationship';
  static const move = 'move';
  static const deleteOp = 'delete';
  static const updateMeta = 'updateMeta';

  final String op;
  final ClassElement? element;
  final RelationshipElement? relationship;
  final String? id;
  final double? x;
  final double? y;
  final String? packageName;
  final String? diagramName;

  const DiagramOp({
    required this.op,
    this.element,
    this.relationship,
    this.id,
    this.x,
    this.y,
    this.packageName,
    this.diagramName,
  });

  factory DiagramOp.fromJson(Map<String, dynamic> json) {
    switch (json['op'] as String?) {
      case upsertElement:
        return DiagramOp(
          op: upsertElement,
          element: json['element'] == null
              ? null
              : ClassElement.fromJson(json['element'] as Map<String, dynamic>),
        );
      case upsertRelationship:
        return DiagramOp(
          op: upsertRelationship,
          relationship: json['relationship'] == null
              ? null
              : RelationshipElement.fromJson(
                  json['relationship'] as Map<String, dynamic>),
        );
      case move:
        return DiagramOp(
          op: move,
          id: json['id'] as String?,
          x: (json['x'] as num?)?.toDouble(),
          y: (json['y'] as num?)?.toDouble(),
        );
      case updateMeta:
        return DiagramOp(
          op: updateMeta,
          packageName: json['packageName'] as String?,
          diagramName: json['diagramName'] as String?,
        );
      case deleteOp:
        return DiagramOp(op: deleteOp, id: json['id'] as String?);
      default:
        return DiagramOp(op: json['op'] as String? ?? '');
    }
  }
}

/// Socket.IO event names shared with the web client
/// (frontend/src/lib/diagram-types.ts DIAGRAM_EVENT).
class DiagramEvent {
  static const state = 'diagram:state';
  static const op = 'diagram:op';
  static const presenceCount = 'presence:count';
  static const join = 'join';

  // Viewer-ignored editor-side features (locks + AI assistant).
  static const saveRequest = 'save:request';
  static const elementLock = 'element:lock';
  static const elementUnlock = 'element:unlock';
  static const elementLocked = 'element:locked';
  static const elementUnlocked = 'element:unlocked';
  static const elementLockDenied = 'element:lock-denied';
  static const assistantHistory = 'assistant:history';
  static const assistantMessage = 'assistant:message';
  static const assistantTyping = 'assistant:typing';
  static const assistantConsumed = 'assistant:consumed';
  static const assistantChat = 'assistant:chat';
  static const assistantConsume = 'assistant:consume';
}
