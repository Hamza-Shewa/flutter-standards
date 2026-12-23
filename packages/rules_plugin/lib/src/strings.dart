import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';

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
