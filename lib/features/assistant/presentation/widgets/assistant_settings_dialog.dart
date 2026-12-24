import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../../data/assistant_endpoint.dart';
import '../../data/assistant_model_client.dart';
import '../controllers/assistant_providers.dart';

/// Lets the user paste the address and token printed by the Colab notebook.
class AssistantSettingsDialog extends ConsumerStatefulWidget {
  const AssistantSettingsDialog({super.key});

  @override
  ConsumerState<AssistantSettingsDialog> createState() =>
      _AssistantSettingsDialogState();
}

class _AssistantSettingsDialogState
    extends ConsumerState<AssistantSettingsDialog> {
  late final TextEditingController _url;
  late final TextEditingController _token;
  bool _testing = false;
  bool _failed = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    final endpoint = ref.read(assistantEndpointProvider);
    _url = TextEditingController(text: endpoint.url);
    _token = TextEditingController(text: endpoint.token);
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  AssistantEndpoint get _entered =>
      AssistantEndpoint(url: _url.text.trim(), token: _token.text.trim());

  void _report(String text, {bool failed = false}) {
    if (!mounted) return;
    setState(() {
      _status = text;
      _failed = failed;
      _testing = false;
    });
  }

  Future<void> _test() async {
    final endpoint = _entered;
    final problem = endpoint.problem;
    if (problem != null) return _report(problem, failed: true);
    setState(() {
      _testing = true;
      _status = null;
    });
    final client = ref.read(assistantClientFactoryProvider)(endpoint);
    try {
      final health = await client.health();
      _report(
        health.modelLoaded
            ? 'Connected. Model ready: ${health.model ?? 'unknown'}.'
            : 'Connected, but the model is not loaded yet.',
      );
    } on AssistantModelException catch (e) {
      _report(e.message, failed: true);
    } finally {
      if (client is HttpAssistantModelClient) client.close();
    }
  }

  Future<void> _save() async {
    final endpoint = _entered;
    // An empty address is allowed: it disconnects the model.
    if (endpoint.isConfigured) {
      final problem = endpoint.problem;
      if (problem != null) return _report(problem, failed: true);
    }
    final saved =
        await ref.read(assistantEndpointProvider.notifier).update(endpoint);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      _report(
        'In use until you close the app. It could not be saved on this device.',
        failed: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('AI model server'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Common requests work without this. For free-form requests, '
                'paste the address and token shown by the Colab notebook. '
                'Only the text of those messages is sent there, never your '
                'item list or location.',
                style: AppTypography.bodySmall,
              ),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                key: const Key('assistant-url'),
                controller: _url,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Server address',
                  hintText: 'https://example.trycloudflare.com',
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('assistant-token'),
                controller: _token,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Access token'),
              ),
              const SizedBox(height: AppSpacing.md),
              TextButton.icon(
                onPressed: _testing ? null : _test,
                icon: const Icon(Icons.wifi_tethering_rounded),
                label: Text(_testing ? 'Testing…' : 'Test connection'),
              ),
              if (_status != null)
                Text(
                  _status!,
                  style: AppTypography.bodySmall.copyWith(
                    color: _failed ? AppColors.error : AppColors.success,
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}
