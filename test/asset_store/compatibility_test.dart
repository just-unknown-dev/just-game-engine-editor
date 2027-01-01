// Engine and editor ranges in the store window: only versions made for the
// project's engine and editor are listed and installed, the rest say why,
// and an installed plugin the project has outgrown is a problem.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_asset_store/just_asset_store.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_editor_core/just_editor_core.dart';
import 'package:just_game_engine_editor/src/asset_store/store_checks.dart';
import 'package:just_game_engine_editor/src/asset_store/store_controller.dart';
import 'package:just_game_engine_editor/src/asset_store/ui/store_workspace.dart';

import '../support/real_io.dart';
import 'support/store_fixtures.dart';

/// Made for engine 3, which the test project ([projectDir]) doesn't run.
const engine3 = {
  'just_game_engine': '^3.0.0',
  'just_game_engine_editor': '^0.2.0',
};

/// A tool whose 1.0.0 fits the project and whose 2.0.0 is made for engine
/// 3, and a kit with only a version made for an older editor.
SourceConfig mixedCatalog() => buildCatalog(tempDir('catalog'), const [
  Item(
    'just_tool',
    name: 'Handy Tool',
    kind: ItemKind.editorExtension,
    category: 'editors',
    modules: ['HandyModule'],
    versions: ['1.0.0', '2.0.0'],
    versionRequires: {'2.0.0': engine3},
  ),
  Item(
    'just_old',
    name: 'Old Kit',
    kind: ItemKind.kit,
    category: 'editors',
    requires: {
      'just_game_engine': '^2.0.0',
      'just_game_engine_editor': '^0.1.0',
    },
  ),
  Item('just_art_knight', name: 'Knight'),
]);

/// Pub resolved [project] again, with engine [engine].
void resolveWith(Directory project, String engine) {
  final file = File('${project.path}/.dart_tool/package_graph.json');
  final graph = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  for (final p in (graph['packages'] as List).cast<Map<String, Object?>>()) {
    if (p['name'] == 'just_game_engine') p['version'] = engine;
  }
  file.writeAsStringSync(jsonEncode(graph));
}

void main() {
  late Directory project;

  Future<StoreController> controller() async {
    final c = StoreController(
      scope: storeScope(),
      root: project.path,
      sources: [mixedCatalog()],
      cacheDir: tempDir('cache').path,
      pub: FakePub(),
    );
    addTearDown(c.dispose);
    await c.load();
    return c;
  }

  setUp(() => project = projectDir());

  test('only versions that fit are offered; what fits nothing is listed '
      'only to a search', () async {
    final c = await controller();
    expect(c.projectVersions!['just_game_engine'], Version(2, 1, 3));
    expect(
      [for (final v in c.versionsOf('just_tool')) '${v.version}'],
      ['1.0.0'],
    );
    expect('${c.pick('just_tool')!.version}', '1.0.0');
    expect(c.fits('just_tool'), isTrue);
    expect(
      c.newestProblem('just_tool'),
      'Handy Tool 2.0.0 needs Just Game Engine ^3.0.0; this project has '
      '2.1.3.',
    );

    expect(c.fits('just_old'), isFalse);
    expect(c.versionsOf('just_old'), isEmpty);
    expect(c.shown.map((e) => e.item.id), ['just_tool', 'just_art_knight']);
    expect(c.categoryCounts, {'editors': 1, 'characters': 1});
    c.search('old');
    expect(c.shown.single.item.id, 'just_old');
    expect(
      c.newestProblem('just_old'),
      'Old Kit 1.0.0 needs Just Game Engine Editor ^0.1.0; this project has '
      '0.2.0.',
    );
    final plan = c.planInstall('just_old')!;
    expect(plan.canApply, isFalse);
    expect(plan.blockers.single.message, c.newestProblem('just_old'));
  });

  test('installing takes the version that fits, and no update is offered '
      'for one that does not', () async {
    final c = await controller();
    final plan = c.planInstall('just_tool')!;
    expect('${plan.changes.single.version!.version}', '1.0.0');
    await c.apply(plan);
    expect(c.installed('just_tool')!.version, '1.0.0');
    expect(c.updateFor('just_tool'), isNull);
    expect(c.updates, isEmpty);
  });

  test(
    'the installer checks again, against what pub resolved just then',
    () async {
      final c = await controller();
      final plan = c.planInstall('just_tool')!;
      expect(plan.canApply, isTrue);
      // Pub moved the engine on between the plan and the click.
      resolveWith(project, '3.0.0');
      await expectLater(
        c.apply(plan),
        throwsA(
          isA<InstallFailure>()
              .having(
                (f) => f.message,
                'message',
                'Handy Tool 1.0.0 needs Just Game Engine ^2.1.0; this project '
                    'has 3.0.0.',
              )
              .having((f) => f.state, 'state', InstallFailureState.untouched),
        ),
      );
      expect(Directory('${project.path}/plugins').existsSync(), isFalse);
    },
  );

  test('an installed plugin the project has outgrown is a problem', () async {
    final c = await controller();
    await c.apply(c.planInstall('just_tool')!);
    File('${project.path}/lib/main_editor.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        "import 'editor/store_modules.g.dart';\nvoid main() => storeModules();\n",
      );
    final checks = StoreChecks(c, every: Duration.zero);
    final context = ValidationContext(
      scope: c.scope,
      projectRoot: project.path,
    );
    expect(checks.check(context), isEmpty);
    resolveWith(project, '3.0.0');
    final problem = checks.check(context).single;
    expect(
      problem.message,
      'Handy Tool 1.0.0 works with Just Game Engine ^2.1.0; this project has '
      '3.0.0.',
    );
    expect(problem.hint, contains('Update it in the Asset Store'));
  });

  testWidgets('the details say why nothing fits, and Install is off', (
    tester,
  ) async {
    late StoreController c;
    await tester.runAsync(() async => c = await controller());
    c.search('old');
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StoreWorkspace(controller: c)),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text('Old Kit').evaluate().isNotEmpty,
      what: 'the grid',
    );
    // The card says so before it is opened.
    expect(find.text('Not for this project'), findsOneWidget);
    await tester.tap(find.text('Old Kit'));
    await pumpUntil(
      tester,
      () => find
          .widgetWithText(EditorButton, 'Not for this project')
          .evaluate()
          .isNotEmpty,
      what: 'the details',
    );
    final button = tester.widget<EditorButton>(
      find.widgetWithText(EditorButton, 'Not for this project'),
    );
    expect(button.onPressed, isNull);
    expect(
      find.textContaining(
        "No version is made for this project's engine and editor.",
      ),
      findsOneWidget,
    );
    // What it needs, against what the project has: the editor in red.
    final editor = tester.widget<Text>(
      find.text('Just Game Engine Editor ^0.1.0 · this project has 0.2.0'),
    );
    expect(editor.style!.color, EditorTheme.error);
    final engine = tester.widget<Text>(
      find.text('Just Game Engine ^2.0.0 · this project has 2.1.3'),
    );
    expect(engine.style!.color, isNot(EditorTheme.error));
  });

  testWidgets('a tool whose newest needs another engine offers the one that '
      'fits', (tester) async {
    late StoreController c;
    await tester.runAsync(() async => c = await controller());
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: StoreWorkspace(controller: c)),
      ),
    );
    await pumpUntil(
      tester,
      () => find.text('Handy Tool').evaluate().isNotEmpty,
      what: 'the grid',
    );
    await tester.tap(find.text('Handy Tool'));
    await pumpUntil(
      tester,
      () => find.widgetWithText(EditorButton, 'Install').evaluate().isNotEmpty,
      what: 'the details',
    );
    // One version fits: no menu, and the version shown is the one that does.
    expect(find.byType(EditorDropdown<Version>), findsNothing);
    expect(find.text('1.0.0'), findsWidgets);
    expect(
      find.textContaining('The newest version is not for this project.'),
      findsOneWidget,
    );
  });
}
