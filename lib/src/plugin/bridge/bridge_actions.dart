import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart';

import '../../level_map/scope_level_maps.dart';
import '../../play/play_controller.dart';
import '../just_game_editor_plugin.dart';
import 'bridge_edits.dart';
import 'bridge_scene.dart';

/// What an assistant can ask of the editor, by name: the `do` of a request
/// ([run]). just_game_engine_cli's `just game mcp` has a tool for each.
@internal
final class BridgeActions {
  /// Acts on the level open in [plugin].
  BridgeActions(this.plugin) : _scene = BridgeScene(plugin);

  /// The editor.
  final JustGameEditorPlugin plugin;

  final BridgeScene _scene;
  late final BridgeEdits _edits = BridgeEdits(_scene);

  EditorScope get _scope => plugin.scope;

  /// Does [action] with [args] for the assistant called [by], and gives what
  /// came of it as plain JSON values. Throws an [AssistantRefusal] to say
  /// why not.
  Future<Object?> run(
    String by,
    String action,
    Map<String, Object?> args,
  ) async => switch (action) {
    'state' => _state(by),
    'entities' => _scene.list(
      name: _text(args, 'name'),
      component: _text(args, 'component'),
      under: args['under'],
      from: math.max(0, _whole(args, 'from') ?? 0),
    ),
    'entity' => _read(args['entity']),
    'component_types' => _scene.componentTypes(
      types: _texts(args, 'types'),
      search: _text(args, 'search'),
    ),
    'add_entity' => _changed(
      _edits.add(
        by,
        name: _text(args, 'name'),
        components: _list(args, 'components') ?? const [],
        prefabId: _text(args, 'prefab'),
        at: args['at'],
        parent: args['parent'],
      ),
    ),
    'remove_entity' => _done(() => _edits.remove(by, args['entity'])),
    'change_entity' => _changed(
      _edits.change(
        by,
        args['entity'],
        name: _text(args, 'name'),
        enabled: _flag(args, 'enabled'),
        moves: args.containsKey('parent') || args.containsKey('index'),
        parent: args.containsKey('parent')
            ? args['parent']
            : _parentOf(args['entity']),
        index: _whole(args, 'index'),
      ),
    ),
    'set_fields' => _changed(
      _edits.setFields(
        by,
        args['entity'],
        _needText(args, 'component'),
        _map(args, 'fields'),
      ),
    ),
    'add_component' => _changed(
      _edits.addComponent(
        by,
        args['entity'],
        _needText(args, 'component'),
        _map(args, 'fields'),
      ),
    ),
    'remove_component' => _changed(
      _edits.removeComponent(by, args['entity'], _needText(args, 'component')),
    ),
    'undo' => {'undone': _edits.undo(by), ..._after()},
    'redo' => {'redone': _edits.redo(by), ..._after()},
    'select' => _select(args['entity']),
    'open_scene' => await _open(_needText(args, 'scene')),
    'save' => await _save(by),
    'play' => _play(_needText(args, 'do')),
    'picture' => await _picture(_whole(args, 'width') ?? 1024),
    'game_rules' => _rules(),
    'game_tool' => await _gameTool(by, args),
    _ => throw AssistantRefusal(
      'This editor cannot "$action": it may be older than the just tool.',
    ),
  };

  Map<String, Object?> _state(String by) => {
    ..._scene.state(),
    'youCanUndo': _edits.canUndo(by),
    'youCanRedo': _edits.canRedo(by),
    if (_scope.sceneState.hasScene) ...{
      'size': _edits.size(),
      if (_edits.rulesBroken() case final broken when broken.isNotEmpty)
        'rulesBroken': broken,
    },
    'cannotEditNow': ?plugin.whyNotEditable,
  };

  Map<String, Object?> _read(Object? ref) {
    _scene.needsScene();
    return _scene.describe(_scene.find(ref));
  }

  Map<String, Object?> _after() => {
    'unsavedChanges': _scope.sceneState.isDirty.value,
    'nextUndo': ?_scope.history.undoEntries.lastOrNull?.label,
  };

  Map<String, Object?> _changed(Entity entity) => {
    'entity': _scene.describe(entity),
    ..._after(),
  };

  Map<String, Object?> _done(void Function() change) {
    change();
    return {'done': true, ..._after()};
  }

  Object? _parentOf(Object? ref) =>
      _scene.find(ref).getComponent<ParentComponent>()?.parentId;

  Map<String, Object?> _select(Object? ref) {
    _scene.needsScene();
    final entity = _scene.find(ref);
    _scope.sceneState
      ..clearMultiSelection()
      ..selectEntity(entity);
    plugin.focusOn(entity);
    return {'selected': BridgeScene.brief(entity)};
  }

  Future<Object?> _open(String name) async {
    final names = _scope.scenes.listSceneNames();
    if (!names.contains(name)) {
      throw AssistantRefusal(
        'There is no level "$name". There is ${names.join(', ')}.',
      );
    }
    final open = _scope.sceneState.activeScene.value;
    if (open?.name != name) {
      if (plugin.whyNotEditable case final why? when open != null) {
        throw AssistantRefusal(why);
      }
      if (open != null && _scope.sceneState.isDirty.value) {
        throw AssistantRefusal(
          '${open.name} has unsaved changes. Save it with editor_save, or ask '
          'the author.',
        );
      }
      // Which of the two to open is a question only the author answers.
      if (_scope.scenes.unsavedBackupOf(name) != null) {
        throw AssistantRefusal(
          '$name has a backup newer than its file: ask the author to open it '
          'and choose.',
        );
      }
      await plugin.openScene(name);
    }
    if (_scope.sceneState.activeScene.value?.name != name) {
      throw AssistantRefusal(
        '$name could not be opened: the editor\'s Console says why.',
      );
    }
    return _scene.state();
  }

  Future<Object?> _save(String by) async {
    _scene.needsScene();
    if (plugin.whyNotEditable case final why?) throw AssistantRefusal(why);
    final name = _scope.sceneState.activeScene.value!.name;
    if (!_scope.sceneState.isDirty.value && !_scope.mapDocs.hasDirty) {
      return {'saved': name, 'unsavedChanges': false, 'note': 'No changes.'};
    }
    if (!await plugin.saveScene()) {
      throw const AssistantRefusal(
        'The editor is opening or saving a level: try again in a moment.',
      );
    }
    _scope.log.log('$by: saved $name.', source: 'assistant', category: 'scene');
    return {
      'saved': name,
      'unsavedChanges': _scope.sceneState.isDirty.value,
      if (_edits.rulesBroken() case final broken when broken.isNotEmpty)
        'rulesBroken': broken,
    };
  }

  Object? _play(String what) {
    _scene.needsScene();
    final controller = plugin.playController;
    switch (what) {
      case 'play' when controller.state.value == EditorPlayState.stopped:
        if (plugin.whyNotEditable case final why?) throw AssistantRefusal(why);
        plugin.play();
      case 'play':
        plugin.play();
      case 'pause':
        plugin.pause();
      case 'stop':
        plugin.stop();
      default:
        throw const AssistantRefusal('"do" is play, pause or stop.');
    }
    return {'play': controller.state.value.name};
  }

  /// Until what the level shows has been read and drawn, or as long as is
  /// worth waiting: a sprite just added comes a moment later.
  Future<void> _drawn() async {
    final waited = Stopwatch()..start();
    while ((plugin.sceneIO.loading.isLoading ||
            plugin.spriteAssets.loads.pending > 0) &&
        waited.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    // One for the systems to take what arrived, one that shows it. A window
    // out of sight draws none.
    for (var i = 0; i < 2; i++) {
      await SchedulerBinding.instance.endOfFrame.timeout(
        const Duration(seconds: 1),
        onTimeout: () {},
      );
    }
  }

  Future<Object?> _picture(int width) async {
    await _drawn();
    final box = _scope.viewportCaptureKey.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.attached || box.size.isEmpty) {
      throw const AssistantRefusal(
        'The level is not on screen: ask the author to show the editor.',
      );
    }
    final wide = width.clamp(160, 1600);
    final image = await box.toImage(
      pixelRatio: math.min(2.0, wide / box.size.width),
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return {
        'png': base64Encode(data!.buffer.asUint8List()),
        'width': image.width,
        'height': image.height,
      };
    } finally {
      image.dispose();
    }
  }

  Map<String, Object?> _rules() {
    final rules = _scope.assistantRules;
    if (rules.isEmpty) {
      return {'rules': 'This game sets no rules of its own.'};
    }
    return {
      'rules': [
        for (final rule in rules)
          {
            'of': rule.name,
            'guide': ?rule.guide?.call(),
            'tools': [
              for (final tool in rule.tools)
                {
                  'name': tool.name,
                  'about': tool.description,
                  'takes': tool.inputs,
                },
            ],
          },
      ],
      if (_scope.sceneState.hasScene) ...{
        'size': _edits.size(),
        'brokenNow': _edits.rulesBroken(),
      },
    };
  }

  Future<Object?> _gameTool(String by, Map<String, Object?> args) async {
    final name = _needText(args, 'tool');
    final tools = [for (final rule in _scope.assistantRules) ...rule.tools];
    for (final tool in tools) {
      if (tool.name != name) continue;
      final given = _map(args, 'arguments');
      for (final key in given.keys) {
        if (tool.inputs.containsKey(key)) continue;
        throw AssistantRefusal(
          '$name takes ${tool.inputs.keys.join(', ')}, and no "$key".',
        );
      }
      if (!tool.readOnly) {
        if (plugin.whyNotEditable case final why?) throw AssistantRefusal(why);
      }
      final result = await tool.run(_scope, given);
      if (!tool.readOnly) {
        _scope.log.log('$by: $name.', source: 'assistant', category: 'scene');
      }
      // What it wrote is read again wherever the level shows it.
      if (result case {'files': final List<Object?> files}) {
        files.whereType<String>().forEach(plugin.reloadAsset);
      }
      return result;
    }
    throw AssistantRefusal(
      tools.isEmpty
          ? 'This game has no tools of its own.'
          : 'There is no "$name". There is '
                '${tools.map((t) => t.name).join(', ')}.',
    );
  }

  static T? _as<T>(Map<String, Object?> args, String key, String what) =>
      switch (args[key]) {
        null => null,
        final T value => value,
        _ => throw AssistantRefusal('"$key" is $what.'),
      };

  static String? _text(Map<String, Object?> args, String key) =>
      _as(args, key, 'text');

  static bool? _flag(Map<String, Object?> args, String key) =>
      _as(args, key, 'true or false');

  static int? _whole(Map<String, Object?> args, String key) =>
      _as<num>(args, key, 'a whole number')?.toInt();

  static List<Object?>? _list(Map<String, Object?> args, String key) =>
      _as(args, key, 'a list');

  static List<String>? _texts(Map<String, Object?> args, String key) {
    final list = _list(args, key);
    if (list == null || list.isEmpty) return null;
    return [
      for (final item in list)
        item is String
            ? item
            : throw AssistantRefusal('"$key" is a list of text.'),
    ];
  }

  static Map<String, Object?> _map(Map<String, Object?> args, String key) =>
      _as<Map<Object?, Object?>>(
        args,
        key,
        'an object',
      )?.cast<String, Object?>() ??
      const {};

  static String _needText(Map<String, Object?> args, String key) =>
      _text(args, key) ?? (throw AssistantRefusal('"$key" is needed.'));
}
