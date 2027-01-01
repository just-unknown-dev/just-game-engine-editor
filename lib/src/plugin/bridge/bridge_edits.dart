import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show internal;
import 'package:just_editor_core/host.dart';
import 'package:just_editor_core/io.dart';
import 'package:just_game_engine/just_game_engine.dart';

import '../../entities/scope_entities.dart';
import '../just_game_editor_plugin.dart';
import 'bridge_scene.dart';
import 'bridge_size.dart';
import 'bridge_values.dart';

/// Changes the open level for an assistant, a call at a time: each is one
/// [AssistantCommand] in the editor's own history, checked by the
/// components' definitions and held against the game's rules
/// ([AssistantRules]). One that breaks a rule is taken back, and leaves
/// nothing in the history.
@internal
final class BridgeEdits {
  /// Changes the level [scene] reads.
  BridgeEdits(this.scene);

  /// Reads the level.
  final BridgeScene scene;

  JustGameEditorPlugin get _plugin => scene.plugin;
  EditorScope get _scope => _plugin.scope;
  EditorSceneState get _state => _scope.sceneState;
  World get _world => _plugin.engine.world;

  /// Steps the assistant itself took back: what it may do again. A step the
  /// author took back stays so.
  final Set<EditorCommand> _takenBack = Set.identity();

  /// Adds an entity called [name], of [components] or of the prefab
  /// [prefabId] with [components] over it, at [at], under [parent].
  Entity add(
    String by, {
    String? name,
    List<Object?> components = const [],
    String? prefabId,
    Object? at,
    Object? parent,
  }) {
    _needsEditable();
    final under = _parent(parent);
    final position = Vector3.zero();
    if (at != null) {
      _axes(at, position);
    }
    final json = <Map<String, dynamic>>[
      if (prefabId != null)
        ..._scope.codec.encodeAll(_prefab(prefabId, position))
      else
        _scope.codec.encode(TransformComponent(position: position))!,
    ];
    for (final given in components) {
      final (type, fields) = _component(given);
      final definition = _definition(type);
      final had = json.indexWhere((c) => c['type'] == type);
      final base = had < 0
          ? _scope.codec.encode(_usable(definition).create())!
          : json[had];
      final made = _merged(definition, base, fields);
      had < 0 ? json.add(made) : json[had] = made;
    }
    final wanted = name?.trim() ?? '';
    if (wanted.isNotEmpty && scene.entities.any((e) => e.name == wanted)) {
      throw AssistantRefusal(
        'There is already an entity called "$wanted": give it another name.',
      );
    }
    final called = wanted.isNotEmpty
        ? wanted
        : _scope.entities.uniqueName(prefabId ?? 'entity');
    late Entity made;
    _change(by, 'Add $called', (run) {
      run(
        CreateEntitiesCommand(
          label: 'Add $called',
          world: _world,
          sceneState: _state,
          specs: [
            EntitySpec(
              name: called,
              componentsJson: json,
              codec: _scope.codec,
              parentId: under?.id,
            ),
          ],
          onCreated: (created) => made = created.single,
        ),
      );
    });
    return made;
  }

  /// Deletes [ref], and what is under it.
  void remove(String by, Object? ref) {
    _needsEditable();
    final entity = scene.find(ref);
    _needsUnlocked(entity);
    if (_scope.protectedIn(entity) case final guard?) {
      throw AssistantRefusal(
        '${_name(guard)} is protected: the level needs it, so '
        '${guard == entity ? 'it' : _name(entity)} cannot be deleted.',
      );
    }
    final label = 'Delete ${_name(entity)}';
    _change(by, label, (run) {
      run(
        DeleteEntitiesCommand(
          label: label,
          world: _world,
          sceneState: _state,
          entities: [entity],
          codec: _scope.codec,
        ),
      );
    });
  }

  /// Renames [ref], switches it on or off, or moves it in the tree: under
  /// [parent] (null for the top level) when [moves], at [index] there.
  Entity change(
    String by,
    Object? ref, {
    String? name,
    bool? enabled,
    bool moves = false,
    Object? parent,
    int? index,
  }) {
    _needsEditable();
    final entity = scene.find(ref);
    _needsUnlocked(entity);
    final under = _parent(parent);
    final from = entity.name ?? '';
    final to = name?.trim() ?? from;
    if (to != from && !RenameCommand.isAvailable(to, entity, world: _world)) {
      throw AssistantRefusal(
        to.isEmpty
            ? 'An entity needs a name.'
            : 'There is already an entity called "$to".',
      );
    }
    _change(by, 'Change ${_name(entity)}', (run) {
      if (to != from) {
        run(RenameCommand(sceneState: _state, entity: entity, name: to));
        // What goes by the name — a timeline's tracks — goes by the new one.
        for (final follow in _scope.entities.renameFollowers.values) {
          if (follow(entity, from, to) case final command?) run(command);
        }
      }
      if (enabled != null && enabled != entity.isActive) {
        run(
          SetEnabledCommand(
            sceneState: _state,
            entity: entity,
            enabled: enabled,
          ),
        );
      }
      if (moves) {
        final command = ReparentCommand(
          label: 'Move ${_name(entity)}',
          world: _world,
          sceneState: _state,
          entities: [entity],
          parent: under,
          index: index,
        );
        if (!command.isValid) {
          throw AssistantRefusal(
            '${_name(entity)} cannot go under itself or what it holds.',
          );
        }
        run(command);
      }
    });
    return entity;
  }

  /// Sets [fields] of [ref]'s component [type].
  Entity setFields(
    String by,
    Object? ref,
    String type,
    Map<String, Object?> fields,
  ) {
    _needsEditable();
    final entity = scene.find(ref);
    _needsUnlocked(entity);
    if (fields.isEmpty) {
      throw const AssistantRefusal('Give at least one field to set.');
    }
    final component = _componentOf(entity, type);
    final definition = _definition(type);
    // Every value first: one that is wrong changes nothing.
    final settled = _settled(
      definition,
      fields,
      (f) => f.encodeFrom(component),
    );
    _change(by, 'Set ${_name(entity)} ${fields.keys.join(', ')}', (run) {
      final edit = ComponentEdit.begin(_scope, component);
      try {
        for (final MapEntry(key: field, :value) in settled.entries) {
          field.decodeInto(component, value);
        }
        for (final MapEntry(key: field, :value) in settled.entries) {
          final now = field.encodeFrom(component);
          if (BridgeValues.same(value, now)) continue;
          throw AssistantRefusal(
            '$type.${field.name} stayed $now when it was set to $value.',
          );
        }
      } on Object {
        edit.take('')?.undo();
        rethrow;
      }
      if (edit.take('Set $type') case final command?) {
        run(command, applied: true);
      }
    });
    return entity;
  }

  /// Gives [ref] a component of [type], with [fields].
  Entity addComponent(
    String by,
    Object? ref,
    String type,
    Map<String, Object?> fields,
  ) {
    _needsEditable();
    final entity = scene.find(ref);
    _needsUnlocked(entity);
    final definition = _usable(_definition(type));
    if (entity.components.any((c) => scene.typeOf(c) == type)) {
      throw AssistantRefusal(
        '${_name(entity)} has a $type already: set its fields with '
        'editor_set_fields.',
      );
    }
    final json = _merged(
      definition,
      _scope.codec.encode(definition.create())!,
      fields,
    );
    final component = _scope.codec.decode(json)!;
    _change(by, 'Add $type to ${_name(entity)}', (run) {
      run(
        AddComponentCommand(
          entity: entity,
          component: component,
          sceneState: _state,
        ),
      );
    });
    return entity;
  }

  /// Takes [ref]'s component [type] away.
  Entity removeComponent(String by, Object? ref, String type) {
    _needsEditable();
    final entity = scene.find(ref);
    _needsUnlocked(entity);
    final component = _componentOf(entity, type);
    if (!_definition(type).hints.deletable) {
      throw AssistantRefusal('Every entity keeps its $type.');
    }
    _change(by, 'Remove $type from ${_name(entity)}', (run) {
      run(
        RemoveComponentCommand(
          entity: entity,
          component: component,
          sceneState: _state,
        ),
      );
    });
    return entity;
  }

  /// Whether the next step back is one [by] made.
  bool canUndo(String by) => switch (_scope.history.undoEntries.lastOrNull) {
    AssistantCommand(by: final who) => who == by,
    _ => false,
  };

  /// Whether the next step forward is one [by] made and took back itself.
  bool canRedo(String by) => switch (_scope.history.redoEntries.lastOrNull) {
    final AssistantCommand step => step.by == by && _takenBack.contains(step),
    _ => false,
  };

  /// Takes back the last step, when [by] made it. What it was.
  String undo(String by) {
    _needsEditable();
    final step = _scope.history.undoEntries.lastOrNull;
    if (step == null) throw const AssistantRefusal('Nothing to undo.');
    if (!canUndo(by)) {
      throw AssistantRefusal(
        'The last step is not yours: "${step.label}". Only its author takes '
        'it back.',
      );
    }
    _keepSelection(_scope.history.undo);
    _takenBack.add(step);
    return step.label;
  }

  /// Does again the step [by] last took back. What it was.
  String redo(String by) {
    _needsEditable();
    final step = _scope.history.redoEntries.lastOrNull;
    if (step == null) throw const AssistantRefusal('Nothing to redo.');
    if (!canRedo(by)) {
      throw AssistantRefusal(
        '"${step.label}" was taken back by the author, so it stays so.',
      );
    }
    _keepSelection(_scope.history.redo);
    _takenBack.remove(step);
    return step.label;
  }

  /// What is wrong with the open level by the game's rules: each rule's name
  /// and its problems.
  Map<String, List<String>> rulesBroken() {
    final rules = _scope.assistantRules;
    if (!_state.hasScene || !rules.any((r) => r.check != null)) return const {};
    final document = scene.document();
    return {
      for (final rule in rules)
        if (rule.check?.call(_scope, document) case final found?
            when found.isNotEmpty)
          rule.name: found,
    };
  }

  /// The level's weight, and the limits the game sets it.
  Map<String, Object?> size() => {
    ...BridgeSize.of(scene.document(), _scope.projectRoot).toJson(),
    if (_limits case final limits when limits.isNotEmpty)
      'limits': {
        for (final limit in limits) ...{
          'things': ?limit.things,
          'sceneBytes': ?limit.sceneBytes,
          'artBytes': ?limit.artBytes,
        },
      },
  };

  List<AssistantSizeLimits> get _limits => [
    for (final rule in _scope.assistantRules) ?rule.size,
  ];

  BridgeSize? _measured() => _limits.isEmpty || !_state.hasScene
      ? null
      : BridgeSize.of(scene.document(), _scope.projectRoot);

  /// Runs [body] as one step called [label] that [by] made. Every command it
  /// `run`s is applied; when it throws, when what came of it breaks a rule
  /// the level kept before, or when it makes the level heavier than the game
  /// allows, all of them are taken back.
  void _change(
    String by,
    String label,
    void Function(void Function(EditorCommand command, {bool applied}) run)
    body,
  ) {
    final before = {for (final found in rulesBroken().values) ...found};
    final weighed = _measured();
    final wasDirty = _state.isDirty.value;
    final done = <EditorCommand>[];
    try {
      body((command, {bool applied = false}) {
        if (!applied) command.redo();
        done.add(command);
      });
      if (done.isEmpty) return;
      final broken = [
        for (final MapEntry(key: whose, value: found) in rulesBroken().entries)
          for (final problem in found)
            if (!before.contains(problem)) '- $problem ($whose)',
        if (weighed != null)
          for (final limit in _limits)
            for (final over in _measured()!.over(limit, before: weighed))
              '- $over',
      ];
      if (broken.isNotEmpty) {
        throw AssistantRefusal(
          'Not done: it would break the rules of the game.\n'
          '${broken.join('\n')}',
        );
      }
    } on Object {
      _keepSelection(() {
        for (final command in done.reversed) {
          command.undo();
        }
      });
      if (!wasDirty) _state.markClean();
      rethrow;
    }
    _scope.history.pushApplied(
      AssistantCommand(
        by: by,
        command: CompositeCommand(label: label, commands: done),
      ),
    );
    _state
      ..markDirty()
      ..refresh();
    _scope.log.log('$by: $label.', source: 'assistant', category: 'scene');
  }

  /// Runs [change], which clears the selection, and selects again what is
  /// still there: the author may be looking at it.
  void _keepSelection(void Function() change) {
    final selected = _state.selectedEntity.value;
    change();
    if (selected == null) return;
    final live = _state.liveEntity(selected);
    if (live != null && _state.selectedEntity.value != live) {
      _state.selectEntity(live);
    }
  }

  void _needsEditable() {
    scene.needsScene();
    if (_plugin.whyNotEditable case final why?) throw AssistantRefusal(why);
  }

  void _needsUnlocked(Entity entity) {
    if (!_scope.view.isLockedIn(entity)) return;
    throw AssistantRefusal(
      '${_name(entity)} is locked by the author in the Hierarchy: ask them '
      'to unlock it.',
    );
  }

  /// The entity [ref] to put something under; null for the top level, which
  /// an empty name says.
  Entity? _parent(Object? ref) {
    if (ref == null || ref == '') return null;
    final parent = scene.find(ref);
    _needsUnlocked(parent);
    return parent;
  }

  static String _name(Entity e) => e.name ?? 'entity ${e.id}';

  void _axes(Object at, Vector3 into) {
    final values = switch (at) {
      {'x': final num x, 'y': final num y} => [
        x,
        y,
        if (at['z'] case final num z) z,
      ],
      [final num x, final num y] => [x, y],
      [final num x, final num y, final num z] => [x, y, z],
      _ => const <num>[],
    };
    if (values.isEmpty || values.any((v) => !v.isFinite)) {
      throw const AssistantRefusal(
        '"at" is where it goes: {"x": 0, "y": 0}, with a z in a 3-D level.',
      );
    }
    into.setValues(
      values[0].toDouble(),
      values[1].toDouble(),
      values.length > 2 ? values[2].toDouble() : 0,
    );
  }

  List<Component> _prefab(String id, Vector3 position) {
    for (final prefab in scene.prefabs) {
      if (prefab.id != id) continue;
      return _state.sceneMode.value == SceneMode.threeD
          ? Placement3D.posed(prefab, SurfacePoint(position, Placement3D.up))
          : prefab.build(Offset(position.x, position.y), prefab.defaultSize);
    }
    throw AssistantRefusal(
      'There is no prefab "$id" for this level. editor_component_types lists '
      'them.',
    );
  }

  (String, Map<String, Object?>) _component(Object? given) => switch (given) {
    {'type': final String type, 'fields': final Map<Object?, Object?> fields} =>
      (type, fields.cast<String, Object?>()),
    {'type': final String type} when !given.containsKey('fields') => (
      type,
      const {},
    ),
    final String type => (type, const {}),
    _ => throw const AssistantRefusal(
      'Each component is {"type": "SpriteComponent", "fields": {…}}.',
    ),
  };

  ComponentDefinition _definition(String type) =>
      scene.definitionOf(type) ??
      (throw AssistantRefusal(
        'There is no component "$type". editor_component_types lists them.',
      ));

  /// [definition], when the open level can have it.
  ComponentDefinition _usable(ComponentDefinition definition) {
    if (definition.hints.dimensions.allows(_state.editingMode)) {
      return definition;
    }
    throw AssistantRefusal(
      '${definition.type} is not for a '
      '${_state.editingMode == SceneMode.threeD ? '3-D' : '2-D'} level.',
    );
  }

  Component _componentOf(Entity entity, String type) {
    for (final c in entity.components) {
      if (!BridgeScene.isLink(c) && scene.typeOf(c) == type) return c;
    }
    throw AssistantRefusal(
      '${_name(entity)} has no $type. It has '
      '${[for (final c in entity.components)
        if (!BridgeScene.isLink(c)) ?scene.typeOf(c)].join(', ')}.',
    );
  }

  Map<FieldDefinition, Object?> _settled(
    ComponentDefinition definition,
    Map<String, Object?> fields,
    Object? Function(FieldDefinition field) now,
  ) {
    final settled = <FieldDefinition, Object?>{};
    for (final MapEntry(key: name, :value) in fields.entries) {
      final field = definition.fields.where((f) => f.name == name).firstOrNull;
      if (field == null) {
        throw AssistantRefusal(
          '${definition.type} has no field "$name". It has '
          '${definition.fields.map((f) => f.name).join(', ')}.',
        );
      }
      final checked = BridgeValues.settle(
        definition.type,
        field,
        value,
        now: now(field),
        hint: definition.hints.fields[name],
      );
      _needsFile(definition, field, checked, now(field));
      settled[field] = checked;
    }
    return settled;
  }

  /// A picture or sound that is not there shows as nothing: refused, with
  /// the path.
  void _needsFile(
    ComponentDefinition definition,
    FieldDefinition field,
    Object? value,
    Object? now,
  ) {
    if (field.kind is! AssetRefFieldType || value == now) return;
    if (value is! String || value.isEmpty || value.contains('://')) return;
    final path = value.replaceAll(r'\', '/');
    if (path.startsWith('/') ||
        path.contains(':') ||
        path.split('/').contains('..')) {
      throw AssistantRefusal(
        '${definition.type}.${field.name} is a file of the game, by its path '
        'from the project folder: "assets/…".',
      );
    }
    if (path.startsWith('assets/') &&
        !File('${_scope.projectRoot}/$path').existsSync()) {
      throw AssistantRefusal(
        '${definition.type}.${field.name}: there is no file $path.',
      );
    }
  }

  Map<String, dynamic> _merged(
    ComponentDefinition definition,
    Map<String, dynamic> base,
    Map<String, Object?> fields,
  ) {
    final was = (base['fields'] as Map?)?.cast<String, Object?>() ?? const {};
    return {
      ...base,
      'fields': {
        ...was,
        for (final MapEntry(key: field, :value) in _settled(
          definition,
          fields,
          (f) => was[f.name],
        ).entries)
          field.name: value,
      },
    };
  }
}
