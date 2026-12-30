// The viewport's icons in a big level: only those on the screen, in 3-D the
// nearest of them, the farther smaller; what is selected always has its own.
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_game_engine_editor/src/viewport/gizmos/marker_painter.dart';

/// Keeps the discs drawn, and how many texts.
final class _Drawn implements ui.Canvas {
  final List<(ui.Offset, double)> discs = [];
  int texts = 0;

  @override
  void drawCircle(ui.Offset c, double radius, ui.Paint paint) =>
      discs.add((c, radius));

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
    bool Function(Entity)? isShown,
  }) {
    final canvas = _Drawn();
    painter.paint(
      canvas,
      lamp,
      entities,
      view ?? ahead(),
      size,
      isShown: isShown ?? (_) => true,
      isSelected: (e) => identical(e, selected),
    );
    expect(painter.drawn, canvas.discs.length);
    return canvas;
  }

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
    expect(canvas.discs.single.$1, const ui.Offset(400, 300));
    expect(canvas.discs.single.$2, MarkerPainter.radius);
    expect(canvas.texts, 2, reason: 'its icon and its label');
  });

  test('a hidden one is not drawn', () {
    final painter = MarkerPainter();
    expect(paint(painter, [at(0, 0, 0)], isShown: (_) => false).discs, isEmpty);
  });

  test('a street of lamps: the nearest, smaller with the distance', () {
    final lamps = [for (var i = 0; i < 400; i++) at(0, 0, i.toDouble())];
    final canvas = paint(MarkerPainter(), lamps);
    expect(canvas.discs, hasLength(MarkerPainter.most));
    final sizes = [for (final (_, r) in canvas.discs) r];
    // The farthest first, so the near ones lie over them.
    expect(sizes, [...sizes]..sort());
    expect(sizes.last, MarkerPainter.radius);
    expect(sizes.first, lessThan(MarkerPainter.radius * 0.6));
    // Labels only at the full-sized ones.
    final full = sizes.where((r) => r == MarkerPainter.radius).length;
    expect(canvas.texts, MarkerPainter.most + full);
  });

  test('as many as there is room for are all full-sized', () {
    final lamps = [
      for (var i = 0; i < MarkerPainter.most; i++) at(0, 0, i.toDouble()),
    ];
    final canvas = paint(MarkerPainter(), lamps);
    expect(canvas.discs, hasLength(MarkerPainter.most));
    expect(canvas.discs.every((d) => d.$2 == MarkerPainter.radius), isTrue);
  });

  test('the selected one keeps its icon, however far', () {
    final lamps = [for (var i = 0; i < 400; i++) at(0, 0, i.toDouble())];
    final canvas = paint(MarkerPainter(), lamps, selected: lamps.last);
    expect(canvas.discs, hasLength(MarkerPainter.most + 1));
    expect(canvas.discs.first.$2, MarkerPainter.radius);
  });

  test('a flat view shows every one on the screen', () {
    final lamps = [
      for (var i = 0; i < 400; i++) at((i % 20) * 10, (i ~/ 20) * 10, 0),
    ];
    final view = GameCameraEditorView.of(OutputCamera())
      ..viewportSize = size;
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
    expect(canvas.discs, hasLength(onScreen));
    expect(canvas.discs.every((d) => d.$2 == MarkerPainter.radius), isTrue);
  });

  test('labels change with what they name', () {
    final painter = MarkerPainter();
    final entity = at(0, 0, 0);
    for (var i = 0; i < 1000; i++) {
      entity.name = 'Lamp number $i';
      expect(paint(painter, [entity]).texts, 2);
    }
  });
}
