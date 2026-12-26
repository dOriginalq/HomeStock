@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homestock/features/assistant/domain/services/rule_matcher.dart';

/// Runs the phone's rules over the commands in COMMANDS_FILE and writes what
/// they return to RULES_FILE. Skipped in a normal `flutter test`.
void main() {
  final input = Platform.environment['COMMANDS_FILE'];
  final output = Platform.environment['RULES_FILE'];
  test('write the rule results', () {
    final commands = jsonDecode(File(input!).readAsStringSync()) as List;
    final results = [
      for (final command in commands)
        RuleMatcher.match((command as Map)['message'] as String)
            ?.map((c) => {'name': c.name, 'arguments': c.arguments})
            .toList(),
    ];
    File(output!).writeAsStringSync(jsonEncode(results));
  }, skip: input == null ? 'COMMANDS_FILE is not set' : null);
}
