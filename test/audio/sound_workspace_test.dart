// A sound's import settings: seen and heard as it will ship, kept beside
// it, and played without being one of the app's assets.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart'
    show AudioBackend, AudioEngine, World;
import 'package:just_game_engine_editor/src/audio/sound_imports.dart';
import 'package:just_game_engine_editor/src/audio/sound_player.dart';
import 'package:just_game_engine_editor/src/audio/sound_workspace.dart';
import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import '../support/real_io.dart';

/// Says what it is asked to load, and ends voices when told to.
class _Backend implements AudioBackend {
  final StreamController<String> ended = StreamController.broadcast();
  final List<String> loaded = [], log = [];
  int _voices = 0;

  @override
  Future<bool> initialize() async => true;

  @override
  Stream<String> get voiceEndedStream => ended.stream;

  @override
  Future<String?> loadSource(String path, {bool stream = false}) async {
    loaded.add(path);
    return 'src:$path';
  }

  @override
  Future<String?> playVoice(
    String sourceId, {
    double volume = 1.0,
    bool loop = false,
    double pan = 0.0,
    double pitch = 1.0,
    double speed = 1.0,
    bool spatial = false,
    double lowPass = 0,
  }) async => 'voice-${++_voices}';

  @override
  Future<void> stopVoice(String voiceId) async => log.add('stop $voiceId');

  @override
  Future<void> disposeSource(String sourceId) async => log.add('free');

  @override
  Future<void> dispose() async {}

  @override
  Object? noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  const hit = 'assets/audio/hit.wav', song = 'assets/audio/song.ogg';
  late Directory dir;
  late SoundImports imports;
  late _Backend backend;
  late AudioEngine audio;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('jge_sound');
    addTearDown(() => dir.deleteSync(recursive: true));
    final tone = Float32List.fromList([
      for (var i = 0; i < 44100; i++) math.sin(i * 0.05) * 0.5,
    ]);
    File('${dir.path}/$hit')
      ..createSync(recursive: true)
      ..writeAsBytesSync(WaveFile([tone, tone], sampleRate: 44100).write());
    File('${dir.path}/$song').writeAsStringSync('OggS');
    imports = SoundImports(root: dir.path);
    backend = _Backend();
    audio = AudioEngine.withBackend(backend);
    addTearDown(audio.dispose);
  });

  Future<SoundWorkspaceState> open(
    WidgetTester tester,
    String path, {
    VoidCallback? onClose,
  }) async {
    tester.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scope = EditorScope(world: World()..initialize(), modules: const []);
    addTearDown(scope.dispose);
    final key = GlobalKey<SoundWorkspaceState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SoundWorkspace(
            key: key,
            path: path,
            imports: imports,
            player: () => SoundPlayer(audio, folder: '${dir.path}/app'),
            loadOnStart: false,
            workspace: WorkspaceContext(
              scope: scope,
              path: path,
              onClose: onClose ?? () {},
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(key.currentState!.load);
    await tester.pump();
    return key.currentState!;
  }

  testWidgets('a .wav is made smaller, saved, and put back', (tester) async {
    final state = await open(tester, hit);
    expect(state.figures, contains('stereo, 44.10 kHz, 16-bit, 1.00 s'));
    expect(state.figures, contains('as it is'));

    await tester.tap(find.text('Mono'));
    await tester.pump();
    await tester.tap(find.text('22k'));
    await pumpUntil(
      tester,
      () => state.figures.contains('mono, 22.05 kHz'),
      what: 'the smaller sound',
    );
    expect(state.figures, contains('172 KB → 43 KB'));
    await tester.tap(find.text('The file'));
    await tester.pump();
    expect(state.figures, contains('stereo, 44.10 kHz'));

    final window = tester.state<ImportSettingsWindowState<AudioImportSettings>>(
      find.byType(ImportSettingsWindow<AudioImportSettings>),
    );
    expect(await tester.runAsync(window.save), isTrue);
    expect(
      imports.settingsOf(hit),
      const AudioImportSettings(mono: true, maxSampleRate: 22050),
    );
    window
      ..undo()
      ..undo();
    expect(await tester.runAsync(window.save), isTrue);
    expect(File('${dir.path}/$hit.import.json').existsSync(), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('it is heard as it ships, from a file of its own that goes '
      'again', (tester) async {
    final state = await open(tester, hit);
    await tester.tap(find.text('Mono'));
    await pumpUntil(
      tester,
      () => state.figures.contains('mono'),
      what: 'the smaller sound',
    );
    await tester.tap(find.text('Play'));
    await pumpUntil(
      tester,
      () => find.text('Stop').evaluate().isNotEmpty,
      what: 'it to play',
    );
    final file = File('${dir.path}/app/${backend.loaded.single}');
    expect(WaveFile.read(file.readAsBytesSync()).channels, hasLength(1));
    // To its end.
    backend.ended.add('voice-1');
    await pumpUntil(
      tester,
      () => find.text('Play').evaluate().isNotEmpty,
      what: 'it to end',
    );
    // Stopped half way.
    await tester.tap(find.text('Play'));
    await pumpUntil(
      tester,
      () => find.text('Stop').evaluate().isNotEmpty,
      what: 'it to play again',
    );
    await tester.tap(find.text('Stop'));
    await pumpUntil(
      tester,
      () => backend.log.contains('stop voice-2'),
      what: 'it to stop',
    );
    await tester.pumpWidget(const SizedBox());
    await pumpUntil(tester, () => !file.existsSync(), what: 'its file to go');
  });

  testWidgets('a packed one is played, and left as it is', (tester) async {
    final state = await open(tester, song);
    expect(find.textContaining('It ships as it is'), findsOneWidget);
    expect(find.text('Mono'), findsNothing);
    await tester.runAsync(state.playOrStop);
    await tester.pump();
    expect(backend.loaded.single, endsWith('.ogg'));
    await tester.runAsync(state.playOrStop);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
