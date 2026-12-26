// The Profiler: frames kept, a frame looked at, what each piece cost, a
// recording saved and compared, and a game that runs somewhere else.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_game_engine_editor/src/docks/docks.dart';
import 'package:just_game_engine_editor/src/plugin/built_in_docks.dart';
import 'package:just_game_engine/just_game_engine.dart';

import '../support/real_io.dart';
import '../support/test_scope.dart';

const _system = 1 << 16;

/// A frame of one step taking [ms], with [systems] in it one after another.
ProfileFrame _frame(
  int n,
  double ms, {
  Map<String, double> systems = const {},
  double? ui,
  double? raster,
  bool paused = false,
}) {
  var at = 0.0;
  final names = [ProfileFrame.step, ProfileFrame.everyFrame, ...systems.keys];
  int us(double ms) => (ms * 1000).round();
  final spans = [
    if (!paused) ...[0, 0, us(ms), 0],
    for (final e in systems.entries) ...[
      names.indexOf(e.key),
      us(at),
      us((at += e.value) - (at - e.value)),
      1 | _system,
    ],
    if (!paused) ...[1, us(ms), 0, 0],
  ];
  return ProfileCapture.framesFromJson({
    'names': names,
    'frames': [
      {
        'n': n,
        't': n * 16667,
        'ui': ui,
        'raster': raster,
        'count': {'Entities': 7},
        'spans': base64Encode(Uint8List.sublistView(Int32List.fromList(spans))),
      },
    ],
  }).single;
}

final class _Busy extends System {
  @override
  List<Type> get requiredComponents => const [];

  @override
  void update(double deltaTime) {
    final clock = Stopwatch()..start();
    while (clock.elapsedMicroseconds < 200) {}
  }
}

/// The VM service of a program with [engines] in it, as far as the
/// Profiler asks it.
Future<({int port, Future<void> Function() close})> _serve(
  List<Engine> engines,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final open = <WebSocket>[];
  server.transform(WebSocketTransformer()).listen((socket) {
    open.add(socket);
    socket.listen((message) async {
      final ask = jsonDecode(message as String) as Map<String, Object?>;
      final params = (ask['params']! as Map).cast<String, Object?>();
      Object? result;
      switch (ask['method']) {
        case 'getVM':
          result = {
            'isolates': [
              {'id': 'isolates/0'},
              {'id': 'isolates/1'},
            ],
          };
        case 'getIsolate' when params['isolateId'] == 'isolates/0':
          result = {
            'extensionRPCs': <String>['ext.flutter.reassemble'],
          };
        case 'getIsolate':
          result = {
            'extensionRPCs': [
              for (var i = 0; i < engines.length; i++)
                '${ProfilerService.extensionPrefix}$i',
            ],
          };
        case final String method
            when method.startsWith(ProfilerService.extensionPrefix):
          final engine =
              engines[int.parse(
                method.substring(ProfilerService.extensionPrefix.length),
              )];
          result = await engine.profilerService.handle(
            params['ask']! as String,
            params.cast(),
          );
      }
      socket.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': ask['id'],
          if (result == null)
            'error': {'code': -32601, 'message': 'Method not found'}
          else
            'result': result,
        }),
      );
    });
  });
  return (
    port: server.port,
    close: () async {
      for (final socket in open) {
        await socket.close();
      }
      await server.close(force: true);
    },
  );
}

Future<Engine> _engine() async {
  final engine = Engine(
    config: const EngineConfig(defaultSystems: DefaultSystems.headless),
  );
  await engine.initialize();
  addTearDown(engine.dispose);
  return engine;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('in an editor', () {
    test("it gets each frame of a play-test, not the debugger's few samples "
        'a second, and none while a level is edited', () async {
      final engine = await _engine();
      final plugin = JustGameEditorPlugin(engine: engine);
      await plugin.attach(plugin.engine);
      addTearDown(plugin.dispose);
      final capture = BuiltInDocks.profilerOf(plugin).capture;
      var now = 0;
      void frames(int count) {
        for (var i = 0; i < count; i++) {
          engine.gameLoop.tick(Duration(microseconds: 16667 * ++now));
          plugin.update(1 / 60);
        }
      }

      engine.start();
      frames(5);
      expect(capture.samples, isEmpty, reason: 'edited, not played');

      plugin.play();
      frames(6);
      expect(capture.samples.length, inInclusiveRange(4, 6));
      expect(capture.samples.every((f) => f.steps > 0), isTrue);

      capture.paused = true;
      final before = capture.samples.length;
      frames(3);
      expect(capture.samples, hasLength(before), reason: 'paused');
      capture.paused = false;
      frames(1);
      expect(capture.samples.length, greaterThan(before + 2));

      BuiltInDocks.profilerOf(plugin).clear();
      frames(2);
      expect(capture.samples.length, lessThanOrEqualTo(2));
    }, timeout: bootTimeout);

    test("it is the editor's: one of it, let go with the editor", () async {
      final engine = await _engine();
      final plugin = JustGameEditorPlugin(engine: engine);
      await plugin.attach(plugin.engine);
      final session = BuiltInDocks.profilerOf(plugin);
      expect(BuiltInDocks.profilerOf(plugin), same(session));
      BuiltInDocks.captureFrame(plugin);
      expect(engine.profiler.isRecording, isTrue);

      plugin.dispose();
      expect(engine.profiler.isRecording, isFalse);
      expect(
        () => session.capture.addListener(() {}),
        throwsFlutterError,
        reason: 'disposed with the editor',
      );
      // A frame after: fed to nothing, and nothing made again.
      BuiltInDocks.captureFrame(plugin);
      expect(engine.profiler.isRecording, isFalse);
    }, timeout: bootTimeout);
  });

  group('the frames', () {
    test('it keeps the last of them, once each', () {
      final capture = FrameCapture(capacity: 3);
      for (var i = 1; i <= 5; i++) {
        capture
          ..add([_frame(i, 99)])
          ..add([_frame(i, i.toDouble())]); // the same frame, now complete
      }
      expect([for (final s in capture.samples) s.number], [3, 4, 5]);
      expect(capture.worstMs, 5);
      expect(capture.averageMs, 4);
      capture.add([_frame(6, 1, paused: true)]);
      expect(capture.samples.last.number, 5, reason: 'the game stood still');
    });

    test("it asks again for those whose threads' times come later", () {
      final capture = FrameCapture();
      expect(capture.wanted, 0);
      capture.add([
        _frame(1, 1, raster: 2),
        _frame(2, 1, raster: 2),
        _frame(3, 1),
        _frame(4, 1),
      ]);
      expect(capture.wanted, 3);
      capture.add([_frame(3, 1, raster: 2), _frame(4, 1, raster: 2)]);
      expect(capture.samples, hasLength(4));
      expect(capture.wanted, 5);
    });

    test('looking at a frame pauses; resuming follows the newest again', () {
      final capture = FrameCapture();
      var notified = 0;
      capture.addListener(() => notified++);
      for (var i = 1; i <= 4; i++) {
        capture.add([_frame(i, 10)]);
      }
      capture.select(1);
      expect(capture.paused, isTrue);
      expect(capture.selected!.number, 2);
      capture.add([_frame(5, 10)]);
      expect(capture.samples, hasLength(4), reason: 'held still');

      capture.paused = false;
      capture.add([_frame(6, 10)]);
      expect(capture.selectedIndex, isNull);
      expect(capture.selected!.number, 6);
      expect(notified, greaterThan(5));
    });

    test('over budget: of whichever measure, by whichever budget', () {
      final capture = FrameCapture()
        ..add([
          _frame(1, 10, raster: 3),
          _frame(2, 20, raster: 30, systems: {'AI': 18}),
          _frame(3, 40, systems: {'AI': 2}),
        ]);
      expect(capture.spikes, 2, reason: '60 fps: 16.7 ms');
      capture.budgetMs = 1000 / 30;
      expect(capture.spikes, 1);
      capture
        ..budgetMs = 1000 / 60
        ..measure = FrameMeasure.raster;
      expect(capture.spikes, 1);
      expect(capture.averageMs, 16.5, reason: 'of those that are known');
      capture.piece = 'AI';
      expect(capture.spikes, 1);
      expect(capture.worstMs, 18);
      capture.measure = FrameMeasure.engine;
      expect(capture.piece, isNull);
    });

    test('pieces: average, worst and share over the window', () {
      final capture = FrameCapture()
        ..add([
          _frame(1, 5, systems: {'Physics': 3, 'Render': 1}),
          _frame(2, 11, systems: {'Physics': 5, 'Render': 1, 'AI': 2}),
        ]);
      final stats = {for (final s in capture.pieceStats) s.name: s};
      expect(
        capture.pieceStats.first.name,
        'Physics',
        reason: 'costliest first',
      );
      expect(stats['Physics']!.average, 4);
      expect(stats['Physics']!.max, 5);
      expect(stats['Physics']!.share, closeTo(8 / 16, 1e-9));
      expect(
        stats['AI']!.average,
        1,
        reason: 'absent in a frame is zero there',
      );
      expect(stats['AI']!.selected, 2, reason: 'the newest frame');
      capture.select(0);
      expect(capture.pieceStats.firstWhere((s) => s.name == 'AI').selected, 0);
    });
  });

  group('recordings', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('profiler_'));
    tearDown(() => root.deleteSync(recursive: true));

    test('are saved, listed and opened, and a broken one says so', () async {
      final session = ProfilerSession(
        here: LocalProfilerLink(await _engine()),
        root: root.path,
      );
      addTearDown(session.dispose);
      expect(await session.saved(), isEmpty);
      session.capture.add([
        _frame(1, 5, systems: {'Physics': 3}, raster: 4),
        _frame(2, 9),
      ]);
      expect(session.problemWithName(' . '), isNotNull);
      expect(session.problemWithName('Town 1/2'), isNull);
      await session.save('Town 1/2', about: {'Level': 'town'});
      expect(session.problemWithName('Town 1/2'), isNotNull, reason: 'taken');

      final saved = await session.saved();
      expect(saved.single.name, 'Town 1-2');
      final opened = (await session.read(saved.single))!;
      expect(opened.about['Level'], 'town');
      expect(opened.about, contains('Device'));
      session.capture.show(opened);
      expect(session.capture.paused, isTrue);
      expect(session.capture.recording, 'Town 1/2');
      expect(session.capture.samples.first.systems, {'Physics': 3});
      session.capture.paused = false;
      expect(session.capture.samples, isEmpty, reason: 'back to the game');

      File(saved.single.path).writeAsStringSync('{"budgetMs": 16}');
      expect(await session.read(saved.single), isNull);
      expect(session.problem, contains('Town 1-2'));
    });
  });

  group('a game elsewhere', () {
    late Engine game;
    late ProfilerSession session;

    setUp(() async {
      game = await _engine();
      session = ProfilerSession(here: LocalProfilerLink(await _engine()));
      addTearDown(session.dispose);
    });

    Future<void> until(bool Function() done) async {
      final clock = Stopwatch()..start();
      while (!done()) {
        if (clock.elapsed > ioTimeout) fail('waited too long');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    test('its frames, its memory, and its end', () async {
      final ended = await _engine();
      await ended.dispose();
      final server = await _serve([ended, game]);
      session.pull();
      expect(session.here.engine.profiler.isRecording, isTrue);

      await session.connect('http://127.0.0.1:${server.port}/token=/');
      expect(session.problem, isNull);
      expect(session.link.isElsewhere, isTrue);
      expect(session.link.name, contains('debug'));
      expect(game.profiler.isRecording, isTrue);
      expect(session.here.engine.profiler.isRecording, isFalse);

      game.world.addSystem(_Busy());
      game.start();
      for (var i = 0; i < 20; i++) {
        game.gameLoop.tick(Duration(microseconds: i * 16667));
      }
      await until(() => session.capture.samples.length >= 18);
      expect(session.capture.samples.last.systems['_Busy'], greaterThan(0.19));

      await session.readMemory();
      expect(session.memory!.pools, isNotEmpty);
      await session.measureGpu();
      expect(session.problem, contains('gpu'), reason: 'a 2-D game');

      // Its frames stay when it ends, and this editor's come after them.
      await server.close();
      await until(() => !session.link.isElsewhere);
      expect(session.problem, contains('ended'));
      expect(session.capture.samples.length, greaterThanOrEqualTo(18));
      expect(session.capture.paused, isTrue);
      session.capture.paused = false;
      session.here.engine.start();
      session.pull();
      expect(session.capture.samples, isEmpty);
    });

    test('left again, it stops recording', () async {
      final server = await _serve([game]);
      addTearDown(server.close);
      await session.connect('ws://127.0.0.1:${server.port}/ws');
      expect(game.profiler.isRecording, isTrue);
      await session.disconnect();
      await until(() => !game.profiler.isRecording);
      expect(session.link.name, 'This editor');
    });

    test('one that is not there says what is wrong', () async {
      await session.connect('the town');
      expect(session.problem, contains('no address'));
      final server = await _serve(const []);
      await session.connect('http://127.0.0.1:${server.port}/');
      expect(session.problem, contains('no running game'));
      final port = server.port;
      await server.close();
      await session.connect('http://127.0.0.1:$port/');
      expect(session.problem, contains('Nothing answers'));
      expect(session.link.isElsewhere, isFalse);
    });
  });

  group('the dock', () {
    late ProfilerSession session;
    late Engine engine;

    Future<void> show(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(1200, 420)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      engine = Engine();
      await tester.runAsync(engine.initialize);
      session = ProfilerSession(here: LocalProfilerLink(engine));
      final scope = testScope();
      for (var i = 1; i <= 120; i++) {
        session.capture.add([
          _frame(
            i,
            i == 60 ? 40 : 8,
            systems: {'Physics': 2, 'Animation': 0.5},
          ),
        ]);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProfilerDock(
              scope: scope,
              session: session,
              dock: DockContext(
                scope: scope,
                height: 420,
                onResize: (_) {},
                onClose: () {},
              ),
            ),
          ),
        ),
      );
    }

    Future<void> leave(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      session.dispose();
      await tester.runAsync(engine.dispose);
    }

    testWidgets('a click on the graph picks that frame', (tester) async {
      await show(tester);
      expect(find.text('Physics'), findsOneWidget);
      expect(find.textContaining('Frame 120'), findsOneWidget);

      // 120 frames fill the 1200 px graph at 10 px each: frame 60 is at
      // x≈595.
      final graph = tester.getTopLeft(
        find.byKey(const ValueKey('frame-graph')),
      );
      await tester.tapAt(Offset(595, graph.dy + 60));
      await tester.pump();
      expect(session.capture.paused, isTrue);
      expect(find.textContaining('Frame 60 · 40.00 ms'), findsOneWidget);
      expect(find.byTooltip('Resume capturing'), findsOneWidget);

      // A piece of it alone, and all of it again.
      await tester.tap(find.text('Physics'));
      await tester.pump();
      expect(session.capture.piece, 'Physics');
      expect(session.capture.worstMs, 2);
      await tester.tap(
        find.byTooltip('Only this piece; press for all of it again'),
      );
      await tester.pump();
      expect(session.capture.piece, isNull);
      await leave(tester);
    });

    testWidgets('the flame view: the wheel zooms, a click picks', (
      tester,
    ) async {
      await show(tester);
      await tester.tap(find.text('Flame'));
      await tester.pump();
      session.capture.select(59);
      await tester.pump();
      final view = find.byType(FlameView);
      final state = tester.state<FlameViewState>(view);
      expect(state.shown.$2, closeTo(40, 1e-6));
      final corner = tester.getTopLeft(view);
      // Physics is the first 2 ms of 40, on the second row; zoomed in about
      // it, it stays under the pointer.
      final at = corner + const Offset(30, 16 + 19 * 1.5);
      final pointer = TestPointer(1, PointerDeviceKind.mouse)..hover(at);
      for (var i = 0; i < 3; i++) {
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -400)));
      }
      await tester.pump();
      final (from, to) = state.shown;
      expect(to - from, lessThan(5));
      expect(from + 30 / 1200 * (to - from), closeTo(1, 0.01));
      await tester.tapAt(at);
      await tester.pump();
      expect(session.capture.piece, 'Physics');
      expect(find.textContaining('5.0% of the frame'), findsOneWidget);
      await tester.tap(find.byTooltip('Show the whole frame'));
      await tester.pump();
      expect(state.shown.$1, 0);
      await leave(tester);
    });

    testWidgets('memory: the pools, and what is in one', (tester) async {
      await show(tester);
      engine.memory.add(_Pool('buildings', {'town.glb': 9, 'car.glb': 4}));
      engine.memory.add(_Pool('noises', {'horn.ogg': 2}));
      await tester.tap(find.text('Memory'));
      await tester.pump();
      await tester.pump();
      expect(find.text('town.glb'), findsOneWidget);
      expect(find.text('horn.ogg'), findsOneWidget);
      expect(find.text('9.0 MB'), findsOneWidget);
      await tester.tap(find.text('noises').first);
      await tester.pump();
      expect(find.text('town.glb'), findsNothing);
      expect(find.text('horn.ogg'), findsOneWidget);
      await tester.tap(find.text('Everything'));
      await tester.enterText(find.byType(TextField), 'car');
      await tester.pump();
      expect(find.text('car.glb'), findsOneWidget);
      expect(find.text('horn.ogg'), findsNothing);
      await leave(tester);
    });

    testWidgets('GPU: what each part costs, or why it is not known', (
      tester,
    ) async {
      await show(tester);
      await tester.tap(find.text('GPU'));
      await tester.pump();
      await tester.tap(find.text('Measure'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('no answer to "gpu"'), findsOneWidget);

      engine.profiler.answers['gpu'] = (_) async => {
        'width': 1280,
        'height': 720,
        'gpuMs': 4.0,
        'recordMs': 0.6,
        'submitMs': 1.1,
        'noiseMs': 0.1,
        'halfPixelsMs': 2.2,
        'parts': [
          ['Bloom', 0.4],
          ['Sun shadows', 1.5],
          ['Decals', 0.08],
        ],
      };
      await tester.tap(find.text('Measure'));
      await tester.pump();
      await tester.pump();
      expect(find.text('1.50 ms · 38%'), findsOneWidget);
      expect(
        find.text('too little to measure'),
        findsOneWidget,
        reason: 'the decals: less than the noise',
      );
      expect(
        tester.getTopLeft(find.text('Sun shadows')).dy,
        lessThan(tester.getTopLeft(find.text('Bloom')).dy),
      );
      await leave(tester);
    });

    testWidgets('compare: what a change did to each piece', (tester) async {
      await show(tester);
      session.before = ProfileCapture(
        name: 'Before',
        frames: [
          for (var i = 0; i < 10; i++)
            _frame(i, 6, systems: {'Physics': 4, 'Crowd': 1}),
        ],
      );
      await tester.tap(find.text('Compare'));
      await tester.pump();
      expect(find.text('-2.000'), findsOneWidget, reason: 'physics: 4 to 2');
      expect(find.text('-50%'), findsOneWidget);
      expect(find.text('gone'), findsOneWidget, reason: 'the crowd');
      expect(find.text('new'), findsOneWidget, reason: 'the animation');
      await leave(tester);
    });
  });
}

final class _Pool extends MemoryPool {
  _Pool(super.name, this.things);

  final Map<String, int> things;

  @override
  int get bytes => things.values.fold(0, (a, b) => a + b) << 20;

  @override
  int free(int? bytes) => 0;

  @override
  List<MemoryUse> largest(int count) => [
    for (final e in things.entries) MemoryUse(e.key, e.value << 20),
  ];
}
