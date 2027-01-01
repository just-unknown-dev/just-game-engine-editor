import 'package:just_game_engine/just_game_engine.dart';

/// Where the Profiler's frames come from: the game in this editor, or one
/// running elsewhere.
abstract interface class ProfilerLink {
  /// What it is, for a person: `This editor`, `android, profile`.
  String get name;

  /// Whether the game runs in another program: nothing of the editor is in
  /// its numbers.
  bool get isElsewhere;

  /// Where and how it runs: `Device`, `Build`, `Graphics`.
  Future<Map<String, String>> about();

  /// Starts recording its frames, or stops.
  Future<void> record({required bool on});

  /// The frames recorded from number [since] on.
  Future<List<ProfileFrame>> frames({required int since});

  /// What it holds in memory.
  Future<MemoryReport> memory();

  /// What its picture costs the GPU: it stands still for a few seconds.
  /// Throws a [ProfilerRefusal] when it can't be said.
  Future<GpuCosts> gpu();

  /// Lets go of it.
  Future<void> close();
}

/// Why a game didn't answer, for a person.
final class ProfilerRefusal implements Exception {
  /// Because of [reason].
  const ProfilerRefusal(this.reason);

  /// In a sentence.
  final String reason;

  @override
  String toString() => reason;
}

/// The game in this editor.
final class LocalProfilerLink implements ProfilerLink {
  /// [engine]'s.
  LocalProfilerLink(this.engine);

  /// Whose frames.
  final Engine engine;

  @override
  String get name => 'This editor';

  @override
  bool get isElsewhere => false;

  @override
  Future<Map<String, String>> about() async => engine.profilerService.about;

  @override
  Future<void> record({required bool on}) async =>
      on ? engine.profiler.start() : engine.profiler.stop();

  /// The same frames now, without waiting: Flutter's times for the last few
  /// are filled in later.
  Iterable<ProfileFrame> framesNow({required int since}) =>
      engine.profiler.frames.where((f) => f.number >= since);

  @override
  Future<List<ProfileFrame>> frames({required int since}) async =>
      framesNow(since: since).toList();

  @override
  Future<MemoryReport> memory() async =>
      MemoryReport.of(engine.memory, count: 1000);

  @override
  Future<GpuCosts> gpu() async =>
      GpuCosts.fromAnswer(await engine.profilerService.handle('gpu'));

  @override
  Future<void> close() async {}
}

/// What a picture costs the GPU, part by part.
final class GpuCosts {
  /// Of a picture [width] by [height].
  const GpuCosts({
    required this.width,
    required this.height,
    required this.gpuMs,
    required this.recordMs,
    required this.submitMs,
    required this.noiseMs,
    required this.parts,
    this.halfPixelsMs,
  });

  /// Reads the engine's answer; throws a [ProfilerRefusal] with its reason
  /// when it has none.
  factory GpuCosts.fromAnswer(Map<String, Object?> answer) {
    if (answer['error'] case final String reason) throw ProfilerRefusal(reason);
    double ms(Object? value) => (value! as num).toDouble();
    return GpuCosts(
      width: answer['width']! as int,
      height: answer['height']! as int,
      gpuMs: ms(answer['gpuMs']),
      recordMs: ms(answer['recordMs']),
      submitMs: ms(answer['submitMs']),
      noiseMs: ms(answer['noiseMs']),
      halfPixelsMs: answer['halfPixelsMs'] == null
          ? null
          : ms(answer['halfPixelsMs']),
      parts: [
        for (final part in (answer['parts']! as List).cast<List>())
          (name: part[0] as String, ms: ms(part[1])),
      ]..sort((a, b) => b.ms.compareTo(a.ms)),
    );
  }

  /// The picture's size in pixels.
  final int width, height;

  /// The whole picture on the GPU, and what recording it took the UI
  /// thread.
  final double gpuMs, recordMs;

  /// Of [gpuMs], the time handing it over took: near all of it, the
  /// graphics driver is what is slow.
  final double submitMs;

  /// How far off the parts may be.
  final double noiseMs;

  /// The picture with half the pixels: near [gpuMs], and fewer pixels won't
  /// help.
  final double? halfPixelsMs;

  /// How much sooner the picture is done without each part, the costliest
  /// first.
  final List<({String name, double ms})> parts;
}
