import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';
import 'package:flutter_standards_rules/src/standard_rule.dart';
import 'package:flutter_standards_rules/src/words.dart';

class MoneyAsDouble extends StandardRule {
  MoneyAsDouble() : super(code);

  static const code = LintCode(
    'money_as_double',
    "'{0}' is money stored as a double, which cannot hold every amount exactly.",
    correctionMessage:
        'Use a decimal type, or an int that counts the smallest unit.',
  );

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) {
    final visitor = _Visitor(this);
    registry
      ..addVariableDeclaration(this, visitor)
      ..addRegularFormalParameter(this, visitor)
      ..addMethodDeclaration(this, visitor)
      ..addFunctionDeclaration(this, visitor)
      ..addRecordTypeAnnotationNamedField(this, visitor)
      ..addRecordTypeAnnotationPositionalField(this, visitor);
  }
}

const _money = {
  'amount', 'amounts', 'balance', 'balances', 'cashback', 'commission', //
  'commissions', 'cost', 'costs', 'eur', 'fee', 'fees', 'gbp', 'money',
  'price', 'prices', 'salary', 'subtotal', 'usd',
};

/// Words that mean money only next to `total`.
const _moneyWithTotal = {
  'cash', 'charges', 'credit', 'debit', 'debt', 'due', 'paid', 'payable', //
};

/// Words that make the name a size, an effect, a rate or another unit, such as
/// `blurAmount`, `priceFontSize`, `feePercentage` or `amountInLiters`.
const _notMoney = {
  'alpha', 'angle', 'animation', 'blur', 'bottom', 'column', 'dx', 'dy', //
  'drag', 'elevation', 'extent', 'factor', 'flex', 'font', 'fraction', 'gap',
  'height', 'inset', 'kg', 'liters', 'litres', 'margin', 'offset', 'opacity',
  'padding', 'percent', 'percentage', 'position', 'progress', 'radius', 'rate',
  'ratio', 'rotation', 'scale', 'scroll', 'shadow', 'shake', 'shift', 'sigma',
  'size', 'slide', 'spacing', 'stroke', 'swipe', 'thickness', 'tilt', 'top',
  'turns', 'weight', 'white', 'width', 'zoom',
};

bool _isMoneyName(String name) {
  final words = wordsOf(name).toSet();
  if (words.any(_notMoney.contains)) return false;
  return words.any(_money.contains) ||
      words.contains('total') && words.any(_moneyWithTotal.contains);
}

/// Whether [type] is a double, or gives doubles, as `Future<double>`,
/// `List<double>` and `Map<String, double>` do.
bool _isDouble(DartType? type) {
  if (type is InterfaceType &&
      (type.isDartAsyncFuture ||
          type.isDartAsyncFutureOr ||
          type.isDartAsyncStream ||
          type.isDartCoreIterable ||
          type.isDartCoreList ||
          type.isDartCoreMap ||
          type.isDartCoreSet)) {
    return _isDouble(type.typeArguments.last);
  }
  return type?.isDartCoreDouble ?? false;
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final StandardRule rule;

  @override
  void visitVariableDeclaration(VariableDeclaration node) =>
      _check(node.name, node.declaredFragment?.element.type);

  // `this.amount` and `super.amount` repeat a field that is already reported.
  @override
  void visitRegularFormalParameter(RegularFormalParameter node) =>
      _check(node.name, node.declaredFragment?.element.type);

  @override
  void visitMethodDeclaration(MethodDeclaration node) =>
      _check(node.name, node.declaredFragment?.element.returnType);

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) =>
      _check(node.name, node.declaredFragment?.element.returnType);

  @override
  void visitRecordTypeAnnotationNamedField(
    RecordTypeAnnotationNamedField node,
  ) => _check(node.name, node.type.type);

  @override
  void visitRecordTypeAnnotationPositionalField(
    RecordTypeAnnotationPositionalField node,
  ) => _check(node.name, node.type.type);

  void _check(Token? name, DartType? type) {
    if (name != null && _isDouble(type) && _isMoneyName(name.lexeme)) {
      rule.report(name, [name.lexeme]);
    }
  }
}
