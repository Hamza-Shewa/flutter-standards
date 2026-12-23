import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';
import 'package:flutter_standards_rules/src/standard_rule.dart';
import 'package:flutter_standards_rules/src/strings.dart';
import 'package:flutter_standards_rules/src/types.dart';
import 'package:flutter_standards_rules/src/words.dart';

class HardcodedText extends StandardRule {
  HardcodedText() : super(code);

  static const code = LintCode(
    'hardcoded_text',
    'This text is shown to the user but is written directly in the code.',
    correctionMessage: 'Move the text to the language files and look it up.',
  );

  @override
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) {
    final visitor = _Visitor(this);
    registry
      ..addArgumentList(this, visitor)
      ..addFormalParameterDefaultClause(this, visitor);
  }
}

/// A `String` parameter whose name ends in one of these words shows text, for
/// example `title`, `labelText` or `emptyMessage`.
const _textWords = {
  'body', 'caption', 'content', 'description', 'heading', 'hint', 'label', //
  'message', 'placeholder', 'subtitle', 'text', 'title', 'tooltip',
};

/// Classes that show text and are not widgets.
const _textHolders = {
  'BottomNavigationBarItem',
  'InlineSpan',
  'InputDecoration',
};

/// Their `title` names the app in the task switcher and is not on a screen.
const _apps = {'CupertinoApp', 'MaterialApp', 'WidgetsApp'};

final _letter = RegExp(r'\p{L}', unicode: true);

/// Translation keys, asset paths, routes, links and email addresses: no spaces,
/// and joined by dots, slashes or underscores.
final _technical = RegExp(r'^(?=.*[./_:])[a-z/][\w./:@-]*[\w/]$');

/// The format of a number or a date, such as `05XX XXX` or `DD/MM/YYYY`, reads
/// the same everywhere.
final _mask = RegExp(r'[xX]{2,}|\b([dD]{2}|[mM]{2}|[yY]{2,4})\b');

/// Stands for a value, such as an interpolation or a mask.
const _value = '#';

/// One Latin letter next to a value, such as `x3` or `v1.2`, is a sign and not
/// a word. Other scripts have words of one letter.
final _sign = RegExp(
  '^(?=.*[0-9$_value])\\P{L}*[a-zA-Z]\\P{L}*\$',
  unicode: true,
  dotAll: true,
);

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final StandardRule rule;

  @override
  void visitArgumentList(ArgumentList node) {
    for (final argument in node.arguments) {
      final parameter = argument.correspondingParameter;
      if (parameter == null) continue;
      final value = argument.argumentExpression;
      if (_showsText(parameter)) {
        outcomesOf(value).forEach(_check);
      } else if (parameter.name == 'validator' &&
          value is FunctionExpression &&
          isWidget(receivingClass(argument))) {
        final results = _ResultFinder();
        value.body.accept(results);
        results.found.expand(outcomesOf).forEach(_check);
      }
    }
  }

  @override
  void visitFormalParameterDefaultClause(FormalParameterDefaultClause node) {
    if (node.parent case FormalParameter(:final declaredFragment?)
        when _showsText(declaredFragment.element)) {
      outcomesOf(node.value).forEach(_check);
    }
  }

  void _check(Expression value) {
    final text =
        (value is StringLiteral
                ? textOf(value, (_) => _value)
                : constantTextOf(value))
            ?.replaceAll(_mask, _value);
    if (text != null &&
        _letter.hasMatch(text) &&
        !_sign.hasMatch(text) &&
        !_technical.hasMatch(text.replaceAll(_value, ''))) {
      rule.report(value);
    }
  }
}

/// Whether [parameter] belongs to a widget, or to code that uses a
/// `BuildContext`, and its name says that it shows text.
bool _showsText(FormalParameterElement parameter) {
  final receiver = parameter.enclosingElement;
  if (!parameter.type.isDartCoreString || receiver is! ExecutableElement) {
    return false;
  }
  final name = parameter.name ?? '';
  final type = receiver is ConstructorElement
      ? receiver.enclosingElement
      : null;
  final isUi =
      isWidget(type) ||
      _textHolders.any((name) => inheritsFrom(type, name, 'flutter'));
  // The first parameter of Text and of widgets that wrap it.
  if (name == 'data') return isUi && parameter.isPositional;
  if (name == 'debugLabel' ||
      name == 'title' &&
          _apps.any((name) => inheritsFrom(type, name, 'flutter'))) {
    return false;
  }
  return _textWords.contains(wordsOf(name).lastOrNull) &&
      (isUi || _usesContext(receiver));
}

/// Whether [function] can show something. One that returns a string, such as
/// `translate(context, text)`, only looks it up.
bool _usesContext(ExecutableElement function) =>
    !function.returnType.isDartCoreString &&
    (function.formalParameters.any((p) => isBuildContext(p.type)) ||
        switch (function.enclosingElement) {
          ExtensionElement(:final extendedType) => isBuildContext(extendedType),
          _ => false,
        });

/// Finds what a function returns, without the functions inside it.
class _ResultFinder extends RecursiveAstVisitor<void> {
  final found = <Expression>[];

  @override
  void visitExpressionFunctionBody(ExpressionFunctionBody node) =>
      found.add(node.expression);

  @override
  void visitReturnStatement(ReturnStatement node) {
    if (node.expression case final result?) found.add(result);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {}
}
