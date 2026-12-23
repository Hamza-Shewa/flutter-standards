import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:flutter_standards_rules/src/standard_rule.dart';
import 'package:flutter_standards_rules/src/types.dart';

class BlocName extends StandardRule {
  BlocName() : super(code);

  static const code = LintCode(
    'bloc_name',
    "The class '{0}' extends {1}, but its name does not end in '{1}'.",
    correctionMessage: "Rename the class so that it ends in '{1}'.",
  );

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) =>
      registry.addClassDeclaration(this, _Visitor(this));
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final StandardRule rule;

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final element = node.declaredFragment?.element;
    final name = node.namePart.typeName;
    for (final base in ['Bloc', 'Cubit']) {
      if (inheritsFrom(element, base, 'bloc') && !name.lexeme.endsWith(base)) {
        rule.report(name, [name.lexeme, base]);
      }
    }
  }
}
