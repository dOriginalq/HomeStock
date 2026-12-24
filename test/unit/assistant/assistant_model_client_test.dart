import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homestock/core/constants/app_constants.dart';
import 'package:homestock/features/assistant/data/assistant_endpoint.dart';
import 'package:homestock/features/assistant/data/assistant_model_client.dart';
import 'package:homestock/features/assistant/domain/entities/assistant_call.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const endpoint = AssistantEndpoint(url: 'https://host.test/', token: 'secret');

  HttpAssistantModelClient clientFor(
    Future<http.Response> Function(http.Request) handler, {
    AssistantEndpoint target = endpoint,
  }) =>
      HttpAssistantModelClient(
        endpoint: target,
        httpClient: MockClient(handler),
      );

  test('sends only the message text, with the token', () async {
    late http.Request sent;
    final client = clientFor((request) async {
      sent = request;
      return http.Response(
        jsonEncode({
          'actions': [
            {
              'name': 'create_rooms',
              'arguments': {
                'names': ['Attic'],
              },
            },
          ],
        }),
        200,
      );
    });
    final calls = await client.plan('set up my attic');
    expect(sent.url.toString(), 'https://host.test/v1/plan');
    expect(sent.headers['Authorization'], 'Bearer secret');
    expect(jsonDecode(sent.body), {'message': 'set up my attic'});
    expect(calls.single.name, 'create_rooms');
    expect(calls.single.arguments['names'], ['Attic']);
  });

  test('health reports a server whose model is not loaded', () async {
    final client = clientFor((request) async {
      expect(request.url.toString(), 'https://host.test/health');
      return http.Response(
        '{"status":"ok","model_loaded":false,"model":null}',
        200,
      );
    });
    expect((await client.health()).modelLoaded, isFalse);
  });

  test('failures become messages the user can act on', () async {
    Future<void> expectMessage(http.Response response, String text) =>
        expectLater(
          clientFor((_) async => response).plan('x'),
          throwsA(
            isA<AssistantModelException>()
                .having((e) => e.message, 'message', contains(text)),
          ),
        );
    await expectMessage(http.Response('{}', 401), 'access token');
    await expectMessage(
      http.Response('{"error":"model_not_loaded"}', 503),
      'not loaded yet',
    );
    await expectMessage(http.Response('<html>', 502), 'error 502');
    await expectMessage(http.Response('<html>', 200), 'could not read');
    await expectMessage(http.Response('{"actions":"x"}', 200), 'could not read');
    await expectMessage(
      http.Response('{"actions":[{"name":4}]}', 200),
      'could not read',
    );
  });

  test('only accepts https, or http on this device', () {
    String? problem(String url) =>
        AssistantEndpoint(url: url, token: 't').problem;
    expect(problem('https://a.trycloudflare.com'), isNull);
    expect(problem('http://127.0.0.1:8000'), isNull);
    expect(problem('http://a.trycloudflare.com'), contains('https'));
    expect(problem('nonsense'), isNotNull);
    expect(const AssistantEndpoint(url: 'https://a.b').problem, isNotNull);
    expect(
      const AssistantEndpoint(url: 'https://a.b', token: 'x\ny').problem,
      isNotNull,
    );
  });

  test('the server and the app agree on the actions', () {
    final tools = jsonDecode(
      File('assistant_server/tools.json').readAsStringSync(),
    ) as List<dynamic>;
    final served = <String, Set<String>>{};
    for (final tool in tools.cast<Map<String, dynamic>>()) {
      final function = tool['function'] as Map<String, dynamic>;
      final parameters = function['parameters'] as Map<String, dynamic>;
      final properties = parameters['properties'] as Map<String, dynamic>;
      served[function['name'] as String] = properties.keys.toSet();
      if (function['name'] == AssistantActions.createStorageUnits) {
        final type = properties['type'] as Map<String, dynamic>;
        expect(type['enum'], AppConstants.storageTypes);
      }
    }
    expect(served, AssistantActions.arguments);
  });
}
