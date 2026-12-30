import 'dart:convert';

import 'package:flutter/foundation.dart' show internal;
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart';

import '../../play/play_controller.dart';
import '../../play/play_snapshot.dart';
import '../../problems/problem_scan.dart';
import '../just_game_editor_plugin.dart';
import 'bridge_values.dart';

/// Reads the open level for an assistant: what is open, the scene tree, an
/// entity's settings, the components there are. Changes nothing.
@internal
final class BridgeScene {
  /// Reads the level open in [plugin].
  BridgeScene(this.plugin);

  /// The editor.
  final JustGameEditorPlugin plugin;

  EditorScope get _scope => plugin.scope;
  World get _world => plugin.engine.world;

  /// The most entities one listing gives.
  static const int maxListed = 200;

  /// The entities the author made: not what a play-test spawned.
  Iterable<Entity> get entities =>
      _world.entities.where((e) => e.isAlive && !PlaySnapshot.isGenerated(e));

  /// Throws unless a level is open.
  void needsScene() {
    if (_scope.sceneState.hasScene) return;
    throw AssistantRefusal(
      'No level is open. Open one with editor_open_scene: '
      '${_scope.scenes.listSceneNames().join(', ')}.',
    );
  }

  /// What is open, selected, unsaved and next to undo.
  Map<String, Object?> state() {
    final scene = _scope.sceneState;
    final open = scene.activeScene.value;
    final history = _scope.history;
    return {
      'scene': open?.name,
      if (open != null) ...{
        'mode': scene.sceneMode.value == SceneMode.threeD ? '3d' : '2d',
        'entities': entities.length,
        'unsavedChanges': scene.isDirty.value,
        'selected': [for (final e in scene.selectedEntities) brief(e)],
        'problems': [
          for (final p in ProblemScan.of(_scope).problems.take(20))
            '${p.severity.name}: ${p.message}',
        ],
      },
      'scenes': _scope.scenes.listSceneNames(),
      'play': plugin.playController.state.value.name,
      'nextUndo': history.undoEntries.lastOrNull?.label,
      'units': scene.sceneMode.value == SceneMode.threeD
          ? 'metres; +Y is down'
          : 'pixels; +Y is down',
      if (_scope.assistantRules.isNotEmpty)
        'rules':
            'This game has rules for its levels '
            '(${[for (final r in _scope.assistantRules) r.name].join(', ')}): '
            'read editor_game_rules before changing anything.',
    };
  }

  /// The tree, or what of it [name] (part of a name), [component] (a type)
  /// and [under] (an entity) leave, from the [from]th.
  Map<String, Object?> list({
    String? name,
    String? component,
    Object? under,
    int from = 0,
  }) {
    needsScene();
    final top = under == null ? null : find(under);
    final wanted = name?.toLowerCase();
    final found = [
      for (final e in SceneCodec.inTreeOrder(
        entities.toList(),
        rootOrder: _scope.sceneState.rootOrder(_world),
      ))
        if (top == null || (e != top && _isUnder(e, top)))
          if (wanted == null || (e.name ?? '').toLowerCase().contains(wanted))
            if (component == null ||
                e.components.any((c) => typeOf(c) == component))
              e,
    ];
    final shown = found.skip(from).take(maxListed).toList();
    return {
      'total': found.length,
      if (from > 0) 'from': from,
      'entities': [
        for (final e in shown)
          {
            ...brief(e),
            'parent': ?_parentOf(e)?.name,
            if (!e.isActive) 'enabled': false,
            'at': ?_at(e),
            'components': [
              for (final c in e.components)
                if (typeOf(c) case final type? when !isLink(c)) type,
            ],
          },
      ],
      if (from + shown.length < found.length) 'more': from + shown.length,
    };
  }

  /// Everything about [entity] a scene file holds.
  Map<String, Object?> describe(Entity entity) => {
    ...brief(entity),
    'enabled': entity.isActive,
    'parent': ?_parentOf(entity)?.name,
    'children': [
      for (final id
          in entity.getComponent<ChildrenComponent>()?.childIds ??
              const <EntityId>[])
        if (_world.getEntity(id) case final child?) child.name ?? '#$id',
    ],
    if (_scope.isProtected(entity)) 'protected': true,
    if (_scope.view.isLockedIn(entity)) 'locked': true,
    'components': [
      for (final c in entity.components)
        if (!isLink(c))
          if (_scope.definitions.definitionFor(c) case final definition?)
            {
              'type': definition.type,
              'fields': {
                for (final f in definition.fields) f.name: f.encodeFrom(c),
              },
            },
    ],
  };

  /// The components an entity of the open level can have: a line each, or
  /// with [types] everything about those, or those [search] is in.
  Map<String, Object?> componentTypes({List<String>? types, String? search}) {
    final mode = _scope.sceneState.editingMode;
    final wanted = search?.toLowerCase();
    if (types != null) {
      return {
        'components': [
          for (final type in types)
            _describeType(
              definitionOf(type) ??
                  (throw AssistantRefusal(
                    'There is no component "$type". editor_component_types '
                    'with no arguments lists them.',
                  )),
            ),
        ],
      };
    }
    return {
      'components': [
        for (final d in _scope.definitions.definitions)
          if (d.hints.dimensions.allows(mode) && !_links.contains(d.type))
            if (wanted == null ||
                '${d.type} ${d.hints.name} ${d.hints.group} '
                        '${d.hints.description}'
                    .toLowerCase()
                    .contains(wanted))
              {
                'type': d.type,
                'group': ?d.hints.group,
                'about': ?d.hints.description,
              },
      ],
      'prefabs': [
        for (final p in prefabs)
          if (wanted == null ||
              '${p.id} ${p.name} ${p.category}'.toLowerCase().contains(wanted))
            {'id': p.id, 'name': p.name, 'about': ?p.description},
      ],
    };
  }

  /// The prefabs of components the open level can be given.
  List<PrefabDefinition> get prefabs {
    final space = _scope.sceneState.sceneMode.value == SceneMode.threeD;
    return [
      for (final prefab
          in space
              ? plugin.prefabsInSpace
              : [
                  for (final module in _scope.modules.withBuiltIns) ...[
                    ...module.prefabs,
                    ...module.sharedPrefabs,
                  ],
                ])
        if (prefab.instanceOf == null &&
            prefab.dimensions.allows(space ? SceneMode.threeD : SceneMode.twoD))
          prefab,
    ];
  }

  Map<String, Object?> _describeType(ComponentDefinition d) {
    final fresh = d.create();
    return {
      'type': d.type,
      'name': ?d.hints.name,
      'group': ?d.hints.group,
      'about': ?d.hints.description,
      if (!d.hints.deletable) 'cannotBeRemoved': true,
      'fields': [
        for (final f in d.fields)
          {
            ...BridgeValues.describe(f, hint: d.hints.fields[f.name]),
            'default': f.encodeFrom(fresh),
          },
      ],
    };
  }

  /// The definition saved as [type], when the bridge may use it.
  ComponentDefinition? definitionOf(String type) {
    if (_links.contains(type)) return null;
    for (final d in _scope.definitions.definitions) {
      if (d.type == type) return d;
    }
    return null;
  }

  /// The type [component] is saved as; null for one that is not saved.
  String? typeOf(Component component) =>
      _scope.definitions.definitionFor(component)?.type;

  /// The entity [ref] names: its name, or its id — a number, or `#12`.
  Entity find(Object? ref) {
    final named = [
      for (final e in entities)
        if (ref is String && e.name == ref) e,
    ];
    if (named.length == 1) return named.single;
    final id = switch (ref) {
      final num id => id.toInt(),
      final String text when named.isEmpty && text.startsWith('#') =>
        int.tryParse(text.substring(1)),
      _ => null,
    };
    if (id != null) {
      final entity = _world.getEntity(id);
      if (entity != null && entities.contains(entity)) return entity;
      throw AssistantRefusal('There is no entity with the id #$id.');
    }
    if (ref is! String || ref.trim().isEmpty) {
      throw const AssistantRefusal(
        'Say which entity: its name, or "#" and its id.',
      );
    }
    if (named.isNotEmpty) {
      throw AssistantRefusal(
        '${named.length} entities are called "$ref": use an id '
        '(${named.map((e) => '#${e.id}').join(', ')}).',
      );
    }
    final close = [
      for (final e in entities)
        if ((e.name ?? '').toLowerCase().contains(ref.toLowerCase())) e.name,
    ];
    throw AssistantRefusal(
      'There is no entity called "$ref".'
      '${close.isEmpty ? '' : ' There is ${close.take(8).join(', ')}.'}',
    );
  }

  /// The open level as a save would write it.
  Map<String, Object?> document() =>
      (jsonDecode(plugin.sceneIO.encodeCurrent()!) as Map)
          .cast<String, Object?>();

  /// [entity]'s id and name.
  static Map<String, Object?> brief(Entity entity) => {
    'id': entity.id,
    'name': entity.name,
  };

  Entity? _parentOf(Entity e) {
    final id = e.getComponent<ParentComponent>()?.parentId;
    return id == null ? null : _world.getEntity(id);
  }

  bool _isUnder(Entity e, Entity top) {
    for (var up = _parentOf(e); up != null; up = _parentOf(up)) {
      if (up == top) return true;
    }
    return false;
  }

  static List<num>? _at(Entity e) {
    final p = e.getComponent<TransformComponent>()?.position;
    num short(double v) => (v * 100).roundToDouble() / 100;
    return p == null ? null : [short(p.x), short(p.y), short(p.z)];
  }

  /// Who is under whom, which the tree keeps itself.
  static const Set<String> _links = {'ParentComponent', 'ChildrenComponent'};

  /// Whether [component] is one of those.
  static bool isLink(Component component) =>
      component is ParentComponent || component is ChildrenComponent;

  /// Whether a play-test is on.
  bool get isPlaying =>
      plugin.playController.state.value != EditorPlayState.stopped;
}
