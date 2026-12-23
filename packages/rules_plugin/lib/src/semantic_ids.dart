import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_standards_rules/src/types.dart';

/// The parameter names that carry a semantic ID.
const semanticIdNames = {'identifier', 'semanticsIdentifier', 'semanticId'};

/// Whether [argument] sets a semantic ID.
bool isSemanticId(Argument argument) {
  if (argument is! NamedArgument) return false;
  final name = argument.name.lexeme;
  if (!semanticIdNames.contains(name)) return false;
  // `identifier` alone is a common name, so it only counts on UI classes.
  if (name != 'identifier') return true;
  final receiver = receivingClass(argument);
  return receiver != null &&
      (isWidget(receiver) || isFromPackage(receiver, 'flutter'));
}

/// Whether [arguments] sets a semantic ID that is not the literal `null`.
bool setsSemanticId(ArgumentList arguments) => arguments.arguments.any(
  (a) => isSemanticId(a) && a.argumentExpression is! NullLiteral,
);
