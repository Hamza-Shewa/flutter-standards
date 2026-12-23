import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/syntactic_entity.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/error/error.dart';
import 'package:flutter_standards_rules/src/types.dart';

/// A rule that only runs on hand-written code in `lib/`.
abstract class StandardRule extends AnalysisRule {
  StandardRule(this.diagnosticCode)
    : super(
        name: diagnosticCode.lowerCaseName,
        description: diagnosticCode.problemMessage,
      );

  @override
  final LintCode diagnosticCode;

  late RuleContext _context;

  /// Registers the visitor of this rule.
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context);

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    if (!context.isInLibDir) return;
    _context = context;
    registerVisitor(registry, context);
  }

  /// The package that is being analyzed.
  String? get currentPackage => packageOf(_context.libraryElement?.uri);

  void report(SyntacticEntity entity, [List<Object> arguments = const []]) {
    // A library can mix hand-written and generated parts, so ask per unit.
    if (_isGenerated(_context.currentUnit)) return;
    reportAtOffset(entity.offset, entity.length, arguments: arguments);
  }
}

final _generatedPath = RegExp(
  r'\.(g|gr|gen|freezed|config|mocks|pb|pbenum|pbjson|pbserver)\.dart$',
);
final _generatedHeader = RegExp(
  r'generated (code|file)|do not (modify|edit)|automatically generated',
  caseSensitive: false,
);

bool _isGenerated(RuleContextUnit? unit) {
  if (unit == null) return false;
  if (_generatedPath.hasMatch(unit.file.path)) return true;
  Token? comment = unit.unit.beginToken.precedingComments;
  while (comment != null) {
    if (_generatedHeader.hasMatch(comment.lexeme)) return true;
    comment = comment.next;
  }
  return false;
}
