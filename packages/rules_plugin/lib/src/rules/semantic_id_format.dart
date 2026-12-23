import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:flutter_standards_rules/src/semantic_ids.dart';
import 'package:flutter_standards_rules/src/standard_rule.dart';
import 'package:flutter_standards_rules/src/strings.dart';

class SemanticIdFormat extends StandardRule {
  SemanticIdFormat() : super(code);

  static const code = LintCode(
    'semantic_id_format',
    "The semantic ID {0} is not in the format 'area.screen.element'.",
    correctionMessage:
        "Use lower-case letters, digits and '_', separate the parts with dots, "
        "and leave out line numbers such as 'l92'.",
  );

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) =>
      registry.addNamedArgument(this, _Visitor(this));
}

/// Stands for an interpolated value, which can hold any valid text.
const _any = '*';

final _part = RegExp(r'^[a-z0-9_*]+$');
final _lineNumber = RegExp(r'^l\d+$');

bool _isValid(String id) {
  final parts = id.split('.');
  return (parts.length > 1 || id.contains(_any)) &&
      parts.every((p) => _part.hasMatch(p) && !_lineNumber.hasMatch(p));
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final StandardRule rule;

  @override
  void visitNamedArgument(NamedArgument node) {
    if (!isSemanticId(node)) return;
    for (final outcome in outcomesOf(node.argumentExpression)) {
      // shortcut: a joined id ('a.' + b) is skipped, because each side is only
      // half an id. Join the sides here if that style ever becomes common.
      if (outcome.parent is BinaryExpression) continue;
      // An int cannot bring its own dots, so 'button$index' still needs one.
      final id = outcome is StringLiteral
          ? textOf(
              outcome,
              (e) =>
                  e.expression.staticType?.isDartCoreInt ?? false ? '0' : _any,
            )
          : constantTextOf(outcome);
      if (id != null && !_isValid(id)) {
        rule.report(outcome, [outcome.toSource()]);
      }
    }
  }
}
