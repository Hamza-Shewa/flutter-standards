import 'dart:io';

import 'package:analysis_server_plugin/registry.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:flutter_standards_rules/main.dart';
import 'package:test/test.dart';

class _Registry implements PluginRegistry {
  final names = <String>[];

  @override
  void registerWarningRule(AbstractAnalysisRule rule) => names.add(rule.name);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      fail('${invocation.memberName} is not expected');
}

void main() {
  test('registers every rule of lib/src/rules', () {
    final registry = _Registry();
    plugin.register(registry);
    final files = Directory('lib/src/rules').listSync();
    expect(files, hasLength(8));
    expect(
      registry.names,
      unorderedEquals([
        for (final file in files)
          file.uri.pathSegments.last.replaceFirst('.dart', ''),
      ]),
    );
  });
}
