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
  void registerVisitor(RuleVisitorRegistry registry, RuleContext context) =>
      registry.addArgumentList(this, _Visitor(this));
}

/// A `String` parameter whose name ends in one of these words shows text, for
/// example `title`, `labelText` or `emptyMessage`.
const _textWords = {
  'description', 'hint', 'label', 'message', 'subtitle', 'text', 'title', //
  'tooltip',
};

/// Classes that show text and are not widgets.
const _textHolders = {
  'BottomNavigationBarItem',
  'InlineSpan',
  'InputDecoration',
};

final _letter = RegExp(r'\p{L}', unicode: true);

/// Translation keys, asset paths, routes, links and email addresses: no spaces,
/// and joined by dots, slashes or underscores.
final _technical = RegExp(r'^(?=.*[./_:])[a-z/][\w./:@-]*[\w/]$');

/// The placeholder of a number, such as `05XX XXX`, reads the same everywhere.
final _mask = RegExp('[xX]{2,}');

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final StandardRule rule;

  @override
  void visitArgumentList(ArgumentList node) {
    for (final argument in node.arguments) {
      if (!_showsText(argument)) continue;
      for (final outcome in outcomesOf(argument.argumentExpression)) {
        if (outcome is! StringLiteral) continue;
        final text = textOf(outcome, (_) => '').replaceAll(_mask, '');
        if (_letter.hasMatch(text) && !_technical.hasMatch(text)) {
          rule.report(outcome);
        }
      }
    }
  }

  bool _showsText(Argument argument) {
    final parameter = argument.correspondingParameter;
    if (parameter == null || !parameter.type.isDartCoreString) return false;
    final receiver = receivingClass(argument);
    return receiver != null &&
        _isTextName(parameter) &&
        (isWidget(receiver) ||
            _textHolders.any(
              (name) => inheritsFrom(receiver, name, 'flutter'),
            ));
  }

  bool _isTextName(FormalParameterElement parameter) {
    final words = wordsOf(parameter.name ?? '');
    return words.isNotEmpty && _textWords.contains(words.last) ||
        // The first parameter of Text and of widgets that wrap it.
        parameter.isPositional && parameter.name == 'data';
  }
}
