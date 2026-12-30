// The 3-D gizmo's handles: only those that can be used the way they are
// seen, at the size the settings say, lit under the pointer; its middle,
// which moves across the view; and what a drag says it has done.
import 'dart:math' as math;

import 'dart:ui' show PointMode;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart' hide Matrix4;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine_editor/src/plugin/viewport_input.dart';
import 'package:just_game_engine_editor/src/viewport/gizmos/gizmo_2d_painter.dart';
import 'package:just_game_engine_editor/src/viewport/gizmos/gizmo_3d_drag_solver.dart';
import 'package:just_game_engine_editor/src/viewport/gizmos/gizmo_3d_painter.dart';
import 'package:just_game_engine_editor/src/viewport/gizmos/marker_painter.dart';

const Size _size = Size(800, 600);

/// 20 m from the origin, looking [yaw] round and [pitch] down.
OrbitFlyEditorView _view(double yaw, double pitch) =>
    OrbitFlyEditorView.of(OutputCamera(viewportSize: _size))
      ..viewportSize = _size
      ..pivot.setZero()
      ..distance = 20
      ..yaw = yaw
      ..pitch = pitch
      ..sync();

/// Counts what is drawn, and keeps the colours of the lines.
class _Canvas implements Canvas {
  final List<Color> strokes = [];
  int points = 0, vertices = 0;

  @override
  void drawPath(Path path, Paint paint) {
    if (paint.style == PaintingStyle.stroke) strokes.add(paint.color);
  }

  @override
  void drawRawPoints(PointMode mode, Object points, Paint paint) =>
      this.points++;

  @override
  void drawVertices(Object vertices, BlendMode mode, Paint paint) =>
      this.vertices++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => EditorMetrics.apply(const OverlayUiSettings.defaults()));

  late World world;
  late EditorSceneState state;
  late Entity entity;
  setUp(() {
    world = World()..initialize();
    state = EditorSceneState()..setGridSnapping(enabled: false, gridSize: 32);
    entity = world.createEntityWithComponents([
      TransformComponent(),
    ], name: 'Box');
    state.selectEntity(entity);
  });
  tearDown(() => world.dispose());

  Vector3 position() => entity.getComponent<TransformComponent>()!.position;

  test('an arrow that points at the viewer is not there to take hold of', () {
    final ahead = Gizmo3DPainter.of(entity, _view(0, 0))!;
    expect(ahead.armShown(2), 0);
    expect(ahead.armShown(0), 1);
    expect(
      ahead.handleAt(ahead.tips[2]! + const Offset(9, 9), TransformMode.move),
      GizmoHandle.none,
    );
    // Seen from the side it is.
    final side = Gizmo3DPainter.of(entity, _view(0.8, -0.4))!;
    expect(side.armShown(2), 1);
    expect(
      side.handleAt(side.tips[2]!, TransformMode.move),
      GizmoHandle.translateZ,
    );
  });

  test('a square seen from its edge is not there; the others face the '
      'viewer', () {
    final ahead = Gizmo3DPainter.of(entity, _view(0, 0))!;
    expect(ahead.planeShown(0, 2), 0);
    expect(ahead.planeShown(0, 1), 1);
    for (final yaw in [0.7, 2.2, 3.9, 5.4]) {
      final gizmo = Gizmo3DPainter.of(entity, _view(yaw, -0.5))!;
      for (final (a, b, handle) in [
        (0, 1, GizmoHandle.translateXY),
        (0, 2, GizmoHandle.translateXZ),
        (1, 2, GizmoHandle.translateYZ),
      ]) {
        final quad = gizmo.plane(a, b)!;
        final middle = quad.reduce((p, q) => p + q) / 4;
        expect(gizmo.handleAt(middle, TransformMode.move), handle);
      }
    }
  });

  test('only the near half of a ring is drawn, all of one that faces', () {
    final gizmo = Gizmo3DPainter.of(entity, _view(0.7, -0.5))!;
    for (var i = 0; i < 3; i++) {
      final half = gizmo.ring(i).fold(0, (n, run) => n + run.length);
      final whole = gizmo
          .ring(i, whole: true)
          .fold(0, (n, run) => n + run.length);
      expect(half, lessThan(whole * 0.56));
      expect(half, greaterThan(whole * 0.45));
      expect(gizmo.ring(i), hasLength(1), reason: 'one line');
    }
    final above = Gizmo3DPainter.of(entity, _view(0, -math.pi / 2))!;
    expect(above.ring(1).single, hasLength(65));
  });

  test('it is as big as the Handle size setting makes it', () {
    final view = _view(0.7, -0.5);
    final usual = Gizmo3DPainter.of(entity, view)!.length;
    EditorMetrics.apply(
      const OverlayUiSettings.defaults().copyWith(gizmoScale: 1.5),
    );
    final gizmo = Gizmo3DPainter.of(entity, view)!;
    expect(gizmo.length, closeTo(usual * 1.5, 1e-9));
    expect(gizmo.viewRing, Gizmo3DPainter.viewRingRadius * 1.5);
  });

  test('the middle moves it across the view', () {
    final view = _view(0.6, -0.3);
    final gizmo = Gizmo3DPainter.of(entity, view)!;
    expect(
      gizmo.handleAt(gizmo.origin, TransformMode.move),
      GizmoHandle.translateView,
    );
    expect(
      gizmo.handleAt(gizmo.origin, TransformMode.all),
      GizmoHandle.scaleUniform,
    );
    final solver = Gizmo3DDragSolver(state)..begin(entity, gizmo.origin);
    final to = gizmo.origin + const Offset(60, -40);
    solver.update(GizmoHandle.translateView, entity, to, view);
    expect((view.projectToScreen(position())! - to).distance, lessThan(0.01));
    // As far from the viewer as it was.
    expect(position().dot(gizmo.toViewer), closeTo(0, 1e-6));
  });

  group('a drag says what it has done', () {
    late OrbitFlyEditorView view;
    late Gizmo3DDragSolver solver;
    setUp(() {
      view = _view(0, -0.6);
      solver = Gizmo3DDragSolver(state);
    });

    void drag(GizmoHandle handle, Vector3 from, Vector3 to, {double? exact}) {
      solver.begin(entity, view.projectToScreen(from)!);
      solver.exact = exact;
      solver.update(handle, entity, view.projectToScreen(to)!, view);
    }

    test('a move: how far, along which axes', () {
      expect(solver.measure, isNull);
      drag(GizmoHandle.translateX, Vector3.zero(), Vector3(1.25, 0, 0));
      expect(solver.measure!.label, 'X +1.25 m');
      drag(GizmoHandle.translateXZ, position(), Vector3(0.25, 0, 2));
      expect(solver.measure!.label, 'X \u22121.00  Z +2.00 m');
      solver.end();
      expect(solver.measure, isNull);
    });

    test('a turn: its angle, and the steps it snaps in', () {
      drag(GizmoHandle.rotateY, Vector3(1, 0, 0), Vector3(1, 0, 1));
      expect(solver.measure!.label, '+45°');
      expect(solver.measure!.step, 0);
      expect(solver.measure!.turnFrom!.x, closeTo(1, 1e-6));
      solver.end();
      state.setGridSnapping(enabled: true, gridSize: 32);
      drag(GizmoHandle.rotateY, Vector3(1, 0, 0), Vector3(1, 0, 1.1));
      expect(solver.measure!.step, closeTo(math.pi / 12, 1e-9));
    });

    test('a scale: how many times bigger', () {
      drag(GizmoHandle.scaleX, Vector3(1, 0, 0), Vector3(1.5, 0, 0));
      expect(solver.measure!.label, '×1.50');
      solver.end();
      drag(
        GizmoHandle.scaleUniform,
        Vector3.zero(),
        Vector3(1, 0, 0),
        exact: 2,
      );
      expect(solver.measure!.label, '×2.00');
    });
  });

  group('under the pointer', () {
    late OrbitFlyEditorView view;
    late ViewportInput input;
    late MarkerPainter icons;
    late Entity lamp;
    final marker = EditorMarker(
      id: 'lamp',
      components: const [TransformComponent],
      icon: const IconData(0xe3ab, fontFamily: 'MaterialIcons'),
      color: const Color(0xFFFFD54F),
    );

    setUp(() {
      view = _view(0.6, -0.3);
      icons = MarkerPainter();
      lamp = world.createEntityWithComponents([
        TransformComponent(position: Vector3(-5, -3, 0)),
      ], name: 'Lamp');
      input = ViewportInput(
        world: () => world,
        sceneState: state,
        camera: () => view,
        designer: () => null,
        gridSize: () => 32,
        isActive: () => true,
        isAuthoring: () => true,
        transformMode: () => TransformMode.move,
        iconAt: (screen) => icons.iconAt(view, screen),
      )..updateCanvasSize(_size);
      icons.paint(
        _Canvas(),
        [marker],
        (_) => [lamp],
        view,
        _size,
        isShown: (_) => true,
        isSelected: (_) => false,
      );
    });

    void hover(Offset at) =>
        input.onPointerHover(PointerHoverEvent(position: at));

    test('a handle lights up, and is let go of', () {
      final gizmo = Gizmo3DPainter.of(entity, view)!;
      hover(gizmo.tips[1]!);
      expect(input.litHandle, GizmoHandle.translateY);
      expect(input.activeHandle, GizmoHandle.none, reason: 'not dragged');
      hover(const Offset(20, 20));
      expect(input.litHandle, GizmoHandle.none);
      hover(gizmo.tips[1]!);
      input.onPointerExit();
      expect(input.litHandle, GizmoHandle.none);
    });

    test('an icon lights up, and a click on it selects what it stands for', () {
      final at = view.projectToScreen(Vector3(-5, -3, 0))! + const Offset(8, 6);
      hover(at);
      expect(input.hoveredIcon, lamp);
      expect(input.entityAt(at), lamp);
      input
        ..onPointerDown(PointerDownEvent(position: at))
        ..onPointerUp(PointerUpEvent(position: at));
      expect(state.selectedEntity.value, lamp);
      hover(const Offset(20, 20));
      expect(input.hoveredIcon, isNull);
    });

    test('what cannot be picked has no icon to click', () {
      final locked = ViewportInput(
        world: () => world,
        sceneState: state,
        camera: () => view,
        designer: () => null,
        gridSize: () => 32,
        isActive: () => true,
        isAuthoring: () => true,
        isPickable: (e) => e != lamp,
        iconAt: (screen) => icons.iconAt(view, screen),
      )..updateCanvasSize(_size);
      final at = view.projectToScreen(Vector3(-5, -3, 0))!;
      locked.onPointerHover(PointerHoverEvent(position: at));
      expect(locked.hoveredIcon, isNull);
      expect(locked.entityAt(at), isNull);
    });
  });

  test('the lit handle is drawn in the highlight, and alone in a drag', () {
    final view = _view(0.6, -0.3);
    final gizmo = Gizmo3DPainter.of(entity, view)!;
    final lit = gizmoHighlight.toARGB32();
    bool drawsLit(_Canvas c) => c.strokes.any((s) => s.toARGB32() == lit);

    final plain = _Canvas(), hovered = _Canvas(), dragged = _Canvas();
    paintGizmo3D(plain, gizmo, mode: TransformMode.move);
    expect(drawsLit(plain), isFalse);
    paintGizmo3D(
      hovered,
      gizmo,
      mode: TransformMode.move,
      active: GizmoHandle.translateX,
    );
    expect(drawsLit(hovered), isTrue);
    final solver = Gizmo3DDragSolver(state)..begin(entity, gizmo.tips[0]!);
    solver.update(
      GizmoHandle.translateX,
      entity,
      gizmo.tips[0]! + const Offset(40, 0),
      view,
    );
    paintGizmo3D(
      dragged,
      Gizmo3DPainter.of(entity, view)!,
      mode: TransformMode.move,
      active: GizmoHandle.translateX,
      drag: solver.measure,
    );
    expect(drawsLit(dragged), isTrue);
    for (final axis in [1, 2]) {
      expect(
        dragged.strokes.map((s) => s.toARGB32() & 0xFFFFFF),
        isNot(contains(gizmoAxisColors[axis].toARGB32() & 0xFFFFFF)),
      );
    }
  });

  test('the ground grid is one draw call', () {
    final canvas = _Canvas();
    paintPlaneGrid(canvas, _view(0.6, -0.3), step: 1);
    expect(canvas.points, 0);
    expect(canvas.vertices, 1);
  });
}
