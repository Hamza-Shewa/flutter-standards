import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';
import 'package:flutter_standards_rules/src/semantic_ids.dart';
import 'package:flutter_standards_rules/src/standard_rule.dart';
import 'package:flutter_standards_rules/src/strings.dart';
import 'package:flutter_standards_rules/src/words.dart';

class SemanticIdCustomerData extends StandardRule {
  SemanticIdCustomerData() : super(code);

  static const code = LintCode(
    'semantic_id_customer_data',
    "The semantic ID contains '{0}', which looks like customer data.",
    correctionMessage: 'Use an internal id or the position in the list.',
  );

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) =>
      registry.addNamedArgument(this, _Visitor(this));
}

const _customerData = {
  'acc no', 'acc number', 'account no', 'account number', 'card no', //
  'card number', 'customer name', 'email', 'iban', 'mobile', 'msisdn',
  'national id', 'national number', 'pan', 'passport number', 'phone',
};

/// Last words that make the value harmless, such as `phoneIndex`.
const _harmless = {
  'count', 'id', 'idx', 'index', 'key', 'length', 'position', 'type', //
};

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final StandardRule rule;

  @override
  void visitNamedArgument(NamedArgument node) {
    if (!isSemanticId(node)) return;
    for (final outcome in outcomesOf(node.argumentExpression)) {
      if (outcome is StringLiteral) {
        _checkLiteral(outcome);
      } else {
        _check(outcome);
      }
    }
  }

  void _checkLiteral(StringLiteral literal) {
    if (literal is AdjacentStrings) literal.strings.forEach(_checkLiteral);
    if (literal is! StringInterpolation) return;
    for (final part in literal.elements) {
      if (part is InterpolationExpression) {
        outcomesOf(part.expression).forEach(_check);
      }
    }
  }

  void _check(Expression value) {
    // A flag or an enum, such as `isMobile`, says nothing about the customer.
    final type = value.staticType;
    if (type is! InterfaceType ||
        type.isDartCoreBool ||
        type.element is EnumElement) {
      return;
    }
    final names = _namesOf(value);
    if (names.any(_isCustomerData)) rule.report(value, [value.toSource()]);
  }
}

bool _isCustomerData(String name) {
  final words = wordsOf(name);
  return words.isNotEmpty &&
      _customerData.any(
        (data) =>
            containsPhrase(words, data) &&
            (words.join(' ').endsWith(data) || !_harmless.contains(words.last)),
      );
}

/// The names that say what [value] holds. `card.number` also gives
/// `card_number`, and `phone.trim()` also gives `phone`.
Iterable<String> _namesOf(Expression? value) => switch (value) {
  SimpleIdentifier(:final name) => [name],
  PrefixedIdentifier(:final prefix, :final identifier) => [
    identifier.name,
    '${prefix.name}_${identifier.name}',
  ],
  PropertyAccess(:final realTarget, :final propertyName) => [
    propertyName.name,
    for (final name in _namesOf(realTarget)) '${name}_${propertyName.name}',
  ],
  MethodInvocation(:final realTarget, :final methodName) => [
    methodName.name,
    if (realTarget?.staticType?.isDartCoreString ?? false)
      ..._namesOf(realTarget),
  ],
  PostfixExpression(:final operand) => _namesOf(operand),
  ParenthesizedExpression(:final expression) => _namesOf(expression),
  IndexExpression(:final realTarget, index: final StringLiteral key) => [
    ?key.stringValue,
    ..._namesOf(realTarget),
  ],
  _ => const [],
};
