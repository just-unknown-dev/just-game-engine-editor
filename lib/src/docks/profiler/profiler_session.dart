import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_editor_core/io.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show RunningGame;

import 'frame_capture.dart';
import 'profiler_link.dart';
import 'vm_service_link.dart';

/// A recording in the project's folder of them.
class SavedRecording {
  const SavedRecording(this.path, this.name, this.when);

  final String path;
  final String name;

  /// When it was saved.
  final DateTime when;
}

/// What the Profiler looks at: this editor's game or one running elsewhere,
/// its frames as they come, what it holds and what its picture costs, and
/// the recordings kept to compare with. One per editor; it goes on while
/// the dock is shut, since a spike is worth having even so.
class ProfilerSession extends ChangeNotifier {
  /// Of the game [here], until another is connected to. Recordings go to
  /// the project at [root].
  ProfilerSession({required this.here, String? root})
    : root = root ?? Directory.current.path;

  /// The game in this editor.
  final LocalProfilerLink here;

  /// The project's folder.
  final String root;

  /// The frames.
  final FrameCapture capture = FrameCapture();

  late ProfilerLink _link = here;
  Timer? _poll;
  bool _asking = false, _connecting = false, _measuring = false;
  bool _disposed = false;

  // Frames before this one aren't wanted: cleared, or not of a play-test.
  int _from = 0;
  int _next = 0;

  // The frames shown are another game's than [_link]'s, kept to look at.
  bool _left = false;

  String? _problem;
  MemoryReport? _memory;
  GpuCosts? _gpu;
  ProfileCapture? _before;

  /// The game looked at.
  ProfilerLink get link => _link;

  /// Whether a game elsewhere is being connected to.
  bool get isConnecting => _connecting;

  /// Whether the picture is being measured.
  bool get isMeasuring => _measuring;

  /// What went wrong last, for a person; null once something went right.
  String? get problem => _problem;

  /// What the game held when it was last asked.
  MemoryReport? get memory => _memory;

  /// What the picture cost when it was last measured.
  GpuCosts? get gpu => _gpu;

  /// The recording the frames are compared with.
  ProfileCapture? get before => _before;

  set before(ProfileCapture? value) {
    _before = value;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Takes this editor's frames since the last time; the editor asks every
  /// frame. Only those of a play-test: while a level is edited its game's
  /// time stands still.
  void pull() {
    final engine = here.engine;
    if (_disposed || !engine.isInitialized) return;
    if (!identical(_link, here)) return;
    if (!engine.profiler.isRecording) engine.profiler.start();
    if (engine.time.timeScale == 0) {
      _from = engine.profiler.recorded;
      return;
    }
    if (capture.paused) return;
    _resumeAfterLeft();
    capture.add(here.framesNow(since: math.max(_from, capture.wanted)));
  }

  // The frames of a game that was left stay until going on.
  void _resumeAfterLeft() {
    if (!_left) return;
    _left = false;
    capture.clear();
  }

  /// Forgets the frames, and starts again from now.
  void clear() {
    _from = identical(_link, here)
        ? here.engine.profiler.recorded
        : math.max(_next, capture.wanted);
    capture.clear();
  }

  /// Where the game `just game run` started last says it is, or null.
  String? get runningGame {
    try {
      final file = File('$root/${RunningGame.path}');
      return file.existsSync() ? file.readAsStringSync().trim() : null;
    } on Object {
      return null;
    }
  }

  /// Looks at the game running at [address] instead.
  Future<void> connect(String address) async {
    if (_connecting) return;
    _connecting = true;
    _problem = null;
    _changed();
    try {
      final link = await VmServiceLink.connect(address);
      if (_disposed) return unawaited(link.close());
      await link.record(on: true);
      await _use(link);
      unawaited(link.gone.then((_) => _ended(link)));
      _poll = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => unawaited(_ask(link)),
      );
    } on ProfilerRefusal catch (refusal) {
      _problem = refusal.reason;
    } finally {
      _connecting = false;
      _changed();
    }
  }

  Future<void> _use(ProfilerLink link) async {
    _poll?.cancel();
    _poll = null;
    final old = _link;
    _link = link;
    _from = _next = 0;
    _memory = null;
    _gpu = null;
    _left = false;
    capture
      ..clear()
      ..paused = false;
    if (!identical(old, here)) {
      unawaited(
        old.record(on: false).catchError((Object _) {}).whenComplete(old.close),
      );
    } else {
      here.engine.profiler.stop();
    }
  }

  Future<void> _ask(ProfilerLink link) async {
    if (_asking || _measuring || capture.paused) return;
    _asking = true;
    try {
      final frames = await link.frames(since: math.max(_from, capture.wanted));
      if (_disposed || !identical(_link, link)) return;
      if (frames.isNotEmpty) _next = frames.last.number + 1;
      capture.add(frames);
    } on ProfilerRefusal {
      // Asked again soon; when it has ended, [_ended] says so.
    } finally {
      _asking = false;
    }
  }

  /// The game elsewhere is gone: its frames stay to be looked at.
  void _ended(ProfilerLink link) {
    if (_disposed || !identical(_link, link)) return;
    _poll?.cancel();
    _poll = null;
    _link = here;
    _from = 0;
    _problem = 'The game (${link.name}) has ended. Its last frames are here.';
    if (capture.samples.isNotEmpty) {
      capture.paused = true;
      _left = true;
    }
    _changed();
  }

  /// Looks at this editor's game again.
  Future<void> disconnect() async {
    if (identical(_link, here)) return;
    _problem = null;
    await _use(here);
    _from = here.engine.profiler.recorded;
    _changed();
  }

  /// Asks what the game holds.
  Future<void> readMemory() async {
    try {
      final link = _link;
      final memory = await link.memory();
      if (!identical(link, _link)) return;
      _memory = memory;
      _problem = null;
    } on ProfilerRefusal catch (refusal) {
      _problem = refusal.reason;
    }
    _changed();
  }

  /// Measures what the parts of the picture cost.
  Future<void> measureGpu() async {
    if (_measuring) return;
    _measuring = true;
    _problem = null;
    _changed();
    try {
      final link = _link;
      final gpu = await link.gpu();
      if (identical(link, _link)) _gpu = gpu;
    } on ProfilerRefusal catch (refusal) {
      _problem = refusal.reason;
    } finally {
      _measuring = false;
      _changed();
    }
  }

  /// Where recordings are kept, from the project's folder: with the
  /// editor's logs, which git never sees.
  static const String folder = '.editor_logs/profiles';

  /// Keeps the frames shown as [name], with what is known [about] them; the
  /// file it went to.
  Future<String> save(
    String name, {
    Map<String, String> about = const {},
  }) async {
    final capture = this.capture.toRecording(
      name,
      about: {
        ...await _link.about(),
        ...about,
        'When': DateTime.now().toIso8601String(),
      },
    );
    final file = File('$root/$folder/${_fileName(name)}.json');
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(capture.toJson()));
    return file.path;
  }

  static String _fileName(String name) => name
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '-')
      .replaceAll(RegExp(r'[. ]+$'), '');

  /// What is wrong with [name] for a new recording, or null.
  String? problemWithName(String name) {
    final file = _fileName(name.trim());
    if (file.isEmpty) return 'It needs a name';
    return File('$root/$folder/$file.json').existsSync()
        ? 'There is a recording called that'
        : null;
  }

  /// The recordings kept, the newest first.
  Future<List<SavedRecording>> saved() async {
    final directory = Directory('$root/$folder');
    if (!directory.existsSync()) return const [];
    final found = <SavedRecording>[];
    await for (final entry in directory.list()) {
      final name = entry.path.split(RegExp(r'[/\\]')).last;
      if (entry is! File || !name.endsWith('.json')) continue;
      found.add(
        SavedRecording(
          entry.path,
          name.substring(0, name.length - '.json'.length),
          (await entry.stat()).modified,
        ),
      );
    }
    return found..sort((a, b) => b.when.compareTo(a.when));
  }

  /// Reads [recording], or says why it can't ([problem]) and gives null.
  Future<ProfileCapture?> read(SavedRecording recording) async {
    try {
      final json = jsonDecode(await File(recording.path).readAsString());
      if (json is! Map<String, Object?>) {
        throw const FormatException('Not a recording of the profiler');
      }
      final capture = ProfileCapture.fromJson(json);
      _problem = null;
      _changed();
      return capture;
    } on Object catch (error) {
      _problem =
          '${recording.name}: '
          '${error is FormatException ? error.message : error}';
      _changed();
      return null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    if (!identical(_link, here)) unawaited(_link.close());
    if (here.engine.isInitialized) here.engine.profiler.stop();
    capture.dispose();
    super.dispose();
  }
}
