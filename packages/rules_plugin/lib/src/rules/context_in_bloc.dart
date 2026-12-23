import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';
import 'package:flutter_standards_rules/src/standard_rule.dart';
import 'package:flutter_standards_rules/src/types.dart';

class ContextInBloc extends StandardRule {
  ContextInBloc() : super(code);

  static const code = LintCode(
    'context_in_bloc',
    "The bloc or cubit '{0}' uses BuildContext.",
    correctionMessage:
        'Emit a state and let the widget that listens use its own context.',
  );

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) {
    final visitor = _Visitor(this);
    registry
      ..addNamedType(this, visitor)
      ..addSimpleIdentifier(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final StandardRule rule;

  @override
  void visitNamedType(NamedType node) {
    if (isBuildContext(node.type)) _check(node);
  }

  // Catches a context that is read from another object, such as
  // `navigatorKey.currentContext`, where the type is never written.
  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final element = node.element;
    if (element is GetterElement && isBuildContext(element.returnType)) {
      _check(node, from: element.enclosingElement);
    }
  }

  void _check(AstNode node, {Element? from}) {
    final Element? owner = switch (node.thisOrAncestorMatching(
      (n) => n.parent is CompilationUnit,
    )) {
      ClassDeclaration(:final declaredFragment?) => declaredFragment.element,
      MixinDeclaration(:final declaredFragment?) => declaredFragment.element,
      ExtensionDeclaration(:final declaredFragment?) =>
        declaredFragment.element,
      _ => null,
    };
    final bloc = owner is ExtensionElement ? owner.extendedType.element : owner;
    // Their own context field or getter is reported where it is declared.
    if (from != owner &&
        from != bloc &&
        inheritsFrom(bloc, 'BlocBase', 'bloc')) {
      rule.report(node, [bloc!.name ?? '']);
    }
  }
}
