import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Address and access token of the server that hosts the model.
///
/// With Google Colab the address changes every session, so both values are
/// edited inside the app. A build can also preset them:
/// `--dart-define=ASSISTANT_URL=https://... --dart-define=ASSISTANT_TOKEN=...`
final class AssistantEndpoint {
  const AssistantEndpoint({this.url = '', this.token = ''});

  static const AssistantEndpoint fromBuild = AssistantEndpoint(
    url: String.fromEnvironment('ASSISTANT_URL'),
    token: String.fromEnvironment('ASSISTANT_TOKEN'),
  );

  static const String healthPath = 'health';
  static const String planPath = 'v1/plan';

  final String url;
  final String token;

  bool get isConfigured => url.isNotEmpty;

  /// Explains what is wrong with the values, or null if they can be used.
  String? get problem {
    if (url.isEmpty) return 'Enter the server address.';
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return 'That address is not valid.';
    const local = {'localhost', '127.0.0.1', '10.0.2.2'};
    if (uri.scheme != 'https' &&
        !(uri.scheme == 'http' && local.contains(uri.host))) {
      return 'The address must start with https://';
    }
    if (token.isEmpty) return 'Enter the access token.';
    if (!RegExp(r'^[\x21-\x7E]+$').hasMatch(token)) {
      return 'The access token contains characters that are not allowed.';
    }
    return null;
  }

  Uri resolve(String path) =>
      Uri.parse('${url.replaceFirst(RegExp(r'/+$'), '')}/$path');

  Map<String, String> toJson() => {'url': url, 'token': token};
}

/// Loads and saves the endpoint.
abstract interface class AssistantEndpointStore {
  Future<AssistantEndpoint?> load();
  Future<void> save(AssistantEndpoint endpoint);
}

/// Keeps the endpoint in a small file in the app's private storage.
final class FileAssistantEndpointStore implements AssistantEndpointStore {
  const FileAssistantEndpointStore();

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/assistant_endpoint.json');
  }

  @override
  Future<AssistantEndpoint?> load() async {
    final file = await _file();
    if (!await file.exists()) return null;
    final json = jsonDecode(await file.readAsString());
    if (json is! Map) return null;
    final url = json['url'];
    final token = json['token'];
    return AssistantEndpoint(
      url: url is String ? url : '',
      token: token is String ? token : '',
    );
  }

  @override
  Future<void> save(AssistantEndpoint endpoint) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(endpoint.toJson()), flush: true);
  }
}
