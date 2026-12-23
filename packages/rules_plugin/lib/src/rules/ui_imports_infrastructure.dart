import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';
import 'package:flutter_standards_rules/src/standard_rule.dart';
import 'package:flutter_standards_rules/src/types.dart';

class UiImportsInfrastructure extends StandardRule {
  UiImportsInfrastructure() : super(code);

  static const code = LintCode(
    'ui_imports_infrastructure',
    "UI code uses '{0}', which is network, storage or infrastructure code.",
    correctionMessage: 'Get the data from a bloc or a use case instead.',
  );

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) {
    if (!_isUi(context)) return;
    final visitor = _Visitor(this);
    registry
      ..addImportDirective(this, visitor)
      ..addNamedType(this, visitor);
  }
}

const _uiFolders = {'pages', 'screens', 'widgets'};
const _infrastructureFolders = {
  'infrastructure',
  'data_sources',
  'datasources',
};
const _infrastructurePackages = {
  'dio',
  'flutter_secure_storage',
  'hive',
  'hive_ce',
  'hive_ce_flutter',
  'hive_flutter',
  'http',
  'shared_preferences',
  'sqflite',
};

bool _isUi(RuleContext context) {
  final declarations = context.allUnits.expand((u) => u.unit.declarations);
  // The library that starts the app is the place that connects the parts.
  if (declarations.any(
    (d) => d is FunctionDeclaration && d.name.lexeme == 'main',
  )) {
    return false;
  }
  final classes = [
    for (final declaration in declarations)
      if (declaration is ClassDeclaration)
        ?declaration.declaredFragment?.element,
  ];
  if (classes.any((c) => isWidget(c) || inheritsFrom(c, 'State', 'flutter'))) {
    return true;
  }
  // Features often keep the bloc of a page next to it.
  if (classes.any((c) => inheritsFrom(c, 'BlocBase', 'bloc'))) return false;
  final segments = context.definingUnit.file.toUri().pathSegments;
  return segments
      .skip(segments.lastIndexOf('lib') + 1)
      .any(_uiFolders.contains);
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final StandardRule rule;

  @override
  void visitImportDirective(ImportDirective node) {
    final uri = node.libraryImport?.importedLibrary?.uri;
    if (uri == null) return;
    if (_infrastructurePackages.contains(packageOf(uri)) ||
        uri.pathSegments.any(_infrastructureFolders.contains)) {
      rule.report(node.uri, [node.uri.stringValue ?? '$uri']);
    }
  }

  // UI code may import dart:io for File or Platform, so only the client counts.
  @override
  void visitNamedType(NamedType node) {
    if (node.name.lexeme == 'HttpClient' &&
        (node.element?.library?.uri.isScheme('dart') ?? false)) {
      rule.report(node, ['HttpClient']);
    }
  }
}
