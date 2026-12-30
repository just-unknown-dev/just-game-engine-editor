import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show internal;
import 'package:flutter/painting.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart';

import 'icon_atlas.dart';
import 'icon_sight.dart';

/// Draws the viewport's markers ([EditorMarker]): an icon at each entity of
/// a kind, selected or not, so it can be found at a glance; and knows which
/// icon is under the pointer ([iconAt]), for a click on a lamp's icon is a
/// click on the lamp.
///
/// A city has thousands of lamps. Only the icons on the screen are drawn,
/// all in one call, and in 3-D only the [most] nearest of a kind: they
/// shrink with the distance, as the lamps do, and those behind something
/// are faint or left out ([IconsBehind]). What is selected or under the
/// pointer keeps its icon in full.
@internal
final class MarkerPainter {
  /// How many icons of one kind are drawn at most in a 3-D view, besides
  /// the selection's.
  static const int most = 100;

  /// The radius of an icon at full size, before the Icon size setting.
  static const double radius = IconAtlas.radius;

  /// How big a thing an icon stands for, in metres: it is full-sized as
  /// long as that much is as big as it on the screen, then shrinks with it.
  static const double stands = 1.1;

  /// The smallest an icon gets, of full size; and how strong it is drawn
  /// there, and behind something.
  static const double smallest = 0.45, farthest = 0.65, dimmed = 0.22;

  /// How many labels are kept laid out.
  static const int _labelsKept = 256;

  final IconAtlas _atlas = IconAtlas();
  final Map<(String, Color), TextPainter> _labels = {};
  final Paint _ring = Paint()
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  final Paint _plate = Paint()..isAntiAlias = true;

  // The markers of one kind on the screen, side by side.
  final List<Entity> _entities = [];
  final List<Offset> _at = [];
  final List<double> _away = [];
  final Vector3 _eye = Vector3.zero();

  /// What the last frame through each view drew, the farthest first.
  final Expando<List<ViewportIcon>> _drawn = Expando('ViewportIcons');

  /// How many icons the last [paint] drew.
  int drawn = 0;

  /// Draws [markers] through [view] on a screen of [size]: at every entity
  /// [entitiesOf] finds for each that [isShown] passes, in 3-D at its place
  /// in space, nothing for one behind the viewer.
  ///
  /// [hovered] is under the pointer. [sight] knows what is behind something;
  /// without it, everything is in sight. [resolution] is how many pixels of
  /// the display one of the screen is.
  void paint(
    Canvas canvas,
    Iterable<EditorMarker> markers,
    Iterable<Entity> Function(EditorMarker marker) entitiesOf,
    EditorView view,
    Size size, {
    required bool Function(Entity entity) isShown,
    required bool Function(Entity entity) isSelected,
    Entity? hovered,
    IconSight? sight,
    double resolution = 1,
  }) {
    drawn = 0;
    if (size.isEmpty) return;
    view.viewportSize = size;
    final flat = view.isPlanar;
    if (!flat) {
      _eye.setFrom(view is OrbitFlyEditorView ? view.eye : view.focus);
    }
    final behind = flat || sight == null
        ? IconsBehind.shown
        : ViewportLook.iconsBehind;
    if (behind != IconsBehind.shown) sight!.begin(_eye);
    final hidden = ViewportLook.hiddenIcons;
    final icons = <ViewportIcon>[];
    final projector = ScreenProjector(view);
    final screen = (Offset.zero & size).inflate(radius);
    for (final marker in markers) {
      if (hidden.contains(marker.id)) continue;
      final where = marker.where;
      for (final entity in entitiesOf(marker)) {
        final position = entity.getComponent<TransformComponent>()?.position;
        if (position == null) continue;
        final at = projector.project(position);
        // Asked last: most of a big level is off the screen.
        if (at == null || !screen.contains(at)) continue;
        if (!isShown(entity) || (where != null && !where(entity))) continue;
        _entities.add(entity);
        _at.add(at);
        _away.add(flat ? 0 : position.distanceToSquared(_eye));
      }
      _gather(icons, marker, projector, size, isSelected, hovered, (e, at) {
        if (behind == IconsBehind.shown) return 1;
        return sight!.of(e, at);
      });
      _entities.clear();
      _at.clear();
      _away.clear();
    }
    if (behind != IconsBehind.shown) sight!.end();
    // In space the farthest first, so that the near ones lie over them.
    if (!flat) icons.sort((a, b) => b._away.compareTo(a._away));
    _sideBySide(icons);
    if (behind == IconsBehind.hidden) {
      icons.removeWhere((i) => i._sight <= 0 && !i._kept);
    }
    _draw(canvas, icons, flat, isSelected, hovered, resolution);
    drawn = icons.length;
    _drawn[view] = icons;
  }

  /// The icons of [marker] among those on the screen: with more of a kind
  /// than [most], the nearest, shrinking and fading from half as far as the
  /// last of them, so none comes or goes with a jump.
  void _gather(
    List<ViewportIcon> into,
    EditorMarker marker,
    ScreenProjector projector,
    Size size,
    bool Function(Entity entity) isSelected,
    Entity? hovered,
    double Function(Entity entity, Vector3 at) sightOf,
  ) {
    final n = _entities.length;
    final flat = projector.isPlanar;
    var limit = double.infinity;
    if (!flat && n > most) {
      limit = (Float64List.fromList(_away)..sort())[most];
    }
    final scale = ViewportLook.iconScale;
    final full = radius * scale;
    for (var i = 0; i < n; i++) {
      final entity = _entities[i];
      final kept = isSelected(entity) || identical(entity, hovered);
      if (_away[i] >= limit && !kept) continue;
      var shrunk = 1.0, alpha = 1.0, sight = 1.0;
      if (!flat && !kept) {
        final p = entity.getComponent<TransformComponent>()!.position;
        final reach = projector.sizeOnScreen(p.x, p.y, p.z, stands / 2, size);
        shrunk = reach > 0 ? (reach / full).clamp(smallest, 1.0) : 1.0;
        alpha =
            farthest + (1 - farthest) * (shrunk - smallest) / (1 - smallest);
        if (limit.isFinite) {
          // Of squares: a quarter of it is half as far.
          final far = ((_away[i] / limit - 0.25) / 0.75).clamp(0.0, 1.0);
          shrunk = math.min(shrunk, 1 - (1 - smallest) * far);
          alpha *= 1 - 0.75 * far;
        }
        sight = sightOf(entity, p);
        alpha *= dimmed + (1 - dimmed) * sight;
      }
      into.add(
        ViewportIcon._(
          marker,
          entity,
          _at[i],
          full * shrunk,
          alpha,
          sight,
          _away[i],
          kept,
        ),
      );
    }
  }

  /// Sets the icons of one entity side by side: a camera that listens has
  /// two, one hid the other.
  void _sideBySide(List<ViewportIcon> icons) {
    final first = <Entity, ViewportIcon>{};
    final how = <Entity, int>{};
    for (final icon in icons) {
      final before = first[icon.entity];
      if (before == null) {
        first[icon.entity] = icon;
        continue;
      }
      final n = how[icon.entity] = (how[icon.entity] ?? 0) + 1;
      icon.at += Offset(icon.radius * 2.1 * n, 0);
    }
  }

  void _draw(
    Canvas canvas,
    List<ViewportIcon> icons,
    bool flat,
    bool Function(Entity entity) isSelected,
    Entity? hovered,
    double resolution,
  ) {
    for (final icon in icons) {
      _atlas.add(
        icon.marker.icon,
        icon.marker.color,
        icon.at,
        icon.radius / radius,
        icon.alpha,
      );
    }
    // The sizes in it are of full size, which the setting makes bigger.
    _atlas.flush(canvas, resolution * math.max(1, ViewportLook.iconScale));
    final named = <Entity>{};
    for (final icon in icons) {
      final under = identical(icon.entity, hovered);
      if (icon._kept) {
        canvas.drawCircle(
          icon.at,
          icon.radius + 1.5,
          _ring
            ..strokeWidth = 2
            ..color = under ? const Color(0xFFFFFFFF) : ViewportLook.selection,
        );
      }
      final text = icon.marker.label?.call(icon.entity) ?? '';
      if (flat) {
        // A flat level has few: each says which it is.
        if (text.isNotEmpty) _paintLabel(canvas, icon, text, plate: false);
      } else if (under && named.add(icon.entity)) {
        // In space the one under the pointer does.
        final name = icon.entity.name ?? '';
        _paintLabel(
          canvas,
          icon,
          [name, text].where((t) => t.isNotEmpty).join('  ·  '),
          plate: true,
        );
      }
    }
  }

  void _paintLabel(
    Canvas canvas,
    ViewportIcon icon,
    String text, {
    required bool plate,
  }) {
    if (text.isEmpty) return;
    final label = _label(
      text,
      plate ? EditorTheme.textBright : icon.marker.color,
    );
    final at = Offset(
      icon.at.dx - label.width / 2,
      icon.at.dy + icon.radius + (plate ? 7 : 2),
    );
    if (plate) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (at & label.size).inflate(4),
          const Radius.circular(4),
        ),
        _plate..color = EditorTheme.panelBg.withValues(alpha: 0.92),
      );
    }
    label.paint(canvas, at);
  }

  /// The icon under [screen] in [view] as it was last drawn: the nearest to
  /// the viewer, and one in sight before one behind something.
  ViewportIcon? iconAt(EditorView view, Offset screen) {
    final icons = _drawn[view];
    if (icons == null) return null;
    ViewportIcon? best;
    for (final icon in icons.reversed) {
      // A far icon is small: as easy to hit as a handle all the same.
      final reach = math.max(icon.radius, 7.0) + 1;
      if ((screen - icon.at).distanceSquared > reach * reach) continue;
      if (icon.inSight) return icon;
      best ??= icon;
    }
    return best;
  }

  /// Nothing was drawn through [view]: its icons are hidden.
  void clear(EditorView view) {
    _drawn[view] = null;
    drawn = 0;
  }

  /// A font has loaded: the icons are drawn afresh.
  void refresh() => _atlas.refresh();

  /// Lets go of what it holds.
  void dispose() {
    _atlas.dispose();
    for (final label in _labels.values) {
      label.dispose();
    }
    _labels.clear();
  }

  TextPainter _label(String text, Color color) {
    final key = (text, color);
    final kept = _labels.remove(key);
    if (kept != null) return _labels[key] = kept;
    if (_labels.length >= _labelsKept) {
      _labels.remove(_labels.keys.first)!.dispose();
    }
    return _labels[key] = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }
}

/// An icon as it was drawn.
@internal
final class ViewportIcon {
  ViewportIcon._(
    this.marker,
    this.entity,
    this.at,
    this.radius,
    this.alpha,
    this._sight,
    this._away,
    this._kept,
  );

  /// Its kind.
  final EditorMarker marker;

  /// Whose it is.
  final Entity entity;

  /// Its middle on the screen.
  Offset at;

  /// How big it is, and how strong.
  final double radius, alpha;

  final double _sight, _away;
  final bool _kept;

  /// Whether nothing stands before it.
  bool get inSight => _kept || _sight > 0.5;
}
