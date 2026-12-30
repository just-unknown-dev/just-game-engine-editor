// The viewport's icons in a big level: all of a frame's in one call, only
// those on the screen, in 3-D the nearest of them, the farther smaller; what
// is selected always has its own. What stands behind something is faint, and
// a click finds the icon it is on.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_editor/src/viewport/gizmos/icon_atlas.dart';
import 'package:just_game_engine_editor/src/viewport/gizmos/icon_sight.dart';
import 'package:just_game_engine_editor/src/viewport/gizmos/marker_painter.dart';

/// Keeps the icons drawn: where the middle of each is, how big, how strong;
/// and how many calls, rings and texts.
final class _Drawn implements ui.Canvas {
  final List<({ui.Offset at, double radius, double alpha})> icons = [];
  int calls = 0, rings = 0, texts = 0;

  @override
  void drawRawAtlas(
    ui.Image atlas,
    Float32List transforms,
    Float32List rects,
    Int32List? colors,
    ui.BlendMode? blendMode,
    ui.Rect? cullRect,
    ui.Paint paint,
  ) {
    calls++;
    for (var i = 0; i < transforms.length; i += 4) {
      final half = (rects[i + 2] - rects[i]) / 2 * transforms[i];
      expect(rects[i + 2], lessThanOrEqualTo(atlas.width));
      expect(rects[i + 3], lessThanOrEqualTo(atlas.height));
      icons.add((
        at: ui.Offset(transforms[i + 2] + half, transforms[i + 3] + half),
        // Less the line of empty pixels round it.
        radius: half * IconAtlas.radius / (IconAtlas.radius + 2),
        alpha: ((colors![i ~/ 4] >> 24) & 0xFF) / 255,
      ));
    }
  }

  @override
  void drawCircle(ui.Offset c, double radius, ui.Paint paint) => rings++;

  @override
  void drawParagraph(ui.Paragraph paragraph, ui.Offset offset) => texts++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const size = ui.Size(800, 600);
  final lamp = EditorMarker(
    id: 'lamp',
    components: const [TransformComponent],
    icon: const IconData(0xe3ab, fontFamily: 'MaterialIcons'),
    color: const ui.Color(0xFFFFD54F),
    label: (entity) => entity.name,
  );

  late World world;
  setUp(() => world = World()..initialize());
  tearDown(() => world.dispose());

  Entity at(double x, double y, double z) => world.createEntityWithComponents([
    TransformComponent(position: Vector3(x, y, z)),
  ], name: 'Lamp $x $z');

  /// Looks along +Z from 10 m before the middle.
  EditorView ahead() => OrbitFlyEditorView.of(OutputCamera())
    ..pivot.setZero()
    ..distance = 10
    ..yaw = 0
    ..pitch = 0
    ..viewportSize = size
    ..sync();

  _Drawn paint(
    MarkerPainter painter,
    List<Entity> entities, {
    EditorView? view,
    Entity? selected,
    Entity? hovered,
    IconSight? sight,
    bool Function(Entity)? isShown,
  }) {
    final canvas = _Drawn();
    painter.paint(
      canvas,
      [lamp],
      (_) => entities,
      view ?? ahead(),
      size,
      isShown: isShown ?? (_) => true,
      isSelected: (e) => identical(e, selected),
      hovered: hovered,
      sight: sight,
    );
    expect(painter.drawn, canvas.icons.length);
    expect(canvas.calls, canvas.icons.isEmpty ? 0 : 1, reason: 'one for all');
    return canvas;
  }

  Matcher about(double value) => closeTo(value, 0.02);

  test('one off the screen is not drawn, nor asked about', () {
    final near = at(0, 0, 0), aside = at(500, 0, 0), behind = at(0, 0, -50);
    final asked = <Entity>[];
    final canvas = paint(
      MarkerPainter(),
      [near, aside, behind],
      isShown: (e) {
        asked.add(e);
        return true;
      },
    );
    expect(asked, [near]);
    final icon = canvas.icons.single;
    expect((icon.at - const ui.Offset(400, 300)).distance, about(0));
    expect(icon.radius, about(MarkerPainter.radius));
    expect(icon.alpha, about(1));
    expect(canvas.texts, 0, reason: 'its name only under the pointer');
  });

  test('a hidden one is not drawn, nor a kind turned off', () {
    final painter = MarkerPainter();
    expect(paint(painter, [at(0, 0, 0)], isShown: (_) => false).icons, isEmpty);
    EditorMetrics.apply(
      const OverlayUiSettings.defaults().copyWith(hiddenIcons: {'lamp'}),
    );
    addTearDown(() => EditorMetrics.apply(const OverlayUiSettings.defaults()));
    expect(paint(painter, [at(0, 0, 0)]).icons, isEmpty);
  });

  test('a far one is smaller and fainter, but never gone', () {
    final view = ahead();
    double radiusAt(double z) =>
        paint(MarkerPainter(), [at(0, 0, z)], view: view).icons.single.radius;
    expect(radiusAt(0), about(MarkerPainter.radius));
    expect(radiusAt(60), lessThan(MarkerPainter.radius));
    const least = MarkerPainter.radius * MarkerPainter.smallest;
    expect(radiusAt(800), about(least));
    final far = paint(MarkerPainter(), [at(0, 0, 800)], view: view);
    expect(far.icons.single.alpha, about(MarkerPainter.farthest));
  });

  test('a street of lamps: the nearest, smaller with the distance', () {
    final lamps = [for (var i = 0; i < 400; i++) at(0, 0, i.toDouble())];
    final canvas = paint(MarkerPainter(), lamps);
    expect(canvas.icons, hasLength(MarkerPainter.most));
    final sizes = [for (final icon in canvas.icons) icon.radius];
    // The farthest first, so the near ones lie over them.
    for (var i = 1; i < sizes.length; i++) {
      expect(sizes[i], greaterThan(sizes[i - 1] - 0.01));
    }
    expect(sizes.last, about(MarkerPainter.radius));
    expect(sizes.first, lessThan(MarkerPainter.radius * 0.6));
  });

  test('the selected one keeps its icon, however far', () {
    final lamps = [for (var i = 0; i < 400; i++) at(0, 0, i.toDouble())];
    final canvas = paint(MarkerPainter(), lamps, selected: lamps.last);
    expect(canvas.icons, hasLength(MarkerPainter.most + 1));
    expect(canvas.icons.first.radius, about(MarkerPainter.radius));
    expect(canvas.rings, 1, reason: 'round the selected one');
  });

  test('a flat view shows every one on the screen, and its label', () {
    final lamps = [
      for (var i = 0; i < 400; i++) at((i % 20) * 10, (i ~/ 20) * 10, 0),
    ];
    final view = GameCameraEditorView.of(OutputCamera())..viewportSize = size;
    final onScreen = lamps
        .where(
          (e) => (ui.Offset.zero & size)
              .inflate(MarkerPainter.radius)
              .contains(
                view.worldToScreen(
                  e.getComponent<TransformComponent>()!.position.toOffset(),
                ),
              ),
        )
        .length;
    expect(onScreen, greaterThan(MarkerPainter.most));
    final canvas = paint(MarkerPainter(), lamps, view: view);
    expect(canvas.icons, hasLength(onScreen));
    for (final icon in canvas.icons) {
      expect(icon.radius, about(MarkerPainter.radius));
    }
    expect(canvas.texts, onScreen);
  });

  test('the one under the pointer is named', () {
    final painter = MarkerPainter();
    final entity = at(0, 0, 0);
    for (var i = 0; i < 1000; i++) {
      entity.name = 'Lamp number $i';
      final canvas = paint(painter, [entity], hovered: entity);
      expect(canvas.texts, 1);
      expect(canvas.rings, 1);
    }
  });

  test('two icons of one entity stand side by side', () {
    final painter = MarkerPainter(), entity = at(0, 0, 0), canvas = _Drawn();
    const ear = EditorMarker(
      id: 'ear',
      components: [TransformComponent],
      icon: IconData(0xe310, fontFamily: 'MaterialIcons'),
      color: ui.Color(0xFF80DEEA),
    );
    painter.paint(
      canvas,
      [lamp, ear],
      (_) => [entity],
      ahead(),
      size,
      isShown: (_) => true,
      isSelected: (_) => false,
    );
    expect(canvas.calls, 1);
    final [a, b] = canvas.icons;
    expect((a.at - b.at).distance, greaterThan(MarkerPainter.radius * 2));
  });

  test('a click finds the nearest icon it is on', () {
    final painter = MarkerPainter(), view = ahead();
    final near = at(0, 0, 0), far = at(0, 0, 30);
    paint(painter, [far, near], view: view);
    expect(painter.iconAt(view, const ui.Offset(405, 296))?.entity, near);
    expect(painter.iconAt(view, const ui.Offset(440, 300)), isNull);
    painter.clear(view);
    expect(painter.iconAt(view, const ui.Offset(400, 300)), isNull);
  });

  group('behind something', () {
    late double now;
    late Set<Entity> behind;
    late int rays;
    late IconSight sight;
    setUp(() {
      now = 0;
      rays = 0;
      behind = {};
      sight = IconSight(
        (entity, eye, at) {
          rays++;
          return behind.contains(entity);
        },
        clock: () => now,
        longest: const Duration(seconds: 1),
      );
    });
    tearDown(() => EditorMetrics.apply(const OverlayUiSettings.defaults()));

    _Drawn after(
      double seconds,
      MarkerPainter painter,
      List<Entity> lamps,
      EditorView view, {
      Entity? selected,
    }) {
      late _Drawn canvas;
      for (final end = now + seconds; now < end; now += 1 / 60) {
        canvas = paint(
          painter,
          lamps,
          view: view,
          sight: sight,
          selected: selected,
        );
      }
      return canvas;
    }

    test('an icon is faint, and a click on it finds it second', () {
      final painter = MarkerPainter(), view = ahead();
      final open = at(-2, 0, 0), walled = at(2, 0, 0);
      behind = {walled};
      final canvas = after(1, painter, [open, walled], view);
      final [a, b] = [...canvas.icons]
        ..sort((a, b) => a.at.dx > b.at.dx ? 1 : -1);
      expect(a.alpha, about(1));
      expect(b.alpha, about(MarkerPainter.dimmed));
      expect(painter.iconAt(view, a.at)!.inSight, isTrue);
      expect(painter.iconAt(view, b.at)!.inSight, isFalse);
      // The selected one is drawn in full all the same.
      final now = after(0.2, painter, [open, walled], view, selected: walled);
      expect(now.icons.map((i) => i.alpha), everyElement(about(1)));
    });

    test('it is left out, or drawn all the same, as the settings say', () {
      final painter = MarkerPainter(), view = ahead(), walled = at(2, 0, 0);
      behind = {walled};
      EditorMetrics.apply(
        const OverlayUiSettings.defaults().copyWith(
          iconsBehind: IconsBehind.hidden,
        ),
      );
      expect(after(1, painter, [walled], view).icons, isEmpty);
      EditorMetrics.apply(
        const OverlayUiSettings.defaults().copyWith(
          iconsBehind: IconsBehind.shown,
        ),
      );
      rays = 0;
      expect(after(1, painter, [walled], view).icons.single.alpha, about(1));
      expect(rays, 0, reason: 'nothing to know');
    });

    test('it comes and goes by degrees', () {
      final painter = MarkerPainter(), view = ahead(), one = at(0, 0, 0);
      after(1, painter, [one], view);
      behind = {one};
      view as OrbitFlyEditorView
        ..distance = 9
        ..sync();
      final seen = <double>{};
      for (var i = 0; i < 40; i++) {
        seen.add(after(1 / 60, painter, [one], view).icons.single.alpha);
      }
      expect(seen.length, greaterThan(5));
      expect(seen.last, about(MarkerPainter.dimmed));
    });

    test('few rays: so many a frame, fewer while still', () {
      final painter = MarkerPainter(), view = ahead();
      final lamps = [for (var i = 0; i < 100; i++) at(0, 0, i.toDouble())];
      paint(painter, lamps, view: view, sight: sight);
      expect(rays, IconSight.raysAFrame);
      after(1, painter, lamps, view);
      expect(rays, 100, reason: 'each once');
      // Nothing has moved: again only now and then.
      after(4, painter, lamps, view);
      expect(rays, lessThanOrEqualTo(300));
      expect(sight.length, 100);
    });

    test('dear rays wait for the next frame, and all have their turn', () {
      final painter = MarkerPainter(), view = ahead();
      // From the nearest to the farthest, handed over the other way round.
      final lamps = [for (var i = 0; i < 20; i++) at(0, 0, i.toDouble())];
      final asked = <Entity>[];
      sight = IconSight(
        (entity, eye, at) {
          asked.add(entity);
          final took = Stopwatch()..start();
          while (took.elapsedMicroseconds < 600) {}
          return false;
        },
        clock: () => now,
        longest: const Duration(milliseconds: 1),
      );
      paint(painter, [...lamps.reversed], view: view, sight: sight);
      expect(asked.length, inInclusiveRange(1, 2));
      expect(asked.first, lamps.first, reason: 'the nearest first');
      after(0.5, painter, lamps, view);
      expect(asked, hasLength(20));
      expect(asked.toSet(), lamps.toSet());
    });
  });
}
