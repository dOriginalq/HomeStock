import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_typography.dart';
import '../controllers/assistant_controller.dart';
import '../controllers/assistant_providers.dart';
import '../widgets/assistant_plan_card.dart';
import '../widgets/assistant_settings_dialog.dart';

/// Chat screen where the user types a request and confirms what it will do.
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  static const List<String> _examples = [
    'Create 4 shelves in Study and print their labels',
    'Print labels for all units',
    'Show my storage units',
  ];

  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty || ref.read(assistantControllerProvider).busy) {
      return;
    }
    _input.clear();
    ref.read(assistantControllerProvider.notifier).send(text);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(assistantControllerProvider);
    final controller = ref.read(assistantControllerProvider.notifier);
    final connected = ref.watch(assistantEndpointProvider).isConfigured;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: const Text('Assistant'),
        actions: [
          IconButton(
            tooltip: 'AI model server',
            icon: Icon(
              connected ? Icons.cloud_outlined : Icons.cloud_off_outlined,
              color: connected ? AppColors.primary : AppColors.textTertiary,
            ),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => const AssistantSettingsDialog(),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              // Reversed, so the newest message stays in view.
              child: ListView(
                reverse: true,
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  if (state.busy)
                    const Padding(
                      padding: EdgeInsets.only(top: AppSpacing.sm),
                      child: Text('Working…', style: AppTypography.bodySmall),
                    ),
                  if (state.canUndo)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: controller.undo,
                        icon: const Icon(Icons.undo_rounded, size: 18),
                        label: const Text('Undo'),
                      ),
                    ),
                  if (state.question != null && !state.busy)
                    Wrap(
                      spacing: AppSpacing.sm,
                      children: [
                        for (final option in state.question!.options)
                          ActionChip(
                            label: Text(option.label),
                            onPressed: () => controller.choose(option),
                          ),
                      ],
                    ),
                  if (state.pending != null)
                    AssistantPlanCard(
                      lines: state.pending!.preview,
                      onConfirm: controller.confirm,
                      onCancel: controller.cancel,
                    ),
                  for (final message in state.messages.reversed)
                    _Bubble(message: message),
                  if (state.messages.isEmpty) _buildIntro(controller),
                ],
              ),
            ),
            _buildInput(state.busy),
          ],
        ),
      ),
    );
  }

  Widget _buildIntro(AssistantController controller) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Tell me what to set up. I show you every change before I make it.',
            style: AppTypography.bodyLarge,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final example in _examples)
                ActionChip(
                  label: Text(example),
                  onPressed: () => controller.send(example),
                ),
            ],
          ),
        ],
      );

  Widget _buildInput(bool busy) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.sm,
          AppSpacing.sm,
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: const InputDecoration(
                  hintText: 'Create 4 shelves in Study',
                ),
              ),
            ),
            IconButton(
              tooltip: 'Send',
              color: AppColors.primary,
              icon: const Icon(Icons.send_rounded),
              onPressed: busy ? null : _send,
            ),
          ],
        ),
      );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final AssistantMessage message;

  @override
  Widget build(BuildContext context) => Align(
        alignment:
            message.fromUser ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.82,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: message.fromUser
                ? AppColors.primaryContainer
                : AppColors.surfaceVariant,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Text(message.text, style: AppTypography.bodyMedium),
        ),
      );
}
