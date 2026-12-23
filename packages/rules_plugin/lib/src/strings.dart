import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/element/element.dart';

/// The expressions that [expression] can evaluate to, looking through
/// parentheses, conditions, `??`, `+` and `switch`.
Iterable<Expression> outcomesOf(Expression expression) => switch (expression) {
  ParenthesizedExpression(:final expression) => outcomesOf(expression),
  ConditionalExpression(:final thenExpression, :final elseExpression) => [
    ...outcomesOf(thenExpression),
    ...outcomesOf(elseExpression),
  ],
  BinaryExpression(:final leftOperand, :final operator, :final rightOperand)
      when operator.type == TokenType.QUESTION_QUESTION ||
          operator.type == TokenType.PLUS =>
    [...outcomesOf(leftOperand), ...outcomesOf(rightOperand)],
  SwitchExpression(:final cases) => [
    for (final c in cases) ...outcomesOf(c.expression),
  ],
  _ => [expression],
};

/// The text of [literal], with each interpolation replaced by [fill].
String textOf(
  StringLiteral literal,
  String Function(InterpolationExpression) fill,
) => switch (literal) {
  SimpleStringLiteral(:final value) => value,
  AdjacentStrings(:final strings) => strings.map((s) => textOf(s, fill)).join(),
  StringInterpolation(:final elements) =>
    elements
        .map(
          (e) => switch (e) {
            InterpolationString(:final value) => value,
            InterpolationExpression() => fill(e),
          },
        )
        .join(),
};

/// The text of the constant that [expression] names, such as `Labels.pay`.
String? constantTextOf(Expression expression) {
  final element = switch (expression) {
    Identifier(:final element) => element,
    PropertyAccess(:final propertyName) => propertyName.element,
    _ => null,
  };
  final variable = element is GetterElement ? element.variable : element;
  // A parameter also has a constant value: its default.
  return variable is VariableElement && variable.isConst
      ? variable.computeConstantValue()?.toStringValue()
      : null;
}
