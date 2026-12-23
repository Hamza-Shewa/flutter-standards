import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';
import 'package:flutter_standards_rules/src/semantic_ids.dart';
import 'package:flutter_standards_rules/src/standard_rule.dart';
import 'package:flutter_standards_rules/src/types.dart';

class SemanticIdMissing extends StandardRule {
  SemanticIdMissing() : super(code);

  static const code = LintCode(
    'semantic_id_missing',
    "The user can tap or type in '{0}', but it has no semantic ID.",
    correctionMessage:
        'Pass a semantic ID to it, or wrap it in '
        "Semantics(identifier: 'area.screen.element').",
  );

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) =>
      registry.addInstanceCreationExpression(this, _Visitor(this));
}

const _callbacks = {
  'onChanged', 'onDoubleTap', 'onFieldSubmitted', 'onLongPress', //
  'onPressed', 'onSelected', 'onSubmitted', 'onTap', 'onTapDown', 'onTapUp',
};

const _textFields = {
  'CupertinoTextField', 'EditableText', 'TextField', 'TextFormField', //
};

/// Widgets that report what their children do and are not controls themselves.
const _groups = {'Form', 'RadioGroup'};

/// Widgets that hide what is inside them, with the argument that switches them.
const _hiding = {
  'AbsorbPointer': 'absorbing',
  'ExcludeSemantics': 'excluding',
  'IgnorePointer': 'ignoring',
};

/// A tap that only closes the keyboard is not a control.
final _closesKeyboard = RegExp(
  r'^\(\w*\) (=> |\{)[^;{]*\.(unfocus\(\)|requestFocus\(FocusNode\(\)\));?\}?$',
);

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final StandardRule rule;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (!_isControl(node) || _setsOwnId(node)) return;
    // A widget of this package that takes no id is reported where it builds its
    // own control, because that is the only place where an id can be added.
    if (!_acceptsId(node) &&
        packageOf(node.staticType?.element?.library?.uri) ==
            rule.currentPackage) {
      return;
    }
    if (_isCovered(node, {})) return;
    rule.report(node.constructorName, [node.constructorName.toSource()]);
  }
}

bool _isOneOf(InstanceCreationExpression node, Iterable<String> names) => names
    .any((name) => inheritsFrom(node.staticType?.element, name, 'flutter'));

Expression? _argument(InstanceCreationExpression node, String name) {
  for (final argument in node.argumentList.arguments) {
    if (argument is NamedArgument && argument.name.lexeme == name) {
      return argument.argumentExpression;
    }
  }
  return null;
}

bool _isLiteral(Expression? expression, {required bool value}) =>
    expression is BooleanLiteral && expression.value == value;

bool _isControl(InstanceCreationExpression node) {
  if (!isWidget(node.staticType?.element) || _isOneOf(node, _groups)) {
    return false;
  }
  if (_isLiteral(_argument(node, 'enabled'), value: false) ||
      _isLiteral(_argument(node, 'excludeFromSemantics'), value: true)) {
    return false;
  }
  return _isOneOf(node, _textFields) ||
      node.argumentList.arguments.any(_reactsToUser);
}

bool _reactsToUser(Argument argument) {
  final parameter = argument.correspondingParameter;
  final value = argument.argumentExpression;
  if (parameter == null || value is NullLiteral) return false;
  final type = parameter.type;
  return type is FunctionType &&
          _callbacks.contains(parameter.name) &&
          !_closesKeyboard.hasMatch(value.toSource()) ||
      // Whatever takes a text controller is a text field.
      inheritsFrom(type.element, 'TextEditingController', 'flutter');
}

bool _isSemanticsWithId(Expression? expression) =>
    expression is InstanceCreationExpression &&
    _isOneOf(expression, const ['Semantics']) &&
    setsSemanticId(expression.argumentList);

/// Flutter merges a tap area with the `Semantics` that is its direct child.
bool _setsOwnId(InstanceCreationExpression node) =>
    setsSemanticId(node.argumentList) ||
    _isSemanticsWithId(_argument(node, 'child'));

bool _acceptsId(InstanceCreationExpression node) =>
    node.constructorName.element?.formalParameters.any(
      (p) => semanticIdNames.contains(p.name),
    ) ??
    false;

/// Whether something around [node] gives it an id or hides it.
///
/// A widget that is kept in a variable or built by a helper method is followed
/// to where it is used. [seen] stops helpers that call each other.
///
/// shortcut: one id around several controls covers them all. Count the controls
/// inside the `Semantics` here if ids around whole screens become common.
bool _isCovered(AstNode node, Set<Element> seen) {
  for (var parent = node.parent; parent != null; parent = parent.parent) {
    switch (parent) {
      case InstanceCreationExpression():
        if (_isSemanticsWithId(parent) || _hides(parent)) return true;
        // An id further out belongs to this outer control.
        if (_isControl(parent)) return false;
      case VariableDeclaration(:final declaredFragment?):
        return _usesOf(
          declaredFragment.element,
          parent,
          seen,
        ).any((use) => _isCovered(use, seen));
      case MethodDeclaration(:final declaredFragment?):
        final uses = _usesOf(declaredFragment.element, parent, seen);
        return uses.isNotEmpty && uses.every((use) => _isCovered(use, seen));
      case ClassMember() || CompilationUnitMember():
        return false;
    }
  }
  return false;
}

bool _hides(InstanceCreationExpression node) => _hiding.entries.any((entry) {
  if (!_isOneOf(node, [entry.key])) return false;
  final value = _argument(node, entry.value);
  return value == null || _isLiteral(value, value: true);
});

/// The places in the class or function around [declaration] that use [element].
List<AstNode> _usesOf(Element element, AstNode declaration, Set<Element> seen) {
  if (!seen.add(element)) return const [];
  final uses = _UseFinder(element);
  declaration.thisOrAncestorOfType<CompilationUnitMember>()?.accept(uses);
  return uses.found;
}

class _UseFinder extends RecursiveAstVisitor<void> {
  _UseFinder(this.element);

  final Element element;
  final found = <AstNode>[];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.element == element) found.add(node);
  }
}
