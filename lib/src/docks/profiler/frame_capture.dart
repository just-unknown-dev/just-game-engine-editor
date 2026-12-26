import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_game_engine/just_game_engine.dart';

/// What of a frame the graph shows and the budget is held to.
enum FrameMeasure {
  /// Everything the engine did.
  engine('Engine', 'All the engine did on the UI thread'),

  /// The fixed steps alone.
  steps('Steps', "The game's fixed steps: every system's update"),

  /// The drawing alone.
  drawing('Drawing', 'Drawing the picture, on the UI thread'),

  /// The whole UI thread, widgets included.
  ui('UI thread', 'The whole UI thread: the engine, and every widget'),

  /// The raster thread.
  raster('Raster thread', 'The raster thread; a GPU that is behind shows here');

  const FrameMeasure(this.label, this.tooltip);

  /// What it is called.
  final String label;

  /// What it is.
  final String tooltip;

  /// Its milliseconds in [frame], or null while Flutter hasn't said.
  double? of(ProfileFrame frame) => switch (this) {
    engine => frame.workMs,
    steps => frame.updateMs,
    drawing => frame.drawMs,
    ui => frame.uiMs,
    raster => frame.rasterMs,
  };
}

/// A piece of the work's cost over the captured window.
class PieceStat {
  const PieceStat({
    required this.name,
    required this.selected,
    required this.average,
    required this.max,
    required this.share,
  });

  final String name;

  /// In the selected frame (the latest, when none is).
  final double selected;
  final double average;
  final double max;

  /// Of all the engine's work in the window, 0–1.
  final double share;
}

/// The last few hundred frames, held so they can be looked at: paused,
/// scrubbed, and taken apart; or a saved recording's.
class FrameCapture extends ChangeNotifier {
  FrameCapture({this.capacity = 600});

  final int capacity;
  final List<ProfileFrame> _samples = [];

  /// Frame time that counts as on budget: 16.7 ms is 60 fps.
  double budgetMs = 1000 / 60;

  FrameMeasure _measure = FrameMeasure.engine;
  String? _piece;
  bool _paused = false;
  int? _selected;
  String? _recording;

  List<ProfileFrame> get samples => _samples;

  /// What the graph shows, unless a [piece] is picked.
  FrameMeasure get measure => _measure;

  set measure(FrameMeasure value) {
    _measure = value;
    _piece = null;
    notifyListeners();
  }

  /// The piece of work the graph shows by itself, or null for [measure].
  String? get piece => _piece;

  set piece(String? value) {
    if (_piece == value) return;
    _piece = value;
    notifyListeners();
  }

  /// The name of the saved recording being looked at, or null for a running
  /// game's frames.
  String? get recording => _recording;

  bool get paused => _paused;

  set paused(bool value) {
    if (_paused == value) return;
    _paused = value;
    if (!value) {
      _selected = null;
      if (_recording != null) {
        _recording = null;
        _samples.clear();
      }
    }
    notifyListeners();
  }

  /// Index into [samples] of the frame being inspected; null follows the
  /// newest.
  int? get selectedIndex => _selected;

  ProfileFrame? get selected => _samples.isEmpty
      ? null
      : _samples[(_selected ?? _samples.length - 1).clamp(
          0,
          _samples.length - 1,
        )];

  /// Looks at one frame. Looking is pausing: the frame must hold still.
  void select(int index) {
    if (_samples.isEmpty) return;
    _paused = true;
    _selected = index.clamp(0, _samples.length - 1);
    notifyListeners();
  }

  /// The number to ask the next frames from: the newest's, or an earlier
  /// one's whose thread times weren't known yet.
  int get wanted {
    if (_samples.isEmpty) return 0;
    // They come within a tenth of a second, in order: those after the last
    // that is known are still to come.
    var from = _samples.last.number + 1;
    for (final frame in _samples.reversed.take(24)) {
      if (frame.rasterMs != null) break;
      from = frame.number;
    }
    return from;
  }

  /// Takes [frames], in place of those with the same numbers. Ignored while
  /// paused; and a frame the game stood still in is no frame of it.
  void add(Iterable<ProfileFrame> frames) {
    if (_paused) return;
    var changed = false;
    for (final frame in frames) {
      if (frame.isPaused) continue;
      while (_samples.isNotEmpty && _samples.last.number >= frame.number) {
        _samples.removeLast();
      }
      _samples.add(frame);
      changed = true;
    }
    if (!changed) return;
    if (_samples.length > capacity) {
      _samples.removeRange(0, _samples.length - capacity);
    }
    notifyListeners();
  }

  /// Shows a saved [capture]'s frames, held still.
  void show(ProfileCapture capture) {
    _samples
      ..clear()
      ..addAll(capture.frames);
    _recording = capture.name;
    _paused = true;
    _selected = null;
    notifyListeners();
  }

  void clear() {
    _samples.clear();
    _selected = null;
    _recording = null;
    notifyListeners();
  }

  /// What the graph shows of [frame]; null while it isn't known.
  double? valueOf(ProfileFrame frame) {
    final piece = _piece;
    return piece == null
        ? _measure.of(frame)
        : frame.parts[piece] ?? frame.msOf(piece);
  }

  /// Frames over [budgetMs], of what is shown.
  int get spikes => _samples.where((s) => (valueOf(s) ?? 0) > budgetMs).length;

  /// The spread of what is shown, or null while there is nothing.
  ProfileStat? get stat =>
      ProfileStat.of([for (final s in _samples) ?valueOf(s)]);

  double get averageMs => stat?.average ?? 0;

  double get worstMs => stat?.worst ?? 0;

  /// Every piece seen in the window, costliest on average first.
  List<PieceStat> get pieceStats {
    final totals = <String, double>{};
    final maxes = <String, double>{};
    var all = 0.0;
    for (final s in _samples) {
      all += s.workMs;
      for (final e in s.parts.entries) {
        totals[e.key] = (totals[e.key] ?? 0) + e.value;
        if (e.value > (maxes[e.key] ?? 0)) maxes[e.key] = e.value;
      }
    }
    final now = selected?.parts ?? const <String, double>{};
    final n = math.max(_samples.length, 1);
    return [
      for (final name in totals.keys)
        PieceStat(
          name: name,
          selected: now[name] ?? 0,
          average: totals[name]! / n,
          max: maxes[name] ?? 0,
          share: all <= 0 ? 0 : totals[name]! / all,
        ),
    ]..sort((a, b) => b.average.compareTo(a.average));
  }

  /// The frames as a recording called [name].
  ProfileCapture toRecording(
    String name, {
    Map<String, String> about = const {},
  }) => ProfileCapture(name: name, frames: List.of(_samples), about: about);
}
