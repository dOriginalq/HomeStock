@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homestock/features/assistant/data/assistant_endpoint.dart';
import 'package:homestock/features/assistant/data/assistant_model_client.dart';
import 'package:homestock/features/assistant/domain/entities/assistant_call.dart';

/// Talks to a running `assistant_server/server.py --model`.
///
/// Skipped unless ASSISTANT_URL and ASSISTANT_TOKEN are set, so a normal
/// `flutter test` needs no server.
void main() {
  final url = Platform.environment['ASSISTANT_URL'] ?? '';
  final token = Platform.environment['ASSISTANT_TOKEN'] ?? '';
  final skip = url.isEmpty ? 'ASSISTANT_URL is not set' : null;

  HttpAssistantModelClient client([String? withToken]) =>
      HttpAssistantModelClient(
        endpoint: AssistantEndpoint(url: url, token: withToken ?? token),
        planTimeout: const Duration(seconds: 90),
      );

  test('the app sees a server with its model loaded', () async {
    final health = await client().health();
    expect(health.modelLoaded, isTrue);
    expect(health.model, isNotEmpty);
  }, skip: skip);

  test('the app can read what the real model proposes', () async {
    final calls = await client().plan('I need four shelves over in the Study');
    for (final call in calls) {
      final allowed = AssistantActions.arguments[call.name];
      expect(allowed, isNotNull, reason: '$call');
      expect(allowed!.containsAll(call.arguments.keys), isTrue,
          reason: '$call');
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));

  test('a wrong token is refused', () async {
    await expectLater(
      client('wrong').health(),
      throwsA(isA<AssistantModelException>()),
    );
  }, skip: skip);
}
