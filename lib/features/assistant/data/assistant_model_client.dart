import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/entities/assistant_call.dart';
import 'assistant_endpoint.dart';

/// State of the model server.
final class AssistantHealth {
  const AssistantHealth({required this.modelLoaded, this.model});
  final bool modelLoaded;
  final String? model;
}

/// A model request that failed, with a message that can be shown to the user.
final class AssistantModelException implements Exception {
  const AssistantModelException(this.message);
  final String message;

  @override
  String toString() => 'AssistantModelException: $message';
}

/// Turns free text into proposed actions.
///
/// Kept behind an interface so the hosted model can later be replaced by one
/// that runs on the phone without touching the rest of the assistant.
abstract interface class AssistantModelClient {
  Future<AssistantHealth> health();
  Future<List<AssistantCall>> plan(String message);
}

/// Talks to `assistant_server/server.py`, for example running on Colab.
final class HttpAssistantModelClient implements AssistantModelClient {
  HttpAssistantModelClient({
    required this.endpoint,
    http.Client? httpClient,
    this.healthTimeout = const Duration(seconds: 10),
    this.planTimeout = const Duration(seconds: 30),
  }) : _http = httpClient ?? http.Client();

  static const int maxActions = 10;

  final AssistantEndpoint endpoint;
  final Duration healthTimeout;
  final Duration planTimeout;
  final http.Client _http;

  Map<String, String> get _headers => {
        'Authorization': 'Bearer ${endpoint.token}',
        'Content-Type': 'application/json; charset=utf-8',
      };

  @override
  Future<AssistantHealth> health() async {
    final body = await _send(
      () => _http.get(
        endpoint.resolve(AssistantEndpoint.healthPath),
        headers: _headers,
      ),
      healthTimeout,
    );
    final loaded = body['model_loaded'];
    final model = body['model'];
    if (loaded is! bool) throw _unexpected;
    return AssistantHealth(
      modelLoaded: loaded,
      model: model is String ? model : null,
    );
  }

  /// Sends only [message]. Room lists, item lists and locations are not sent.
  @override
  Future<List<AssistantCall>> plan(String message) async {
    final body = await _send(
      () => _http.post(
        endpoint.resolve(AssistantEndpoint.planPath),
        headers: _headers,
        body: jsonEncode({'message': message}),
      ),
      planTimeout,
    );
    final actions = body['actions'];
    if (actions is! List || actions.length > maxActions) throw _unexpected;
    try {
      return [for (final action in actions) AssistantCall.fromJson(action)];
    } on FormatException {
      throw _unexpected;
    }
  }

  static const _unexpected = AssistantModelException(
    'The assistant server sent a reply I could not read.',
  );

  Future<Map<String, Object?>> _send(
    Future<http.Response> Function() request,
    Duration timeout,
  ) async {
    final problem = endpoint.problem;
    if (problem != null) throw AssistantModelException(problem);

    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException {
      throw const AssistantModelException(
        'The assistant server took too long to answer.',
      );
    } catch (_) {
      throw const AssistantModelException(
        "I can't reach the assistant server. Check that the Colab notebook is "
        'running and that the address is current.',
      );
    }

    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      body = null;
    }
    if (response.statusCode == 200 && body is Map) {
      return body.map((key, value) => MapEntry('$key', value as Object?));
    }
    final error = body is Map ? body['error'] : null;
    throw AssistantModelException(
      switch ((response.statusCode, error)) {
        (401, _) => 'The assistant server rejected the access token.',
        (503, 'model_not_loaded') =>
          'The assistant server is running, but its model is not loaded yet.',
        (413, _) => 'That message is too long.',
        (200, _) => _unexpected.message,
        _ => 'The assistant server is not available '
            '(error ${response.statusCode}).',
      },
    );
  }

  void close() => _http.close();
}
