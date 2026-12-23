import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';
import 'package:flutter_standards_rules/src/rules/bloc_name.dart';
import 'package:flutter_standards_rules/src/rules/context_in_bloc.dart';
import 'package:flutter_standards_rules/src/rules/hardcoded_text.dart';
import 'package:flutter_standards_rules/src/rules/money_as_double.dart';
import 'package:flutter_standards_rules/src/rules/semantic_id_customer_data.dart';
import 'package:flutter_standards_rules/src/rules/semantic_id_format.dart';
import 'package:flutter_standards_rules/src/rules/semantic_id_missing.dart';
import 'package:flutter_standards_rules/src/rules/ui_imports_infrastructure.dart';

/// The analysis server looks this variable up by name.
final plugin = StandardsPlugin();

class StandardsPlugin extends Plugin {
  @override
  String get name => 'flutter_standards_rules';

  @override
  void register(PluginRegistry registry) {
    registry
      ..registerWarningRule(BlocName())
      ..registerWarningRule(ContextInBloc())
      ..registerWarningRule(HardcodedText())
      ..registerWarningRule(MoneyAsDouble())
      ..registerWarningRule(SemanticIdCustomerData())
      ..registerWarningRule(SemanticIdFormat())
      ..registerWarningRule(SemanticIdMissing())
      ..registerWarningRule(UiImportsInfrastructure());
  }
}
