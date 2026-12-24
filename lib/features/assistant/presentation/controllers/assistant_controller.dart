import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/config/repository_providers.dart';
import '../../data/assistant_model_client.dart';
import '../../domain/entities/assistant_call.dart';
import '../../domain/entities/assistant_plan.dart';
import '../../domain/services/assistant_executor.dart';
import '../../domain/services/assistant_planner.dart';
import '../../domain/services/home_snapshot.dart';
import '../../domain/services/rule_matcher.dart';
import 'assistant_providers.dart';

@immutable
final class AssistantMessage {
  const AssistantMessage(this.text, {this.fromUser = false});
  final String text;
  final bool fromUser;
}

@immutable
final class AssistantState {
  const AssistantState({
    this.messages = const [],
    this.busy = false,
    this.pending,
    this.question,
    this.lastRun,
  });

  final List<AssistantMessage> messages;
  final bool busy;

  /// Plan waiting for Confirm or Cancel.
  final PlanReady? pending;

  /// Choice waiting for the user.
  final PlanQuestion? question;

  /// Last batch that changed data and can still be undone.
  final ExecutionReport? lastRun;

  bool get canUndo => !busy && pending == null && lastRun != null;
}

/// Drives the chat: message, actions, plan, confirmation, run, undo.
///
/// Nothing is written to the inventory outside [confirm] and [undo].
class AssistantController extends StateNotifier<AssistantState> {
  AssistantController(this._ref) : super(const AssistantState());

  static const int maxMessageLength = 500;

  static const String helpText = 'Try one of these:\n'
      '• create 4 shelves in Study and print their labels\n'
      '• add books, a lamp and 3 pens to Shelf 1\n'
      '• move the camera to Drawer 1\n'
      '• move everything from Shelf 1 to Shelf 2\n'
      '• print labels for the Study\n'
      '• where is my passport?\n'
      '• undo';

  final Ref _ref;

  Future<void> send(String input) async {
    final text = input.trim();
    if (text.isEmpty || state.busy) return;
    _say(text, fromUser: true);
    if (text.length > maxMessageLength) {
      _say('Please keep a message under $maxMessageLength characters.');
      return;
    }

    final command =
        text.toLowerCase().replaceFirst(RegExp(r'[.!?\s]+$'), '');
    if (state.pending != null) {
      if (const {'yes', 'y', 'ok', 'okay', 'confirm', 'do it'}
          .contains(command)) {
        return confirm();
      }
      if (const {'no', 'n', 'cancel', 'stop'}.contains(command)) {
        return cancel();
      }
    }
    if (const {'undo', 'undo that', 'undo it'}.contains(command)) {
      _set(clearPending: true, clearQuestion: true);
      return undo();
    }
    if (const {'help', 'what can you do'}.contains(command)) {
      _say(helpText);
      return;
    }
    final question = state.question;
    if (question != null) {
      for (final option in question.options) {
        if (option.label.toLowerCase() == command) return _answer(option);
      }
    }

    // A new request replaces whatever was waiting.
    _set(clearPending: true, clearQuestion: true, busy: true);
    await _guard(() async {
      final homeId = _ref.read(activeHomeIdProvider);
      final calls = RuleMatcher.match(text) ?? await _askModel(text);
      if (calls == null || !_stillIn(homeId)) return;
      await _plan(calls, homeId);
    });
  }

  /// Picks one of the options of the current question.
  Future<void> choose(PlanOption option) async {
    if (state.busy || state.question == null) return;
    _say(option.label, fromUser: true);
    await _answer(option);
  }

  Future<void> _answer(PlanOption option) async {
    final calls = state.question!.answer(option.value);
    _set(clearQuestion: true, busy: true);
    await _guard(() => _plan(calls, _ref.read(activeHomeIdProvider)));
  }

  /// Runs the pending plan.
  Future<void> confirm() async {
    final plan = state.pending;
    if (plan == null || state.busy) return;
    _set(clearPending: true, busy: true);
    await _guard(() async {
      // The home may have changed since the preview was made, so plan again
      // and run only what the user has actually seen.
      final fresh = await _build(plan.calls, plan.homeId);
      if (!_stillIn(plan.homeId)) return;
      if (fresh is! PlanReady || !listEquals(fresh.preview, plan.preview)) {
        _say('Your home changed since that preview, so I made a new one.');
        _show(fresh);
        return;
      }
      final report = await _ref.read(assistantExecutorProvider).run(fresh);
      if (!mounted) return;
      _say(_describe(report));
      if (report.undo.isNotEmpty && _stillIn(plan.homeId)) {
        _set(lastRun: report);
      }
    });
  }

  void cancel() {
    if (state.busy || state.pending == null) return;
    _set(clearPending: true);
    _say('Cancelled. Nothing was changed.');
  }

  /// Reverses the last batch.
  Future<void> undo() async {
    if (state.busy) return;
    final report = state.lastRun;
    if (report == null) {
      _say('There is nothing to undo.');
      return;
    }
    _set(clearLastRun: true, busy: true);
    await _guard(() async {
      final kept = await _ref.read(assistantExecutorProvider).undo(report);
      _say(
        kept.isEmpty
            ? 'Undone.'
            : ['Undone, except:', ...kept.map((k) => '• $k')].join('\n'),
      );
    });
  }

  /// Drops anything tied to the previous home or backend.
  void onHomeChanged() {
    if (!mounted) return;
    _set(clearPending: true, clearQuestion: true, clearLastRun: true);
  }

  Future<List<AssistantCall>?> _askModel(String text) async {
    // Wait for the saved address, in case the app has only just started.
    await _ref.read(assistantEndpointProvider.notifier).ready;
    if (!mounted) return null;
    final client = _ref.read(assistantModelClientProvider);
    if (client == null) {
      _say(
        "I didn't recognise that, and no AI model is connected yet.\n$helpText",
      );
      return null;
    }
    return client.plan(text);
  }

  Future<PlanOutcome> _build(List<AssistantCall> calls, String homeId) async {
    final snapshot = await HomeSnapshot.load(
      homeId: homeId,
      rooms: _ref.read(appRoomRepositoryProvider),
      storage: _ref.read(appStorageRepositoryProvider),
      items: _ref.read(appItemRepositoryProvider),
    );
    return AssistantPlanner(snapshot).plan(calls);
  }

  Future<void> _plan(List<AssistantCall> calls, String homeId) async {
    final outcome = await _build(calls, homeId);
    if (_stillIn(homeId)) _show(outcome);
  }

  void _show(PlanOutcome outcome) {
    switch (outcome) {
      case PlanRejected(:final message):
        _say(message);
      case PlanQuestion():
        _say(outcome.question);
        _set(question: outcome);
      case PlanReady(:final answers, :final steps):
        answers.forEach(_say);
        if (steps.isNotEmpty) _set(pending: outcome);
    }
  }

  static String _describe(ExecutionReport report) {
    int count<T>() => report.undo.whereType<T>().length;
    String? part(int n, String verb, String noun) =>
        n == 0 ? null : '$verb $n $noun${n == 1 ? '' : 's'}';

    final done = [
      part(count<CreatedRoom>(), 'created', 'room'),
      part(count<CreatedUnit>(), 'created', 'storage unit'),
      part(count<CreatedItem>(), 'added', 'item'),
      part(count<MovedItem>(), 'moved', 'item'),
      part(count<MovedUnit>(), 'moved', 'storage unit'),
      if (report.pdfPath != null)
        'saved ${report.pdfPath!.split(RegExp(r'[/\\]')).last}',
    ].whereType<String>().join(', ');

    if (report.error == null) return 'Done: $done.';
    return 'I had to stop: ${report.error}\n'
        '${done.isEmpty ? 'Nothing was changed.' : 'Before that I $done.'}';
  }

  bool _stillIn(String homeId) =>
      mounted && _ref.read(activeHomeIdProvider) == homeId;

  /// Runs [action], reports failures in the chat and always clears `busy`.
  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on AssistantModelException catch (e) {
      _say(e.message);
    } catch (e, stack) {
      debugPrint('Assistant failed: $e\n$stack');
      _say('Something went wrong, and I stopped. ($e)');
    } finally {
      _set(busy: false);
    }
  }

  void _say(String text, {bool fromUser = false}) => _set(
        messages: [
          if (mounted) ...state.messages,
          AssistantMessage(text, fromUser: fromUser),
        ],
      );

  void _set({
    List<AssistantMessage>? messages,
    bool? busy,
    PlanReady? pending,
    PlanQuestion? question,
    ExecutionReport? lastRun,
    bool clearPending = false,
    bool clearQuestion = false,
    bool clearLastRun = false,
  }) {
    if (!mounted) return;
    state = AssistantState(
      messages: messages ?? state.messages,
      busy: busy ?? state.busy,
      pending: clearPending ? null : pending ?? state.pending,
      question: clearQuestion ? null : question ?? state.question,
      lastRun: clearLastRun ? null : lastRun ?? state.lastRun,
    );
  }
}
