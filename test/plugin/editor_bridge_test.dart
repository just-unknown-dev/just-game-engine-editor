// The assistant bridge: who is let in, what an assistant can do to the open
// level, and that each change is a step of the editor's own history.
//
// The editor is a real one on a project in a temporary folder; the assistant
// is a socket, as `just game mcp` opens one.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_game_engine_editor/src/plugin/bridge/editor_bridge.dart';
import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import '../support/memory_settings_store.dart';
import '../support/real_io.dart';

/// An assistant connected to the bridge.
class _Assistant {
  _Assistant(this._socket) {
    utf8.decoder
        .bind(_socket)
        .transform(const LineSplitter())
        .listen(
          (line) {
            final json = jsonDecode(line) as Map<String, Object?>;
            _asked.remove(json['id'])?.complete(json);
          },
          onDone: _gone.complete,
          onError: (_) {},
        );
  }

  static Future<_Assistant> connect(EditorBridgeAddress address) async =>
      _Assistant(
        await Socket.connect(InternetAddress.loopbackIPv4, address.port),
      );

  final Socket _socket;
  final Map<Object?, Completer<Map<String, Object?>>> _asked = {};
  final Completer<void> _gone = Completer();
  int _id = 0;

  Future<void> get gone => _gone.future.timeout(ioTimeout);

  Future<Map<String, Object?>> say(Map<String, Object?> request) {
    final id = ++_id;
    final answer = _asked[id] = Completer();
    _socket.write('${jsonEncode({'id': id, ...request})}\n');
    return answer.future.timeout(ioTimeout);
  }

  Future<Map<String, Object?>> hello(String token, {String name = 'Claude'}) =>
      say({'do': 'hello', 'token': token, 'client': name, 'protocol': 1});

  /// What came of [action]; fails the test when it was refused.
  Future<Map<String, Object?>> ask(
    String action, [
    Map<String, Object?> args = const {},
  ]) async {
    final answer = await say({'do': action, 'args': args});
    expect(answer['error'], isNull, reason: '$action $args');
    return answer['ok']! as Map<String, Object?>;
  }

  /// Why [action] was refused; fails the test when it was not.
  Future<String> refused(
    String action, [
    Map<String, Object?> args = const {},
  ]) async {
    final answer = await say({'do': action, 'args': args});
    expect(answer['error'], isNotNull, reason: '$action $args was done');
    return answer['error']! as String;
  }

  void leave() => _socket.destroy();
}

/// A game with rules: no entity called "Whale", at most six things, and a
/// tool of its own.
class _Rules extends EditorModule {
  @override
  String get id => 'test.rules';

  @override
  String get name => 'Rules';

  /// The files it was told have changed.
  final List<String> changed = [];

  @override
  void onAssetChanged(String path) => changed.add(path);

  @override
  AssistantRules get assistantRules => AssistantRules(
    name: 'Desert',
    guide: () => '# Desert\n\nNo whales.',
    check: (scope, scene) => [
      for (final entity in scene['entities']! as List)
        if ((entity as Map)['name'] == 'Whale')
          'A whale does not belong in the desert.',
    ],
    size: const AssistantSizeLimits(things: 6),
    tools: [
      AssistantTool(
        name: 'greet',
        description: 'Says hello.',
        inputs: const {'who': 'Whom to greet.'},
        readOnly: true,
        run: (scope, args) => args['who'] == null
            ? throw const AssistantRefusal('Greet whom?')
            : {'said': 'Hello ${args['who']}'},
      ),
      AssistantTool(
        name: 'paint',
        description: 'Paints a dune.',
        run: (scope, args) => {
          'files': ['assets/dune.png'],
          'png': 'aGk=',
        },
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Engine engine;
  late EditorScope scope;
  late JustGameEditorPlugin plugin;
  late EditorBridge bridge;

  File addressFile() => File('${root.path}/${EditorBridgeAddress.path}');
  EditorBridgeAddress address() =>
      EditorBridgeAddress.decode(addressFile().readAsStringSync())!;

  Future<void> open({List<EditorModule> modules = const []}) async {
    root = Directory.systemTemp.createTempSync('editor_bridge_');
    final store = SceneStore(
      root: '${root.path}/assets/scenes',
      codec: SceneCodec(BuiltInComponents.registry()),
    );
    for (final name in ['level_01', 'level_02']) {
      await store.writeInitialFiles(name);
    }
    engine = Engine();
    await engine.initialize();
    scope = EditorScope(
      builtIns: const [BuiltInEditorModule.new],
      engine: engine,
      scenesRoot: '${root.path}/assets/scenes',
      projectRoot: root.path,
      settingsStore: MemorySettingsStore(),
      modules: modules,
    );
    plugin = JustGameEditorPlugin(engine: engine, scope: scope);
    await plugin.attach(plugin.engine);
    await plugin.openScene('level_01');
    plugin.setVisible(true);
    bridge = EditorBridge.followIn(plugin, root.path);
  }

  Future<void> letIn(bool on) async {
    await scope.prefs.set(EditorBridge.enabled, on);
    await bridge.settled;
  }

  Future<_Assistant> assistant({String name = 'Claude'}) async {
    if (!addressFile().existsSync()) await letIn(true);
    final it = await _Assistant.connect(address());
    addTearDown(it.leave);
    expect((await it.hello(address().token, name: name))['ok'], isNotNull);
    return it;
  }

  tearDown(() async {
    bridge.dispose();
    plugin.playController.stop();
    plugin.dispose();
    scope.dispose();
    engine.dispose();
    await deleteWhenFree(root);
  });

  Entity? named(String name) => engine.world.findEntityByName(name);
  T shapeOf<T extends RenderableComponent>(String name) =>
      named(name)!.getComponent<RenderableComponent>()! as T;

  group('who is let in', () {
    setUp(open);

    test('nobody, until the author switches it on', () async {
      await bridge.settled;
      expect(plugin.assistants.value, isNull);
      expect(addressFile().existsSync(), isFalse);

      await letIn(true);
      expect(plugin.assistants.value, isEmpty);
      expect(address().pid, pid);
      expect(address().token.length, greaterThanOrEqualTo(40));
    }, timeout: bootTimeout);

    test('only one with the secret of this run', () async {
      await letIn(true);
      final before = address().token;
      for (final token in ['', 'wrong', '${before}x', before.substring(1)]) {
        final it = await _Assistant.connect(address());
        expect((await it.hello(token))['error'], isNotNull, reason: token);
        await it.gone;
      }
      // Nor one that skips the greeting.
      final rude = await _Assistant.connect(address());
      expect((await rude.say({'do': 'state'}))['error'], isNotNull);
      await rude.gone;
      expect(plugin.assistants.value, isEmpty);

      await letIn(false);
      await letIn(true);
      expect(address().token, isNot(before));
    }, timeout: bootTimeout);

    test('one that greets is shown by name, until it leaves', () async {
      final it = await assistant(name: 'Claude Code');
      expect(plugin.assistants.value, ['Claude Code']);
      it.leave();
      await waitUntil(
        () => plugin.assistants.value!.isEmpty,
        what: 'the assistant to be gone',
      );
    }, timeout: bootTimeout);

    test(
      'switching it off disconnects at once and takes the address away',
      () async {
        final it = await assistant();
        await letIn(false);
        await it.gone;
        expect(plugin.assistants.value, isNull);
        expect(addressFile().existsSync(), isFalse);
      },
      timeout: bootTimeout,
    );

    test('settings from someone else cannot switch it on', () {
      final exported = OverlaySettingsStore.export(
        const OverlayUiSettings.defaults(),
      );
      expect(exported, isNot(contains('assistants')));
    }, timeout: bootTimeout);

    test('one that floods it is closed', () async {
      await letIn(true);
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        address().port,
      );
      addTearDown(socket.destroy);
      final gone = Completer<void>();
      socket.listen((_) {}, onDone: gone.complete, onError: (_) {});
      unawaited(socket.done.then((_) {}, onError: (_) {}));
      final piece = List.filled(1 << 20, 65);
      for (var i = 0; i < 6 && !gone.isCompleted; i++) {
        socket.add(piece);
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await waitUntil(
        () =>
            gone.isCompleted ||
            plugin.assistants.value != null && plugin.assistants.value!.isEmpty,
        what: 'it to be closed',
      );
      expect(plugin.assistants.value, isEmpty);
    }, timeout: bootTimeout);
  });

  group('changing the level', () {
    setUp(open);

    test('an entity is added, changed, undone and saved', () async {
      final it = await assistant();
      final added = await it.ask('add_entity', {
        'name': 'Lamp',
        'at': {'x': 10, 'y': 20},
        'components': [
          {
            'type': 'Rectangle2DComponent',
            'fields': {'width': 30, 'height': 12},
          },
        ],
      });
      expect((added['entity']! as Map)['name'], 'Lamp');
      expect(added['nextUndo'], 'Add Lamp (Claude)');
      final lamp = named('Lamp')!;
      expect(lamp.getComponent<TransformComponent>()!.position.x, 10);
      expect(scope.sceneState.isDirty.value, isTrue);
      expect(scope.history.undoEntries.single, isA<AssistantCommand>());

      await it.ask('set_fields', {
        'entity': 'Lamp',
        'component': 'Rectangle2DComponent',
        'fields': {'width': 44},
      });
      Rectangle2DComponent shape() => shapeOf<Rectangle2DComponent>('Lamp');
      expect(shape().width, 44);
      expect(shape().height, 12, reason: 'left as it was');

      expect((await it.ask('undo'))['undone'], contains('width'));
      expect(shape().width, 30);
      expect((await it.ask('save'))['unsavedChanges'], isFalse);
      final saved = File(
        '${root.path}/assets/scenes/level_01.scene.json',
      ).readAsStringSync();
      expect(saved, contains('"Lamp"'));
      expect(saved, contains('30'));

      // Nothing new to save: the file is left alone.
      final file = File('${root.path}/assets/scenes/level_01.scene.json')
        ..writeAsStringSync('$saved ');
      expect((await it.ask('save'))['note'], 'No changes.');
      expect(file.readAsStringSync(), '$saved ');

      // The author's own Ctrl+Z.
      scope.history.undo();
      expect(named('Lamp'), isNull);
    }, timeout: bootTimeout);

    test('several fields at once are one step', () async {
      final it = await assistant();
      await it.ask('add_entity', {'name': 'Box'});
      final depth = scope.history.undoDepth;
      await it.ask('set_fields', {
        'entity': 'Box',
        'component': 'TransformComponent',
        'fields': {
          'position': {'x': 5},
          'scale': {'x': 2, 'y': 2},
        },
      });
      expect(scope.history.undoDepth, depth + 1);
      final t = named('Box')!.getComponent<TransformComponent>()!;
      expect((t.position.x, t.position.y, t.scale.x), (5, 0, 2));
      scope.history.undo();
      expect((t.position.x, t.scale.x), (0, 1));
    }, timeout: bootTimeout);

    test('a wrong value changes nothing, and the answer says what would '
        'do', () async {
      final it = await assistant();
      await it.ask('add_entity', {
        'name': 'Box',
        'components': [
          {'type': 'Rectangle2DComponent'},
        ],
      });
      final depth = scope.history.undoDepth;
      Future<String> set(String component, Map<String, Object?> fields) =>
          it.refused('set_fields', {
            'entity': 'Box',
            'component': component,
            'fields': fields,
          });
      expect(
        await set('Rectangle2DComponent', {'width': 'wide'}),
        contains('must be a number'),
      );
      expect(
        await set('Rectangle2DComponent', {'widht': 3}),
        contains('has no field "widht"'),
      );
      expect(
        await set('TransformComponent', {
          'position': {'q': 3},
        }),
        contains('no "q"'),
      );
      expect(
        await set('SpriteComponent', {'x': 3}),
        contains('has no SpriteComponent'),
      );
      // The good one beside a wrong one is not set either.
      await set('Rectangle2DComponent', {'width': 77, 'height': null});
      expect(shapeOf<Rectangle2DComponent>('Box').width, isNot(77));
      expect(scope.history.undoDepth, depth);
      expect(
        await it.refused('entity', {'entity': 'Bax'}),
        contains('no entity called'),
      );
      expect(
        await it.refused('add_entity', {'name': 'Box'}),
        contains('already'),
      );
      expect(await it.refused('dance'), contains('cannot "dance"'));
    }, timeout: bootTimeout);

    test('components come and go, entities are renamed, put under one '
        'another and deleted, each a step back', () async {
      final it = await assistant();
      await it.ask('add_entity', {'name': 'Tree'});
      await it.ask('add_entity', {'name': 'Bird', 'parent': 'Tree'});
      await it.ask('add_component', {
        'entity': 'Bird',
        'component': 'Circle2DComponent',
        'fields': {'radius': 6},
      });
      expect(shapeOf<Circle2DComponent>('Bird').radius, 6);
      expect(
        await it.refused('add_component', {
          'entity': 'Bird',
          'component': 'Circle2DComponent',
        }),
        contains('already'),
      );
      await it.ask('change_entity', {
        'entity': 'Bird',
        'name': 'Owl',
        'parent': '',
        'enabled': false,
      });
      final owl = named('Owl')!;
      expect(owl.isActive, isFalse);
      expect(owl.getComponent<ParentComponent>()?.parentId, isNull);
      expect(
        await it.refused('change_entity', {'entity': 'Tree', 'parent': 'Tree'}),
        contains('under itself'),
      );
      await it.ask('remove_component', {
        'entity': 'Owl',
        'component': 'Circle2DComponent',
      });
      expect(owl.hasComponent<RenderableComponent>(), isFalse);
      expect(
        await it.refused('remove_component', {
          'entity': 'Owl',
          'component': 'TransformComponent',
        }),
        contains('keeps its'),
      );
      await it.ask('remove_entity', {'entity': 'Tree'});
      expect(named('Tree'), isNull);
      for (var i = 0; i < 3; i++) {
        await it.ask('undo');
      }
      expect(named('Tree'), isNotNull);
      expect(named('Bird')!.isActive, isTrue);
      expect(
        named('Bird')!.getComponent<ParentComponent>()!.parentId,
        named('Tree')!.id,
      );
      expect((await it.ask('redo'))['redone'], startsWith('Change Bird'));
      expect(named('Owl'), isNotNull);
    }, timeout: bootTimeout);

    test('an assistant takes back only its own steps', () async {
      final it = await assistant();
      await it.ask('add_entity', {'name': 'Lamp'});
      plugin.entities.renameEntity(named('Lamp')!, 'Lantern');
      expect(await it.refused('undo'), contains('not yours'));
      // Nor does it bring back what the author took back.
      scope.history.undo();
      expect(named('Lamp'), isNotNull);
      expect(await it.refused('redo'), contains('taken back by the author'));
      final other = await assistant(name: 'Copilot');
      expect(await other.refused('undo'), contains('not yours'));
      await it.ask('undo');
      expect(named('Lamp'), isNull);
    }, timeout: bootTimeout);

    test('not while a play-test runs, nor what the author locked', () async {
      final it = await assistant();
      await it.ask('add_entity', {'name': 'Lamp'});
      await it.ask('play', {'do': 'play'});
      expect(
        await it.refused('add_entity', {'name': 'More'}),
        contains('play-test is on'),
      );
      expect((await it.ask('state'))['cannotEditNow'], isNotNull);
      await it.ask('play', {'do': 'stop'});
      scope.view.locked.value = {named('Lamp')!.id};
      expect(
        await it.refused('remove_entity', {'entity': 'Lamp'}),
        contains('locked by the author'),
      );
    }, timeout: bootTimeout);

    test('another level opens only once this one is saved', () async {
      final it = await assistant();
      await it.ask('add_entity', {'name': 'Lamp'});
      expect(
        await it.refused('open_scene', {'scene': 'level_02'}),
        contains('unsaved changes'),
      );
      expect(
        await it.refused('open_scene', {'scene': 'level_9'}),
        contains('level_01, level_02'),
      );
      await it.ask('save');
      expect(
        (await it.ask('open_scene', {'scene': 'level_02'}))['scene'],
        'level_02',
      );
      expect(named('Lamp'), isNull);
    }, timeout: bootTimeout);

    test('a file that is not there, or not the game\'s, is refused', () async {
      final it = await assistant();
      await it.ask('add_entity', {
        'name': 'Hero',
        'components': [
          {'type': 'SpriteComponent'},
        ],
      });
      final sprite = scope.definitions.definitionFor(
        named('Hero')!.getComponent<SpriteComponent>()!,
      )!;
      final field = sprite.fields
          .firstWhere((f) => f.kind is AssetRefFieldType)
          .name;
      for (final path in [
        'assets/none.png',
        '../secret.png',
        r'C:\pictures\a.png',
        '/etc/a.png',
      ]) {
        await it.refused('set_fields', {
          'entity': 'Hero',
          'component': 'SpriteComponent',
          'fields': {field: path},
        });
      }
    }, timeout: bootTimeout);

    test('reading: the level, its tree, one entity, the components', () async {
      final it = await assistant();
      await it.ask('add_entity', {'name': 'Tree'});
      await it.ask('add_entity', {
        'name': 'Bird',
        'parent': 'Tree',
        'components': ['Circle2DComponent'],
      });
      final state = await it.ask('state');
      expect(state['scene'], 'level_01');
      expect(state['mode'], '2d');
      expect(state['youCanUndo'], isTrue);
      expect((state['size']! as Map)['things'], state['entities']);

      final birds = await it.ask('entities', {
        'component': 'Circle2DComponent',
      });
      expect(birds['total'], 1);
      final bird = (birds['entities']! as List).single as Map;
      expect((bird['name'], bird['parent']), ('Bird', 'Tree'));
      expect((await it.ask('entities', {'under': 'Tree'}))['total'], 1);

      final one = await it.ask('entity', {'entity': '#${bird['id']}'});
      expect(one['components'], hasLength(2));

      final types = await it.ask('component_types');
      expect(types['components'], hasLength(greaterThan(30)));
      expect(types['prefabs'], isNotEmpty);
      final circle =
          ((await it.ask('component_types', {
                        'types': ['Circle2DComponent'],
                      }))['components']!
                      as List)
                  .single
              as Map;
      expect([
        for (final f in circle['fields'] as List) (f as Map)['name'],
      ], contains('radius'));
    }, timeout: bootTimeout);

    test('every prefab a level offers can be added and undone', () async {
      final it = await assistant();
      final offered = (await it.ask('component_types'))['prefabs']! as List;
      for (final prefab in offered) {
        final id = (prefab as Map)['id'] as String;
        final count = engine.world.entities.length;
        final made = await it.ask('add_entity', {
          'prefab': id,
          'at': {'x': 64, 'y': 32},
        });
        expect(engine.world.entities.length, count + 1, reason: id);
        expect((made['entity']! as Map)['components'], isNotEmpty);
        await it.ask('undo');
        expect(engine.world.entities.length, count, reason: id);
      }
    }, timeout: bootTimeout);

    test(
      'every component that can be added takes its own values back',
      () async {
        final it = await assistant();
        final types = [
          for (final c
              in (await it.ask('component_types'))['components']! as List)
            (c as Map)['type'] as String,
        ];
        final wrong = <String>[];
        for (final type in types) {
          if (type == 'TransformComponent') continue;
          await it.ask('add_entity', {
            'name': 'One',
            'components': [type],
          });
          final entity = await it.ask('entity', {'entity': 'One'});
          final fields =
              (entity['components']! as List)
                      .cast<Map<String, Object?>>()
                      .firstWhere((c) => c['type'] == type)['fields']!
                  as Map;
          final described =
              ((await it.ask('component_types', {
                            'types': [type],
                          }))['components']!
                          as List)
                      .single
                  as Map;
          for (final f in (described['fields'] as List).cast<Map>()) {
            if (f['readOnly'] == true) continue;
            final value = fields[f['name']];
            if (value == null) continue;
            final answer = await it.say({
              'do': 'set_fields',
              'args': {
                'entity': 'One',
                'component': type,
                'fields': {f['name']: value},
              },
            });
            if (answer['error'] case final why?) wrong.add('$why');
          }
          await it.ask('remove_entity', {'entity': 'One'});
        }
        expect(wrong, isEmpty);
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  });

  group("a game's rules", () {
    late _Rules module;
    setUp(() => open(modules: [module = _Rules()]));

    test('are read, and a change that breaks one leaves no trace', () async {
      final it = await assistant();
      final rules = await it.ask('game_rules');
      expect('${rules['rules']}', contains('No whales.'));
      expect('${rules['rules']}', contains('greet'));
      expect((await it.ask('state'))['rules'], contains('Desert'));

      final depth = scope.history.undoDepth;
      final dirty = scope.sceneState.isDirty.value;
      final why = await it.refused('add_entity', {'name': 'Whale'});
      expect(why, contains('A whale does not belong in the desert.'));
      expect(named('Whale'), isNull);
      expect(scope.history.undoDepth, depth);
      expect(scope.sceneState.isDirty.value, dirty);

      await it.ask('add_entity', {'name': 'Camel'});
      await it.refused('change_entity', {'entity': 'Camel', 'name': 'Whale'});
      expect(named('Camel'), isNotNull);
    }, timeout: bootTimeout);

    test('one the author broke already does not stop other work', () async {
      final it = await assistant();
      engine.world.createEntityWithComponents([
        TransformComponent(),
      ], name: 'Whale');
      await it.ask('add_entity', {'name': 'Camel'});
      expect('${(await it.ask('state'))['rulesBroken']}', contains('whale'));
    }, timeout: bootTimeout);

    test('a level grows no heavier than the game allows', () async {
      final it = await assistant();
      final had = engine.world.entities.length;
      for (var i = had; i < 6; i++) {
        await it.ask('add_entity', {'name': 'Dune $i'});
      }
      expect(
        await it.refused('add_entity', {'name': 'Dune 9'}),
        contains('it may have 6'),
      );
      expect(engine.world.entities.length, 6);
      // Moving what is there is no heavier.
      await it.ask('change_entity', {'entity': 'Dune 5', 'enabled': false});
    }, timeout: bootTimeout);

    test('what its tools write is read again, and what they show is passed '
        'on', () async {
      final it = await assistant();
      final painted = await it.ask('game_tool', {'tool': 'paint'});
      expect(painted['png'], 'aGk=');
      expect(module.changed, ['assets/dune.png']);

      // One that writes waits for the play-test to end, one that looks not.
      await it.ask('play', {'do': 'play'});
      expect(
        await it.refused('game_tool', {'tool': 'paint'}),
        contains('play-test'),
      );
      await it.ask('game_tool', {
        'tool': 'greet',
        'arguments': {'who': 'Camel'},
      });
      expect(module.changed, hasLength(1));
      await it.ask('play', {'do': 'stop'});
    }, timeout: bootTimeout);

    test('its own tools run, and say why when they do not', () async {
      final it = await assistant();
      final said = await it.ask('game_tool', {
        'tool': 'greet',
        'arguments': {'who': 'Camel'},
      });
      expect(said['said'], 'Hello Camel');
      expect(await it.refused('game_tool', {'tool': 'greet'}), 'Greet whom?');
      expect(
        await it.refused('game_tool', {
          'tool': 'greet',
          'arguments': {'whom': 'Camel'},
        }),
        contains('no "whom"'),
      );
      expect(
        await it.refused('game_tool', {'tool': 'sing'}),
        contains('greet'),
      );
    }, timeout: bootTimeout);
  });
}
