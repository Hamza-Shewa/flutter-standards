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
  'onChanged', 'onDateChanged', 'onDismissed', 'onDoubleTap', //
  'onExpansionChanged', 'onFieldSubmitted', 'onHorizontalDragEnd',
  'onLongPress', 'onPressed', 'onSelected', 'onSelectionChanged',
  'onSubmitted', 'onTap', 'onTapDown', 'onTapUp', 'onVerticalDragEnd',
};

/// Widgets that the user can use even when they get no callback.
const _alwaysControls = {
  'BackButton', 'CloseButton', 'CupertinoTextField', 'Dismissible', //
  'DropdownMenu', 'EditableText', 'ExpansionTile', 'PopupMenuButton', 'TabBar',
  'TextField', 'TextFormField', ..._radios,
};

/// These get their callback from a `RadioGroup`.
const _radios = {'Radio', 'RadioListTile'};

/// Widgets that report what their children do and are not controls themselves.
const _groups = {'Form', 'RadioGroup', 'SelectionArea'};

/// Widgets that hide what is inside them, with the argument that switches them.
const _hiding = {
  'AbsorbPointer': 'absorbing',
  'ExcludeSemantics': 'excluding',
  'IgnorePointer': 'ignoring',
};

/// A tap that only closes the keyboard is not a control.
final _closesKeyboard = RegExp(
  r'^\(\w*\) (=> |\{)[^;{]*\.(unfocus\(\)|requestFocus\(FocusNode\(\)\));?\}?$'
  r'|^[\w.?()]+\.unfocus$',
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
  if (_isOneOf(node, const ['TextSpan'])) {
    final recognizer = _argument(node, 'recognizer');
    return recognizer != null && recognizer is! NullLiteral;
  }
  if (!isWidget(node.staticType?.element) || _isOneOf(node, _groups)) {
    return false;
  }
  if (_isLiteral(_argument(node, 'enabled'), value: false) ||
      _isLiteral(_argument(node, 'excludeFromSemantics'), value: true) ||
      _isOneOf(node, _radios) && _argument(node, 'onChanged') is NullLiteral) {
    return false;
  }
  return _isOneOf(node, _alwaysControls) ||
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

/// Whether [node] has an id of its own. The id on a `Semantics` that is its
/// direct child also counts: Flutter keeps that id on a node of its own, inside
/// the control, where a test can find and tap it.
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
/// A widget that is kept in a variable or built by a helper is followed to where
/// it is used. [seen] remembers the answer for each of them; it is false while
/// the search is still going on, which stops helpers that call each other.
///
/// shortcut: one id around several controls covers them all. Count the controls
/// inside the `Semantics` here if ids around whole screens become common.
bool _isCovered(AstNode node, Map<Element, bool> seen) {
  for (var parent = node.parent; parent != null; parent = parent.parent) {
    switch (parent) {
      case InstanceCreationExpression():
        if (_isSemanticsWithId(parent) || _hides(parent)) return true;
        // An id further out belongs to this outer control.
        if (_isControl(parent)) return false;
        if (_givesId(parent, to: node)) return true;
      case MethodInvocation() when _addsId(parent, to: node):
        return true;
      case AssignmentExpression(:final writeElement?):
        return _usesCover(writeElement, parent, seen);
      case VariableDeclaration(:final declaredFragment?):
        return _usesCover(declaredFragment.element, parent, seen);
      case MethodDeclaration(:final declaredFragment?):
        return _usesCover(declaredFragment.element, parent, seen, every: true);
      case FunctionDeclaration(
        :final declaredFragment?,
        parent: FunctionDeclarationStatement(),
      ):
        return _usesCover(declaredFragment.element, parent, seen, every: true);
      case ClassMember() || CompilationUnitMember():
        return false;
    }
  }
  return false;
}

/// Whether the places that use [element] give it an id: all of them if [every]
/// is set, or else one.
bool _usesCover(
  Element element,
  AstNode declaration,
  Map<Element, bool> seen, {
  bool every = false,
}) {
  if (seen[element] case final known?) return known;
  seen[element] = false;
  final uses = _usesOf(element, declaration);
  bool isCovered(AstNode use) => _isCovered(use, seen);
  return seen[element] = every
      ? uses.isNotEmpty && uses.every(isCovered)
      : uses.any(isCovered);
}

bool _isInside(AstNode node, Expression? outer) =>
    outer != null && outer.offset <= node.offset && node.end <= outer.end;

/// Whether [wrapper] is a widget such as `TestId(semanticId: ..., child: ...)`.
bool _givesId(InstanceCreationExpression wrapper, {required AstNode to}) =>
    isWidget(wrapper.staticType?.element) &&
    setsSemanticId(wrapper.argumentList) &&
    _isInside(to, _argument(wrapper, 'child'));

/// Whether [call] is an extension call such as `IconButton(...).withId(...)`.
bool _addsId(MethodInvocation call, {required AstNode to}) =>
    isWidget(call.realTarget?.staticType?.element) &&
    _isInside(to, call.realTarget) &&
    call.argumentList.arguments.any(
      (a) =>
          semanticIdNames.contains(a.correspondingParameter?.name) &&
          a.argumentExpression is! NullLiteral,
    );

bool _hides(InstanceCreationExpression node) => _hiding.entries.any((entry) {
  if (!_isOneOf(node, [entry.key])) return false;
  final value = _argument(node, entry.value);
  return value == null || _isLiteral(value, value: true);
});

/// The places in the class or top-level function around [declaration] that use [element].
List<AstNode> _usesOf(Element element, AstNode declaration) {
  final uses = _UseFinder(_variableOf(element));
  declaration
      .thisOrAncestorMatching((n) => n.parent is CompilationUnit)
      ?.accept(uses);
  return uses.found;
}

/// A field is read through its getter and written through its setter.
Element? _variableOf(Element? element) =>
    element is PropertyAccessorElement ? element.variable : element;

class _UseFinder extends RecursiveAstVisitor<void> {
  _UseFinder(this.element);

  final Element? element;
  final found = <AstNode>[];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_variableOf(node.element) == element) found.add(node);
  }
}
