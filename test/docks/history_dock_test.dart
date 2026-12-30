// The History dock says which steps an AI assistant made.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_editor_core/host.dart';
import 'package:just_game_engine_editor/src/docks/history_dock.dart';

import '../support/test_scope.dart';

class _Step extends EditorCommand {
  _Step(this.label);

  @override
  final String label;

  @override
  void redo() {}

  @override
  void undo() {}
}

void main() {
  testWidgets("an assistant's step has a robot and its name, done and undone", (
    tester,
  ) async {
    final scope = testScope();
    scope.history
      ..pushApplied(_Step('Move Lamp'))
      ..pushApplied(
        AssistantCommand(by: 'Claude Code', command: _Step('Add Coin')),
      );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorScopeProvider(
            scope: scope,
            child: HistoryDock(history: ValueNotifier(scope.history)),
          ),
        ),
      ),
    );
    Finder robotOf(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Row)),
      matching: find.byIcon(Icons.smart_toy_outlined),
    );
    expect(robotOf('Add Coin (Claude Code)'), findsOneWidget);
    expect(robotOf('Move Lamp'), findsNothing);

    scope.history.undo();
    await tester.pump();
    expect(robotOf('Add Coin (Claude Code)'), findsOneWidget);
  });
}
