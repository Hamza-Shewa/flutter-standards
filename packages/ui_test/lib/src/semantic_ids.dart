import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

final _format = RegExp(r'^[a-z0-9_]+(\.[a-z0-9_]+)+$');
final _lineNumber = RegExp(r'(^|\.)l\d+(\.|$)');

/// Fails when a semantic identifier on the current screen is used twice or
/// does not have the form `area.screen.element`.
///
/// It reads what a screen reader or an automated test would find, so the test
/// must run with semantics on, which is the default in `testWidgets`.
void checkSemanticIds(WidgetTester tester) {
  final ids = <String>[];
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (data.identifier.isNotEmpty) ids.add(data.identifier);
    // The node already speaks for everything below it.
    if (node.mergeAllDescendantsIntoThisNode) return;
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  for (final view in tester.binding.renderViews) {
    final root = view.owner?.semanticsOwner?.rootSemanticsNode;
    if (root == null) {
      fail('Semantics are off, so semantic identifiers cannot be checked.');
    }
    visit(root);
  }

  final problems = [
    for (final id in ids.toSet()) ...[
      if (ids.where((other) => other == id).length > 1)
        '"$id" is used more than once.',
      if (!_format.hasMatch(id))
        '"$id" must look like area.screen.element: lower case letters, '
            'digits and _, separated by dots.',
      if (_lineNumber.hasMatch(id))
        '"$id" contains a line number, which changes on every edit.',
    ],
  ];
  if (problems.isNotEmpty) {
    fail('Semantic identifiers:\n  ${problems.join('\n  ')}');
  }
}
