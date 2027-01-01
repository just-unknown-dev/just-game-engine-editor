import 'dart:math' as math;

import 'package:flutter/foundation.dart' show internal;
import 'package:just_game_engine/just_game_engine.dart';

/// Knows which icons of a 3-D view have something in front of them, by a
/// ray to each from the viewer.
///
/// A ray through a city is not free, so an icon is looked at again only
/// when the view or it has moved, or now and then as things about it may
/// have, and only a few a frame ([raysAFrame], and no longer than
/// [longest]); each fades from one to the other, so the wait is not seen.
@internal
final class IconSight {
  /// Knows it through [isBlocked]: whether something stands between the
  /// viewer and an entity's place.
  IconSight(
    this.isBlocked, {
    double Function()? clock,
    this.longest = const Duration(microseconds: 1500),
  }) : _clock = clock ?? _watch;

  /// Asked of one icon: whether anything stands between the eye and it.
  final bool Function(Entity entity, Vector3 eye, Vector3 at) isBlocked;

  /// How long the rays of one frame may take: after that the others wait
  /// for the next. One ray is always sent.
  final Duration longest;

  /// How many icons are looked at in one frame at most.
  static const int raysAFrame = 40;

  /// Seconds until an icon is looked at again: one that moved or is seen
  /// from elsewhere, and one nothing has changed for.
  static const double moving = 0.1, still = 3;

  /// How long an icon takes to fade, in seconds.
  static const double fade = 0.18;

  static final Stopwatch _running = Stopwatch()..start();
  static double _watch() => _running.elapsedMicroseconds / 1e6;
  final double Function() _clock;

  final Map<Entity, _Seen> _seen = {};
  final Vector3 _eye = Vector3.zero();
  double _now = 0, _step = 0;

  /// Starts a frame seen from [eye].
  void begin(Vector3 eye) {
    final now = _clock();
    _step = (now - _now).clamp(0.0, 0.1);
    _now = now;
    _eye.setFrom(eye);
  }

  /// How much of [entity]'s icon at [at] is in sight, 1 for all of it and
  /// 0 behind something, on its way from one to the other.
  double of(Entity entity, Vector3 at) {
    final seen = _seen[entity] ??= _Seen();
    seen
      ..at.setFrom(at)
      ..asked = _now;
    final target = seen.blocked ? 0.0 : 1.0;
    final by = _step / fade;
    seen.shown = seen.shown < target
        ? math.min(target, seen.shown + by)
        : math.max(target, seen.shown - by);
    return seen.shown;
  }

  /// Looks at those asked about this frame whose time has come.
  void end() {
    final due = <(double, Entity, _Seen)>[];
    _seen.removeWhere((entity, seen) {
      if (seen.asked < _now) return _now - seen.asked > 10;
      final waited = _now - seen.looked;
      if (seen.looked < 0 ||
          waited > still ||
          (waited > moving &&
              !(_near(seen.eye, _eye) && _near(seen.from, seen.at)))) {
        due.add((seen.looked, entity, seen));
      }
      return false;
    });
    if (due.isEmpty) return;
    // Those never looked at first, the nearest before the others, then the
    // longest ago.
    due.sort((a, b) {
      final first = a.$1.compareTo(b.$1);
      return first != 0
          ? first
          : a.$3.at
                .distanceToSquared(_eye)
                .compareTo(b.$3.at.distanceToSquared(_eye));
    });
    final spent = Stopwatch()..start();
    for (final (_, entity, seen) in due.take(raysAFrame)) {
      seen
        ..blocked = isBlocked(entity, _eye, seen.at)
        ..looked = _now
        ..eye.setFrom(_eye)
        ..from.setFrom(seen.at);
      if (spent.elapsed >= longest) break;
    }
  }

  static bool _near(Vector3 a, Vector3 b) => a.distanceToSquared(b) < 1e-4;

  /// How many entities it knows about.
  int get length => _seen.length;

  /// Forgets them all.
  void clear() => _seen.clear();
}

final class _Seen {
  final Vector3 eye = Vector3.zero(), from = Vector3.zero();
  final Vector3 at = Vector3.zero();

  // Behind something until a ray says otherwise: an icon coming into view
  // fades in, rather than flashing through a wall.
  bool blocked = true;
  double shown = 0, looked = -1, asked = 0;
}
