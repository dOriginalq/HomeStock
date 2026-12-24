import '../../../inventory/domain/entities/item.dart';
import '../../../rooms/domain/entities/room.dart';
import '../../../storage/domain/entities/storage_unit.dart';
import 'assistant_call.dart';

/// A room a plan refers to: one that exists, or one the plan will create.
final class PlannedRoom {
  PlannedRoom.existing(Room this.existing) : name = existing.name;
  PlannedRoom.toCreate(this.name) : existing = null;

  final Room? existing;
  final String name;
}

/// A storage unit a plan refers to: existing, or created by the plan.
final class PlannedUnit {
  PlannedUnit.existing(StorageUnit this.existing, this.room)
      : name = existing.name,
        type = existing.type;
  PlannedUnit.toCreate({
    required this.name,
    required this.type,
    required this.room,
  }) : existing = null;

  final StorageUnit? existing;
  final String name;
  final String type;
  final PlannedRoom room;

  String get label => '$name (${room.name})';
}

/// One write the executor performs through the existing repositories.
sealed class PlanStep {
  const PlanStep();
}

final class CreateRoomStep extends PlanStep {
  const CreateRoomStep(this.room);
  final PlannedRoom room;
}

final class CreateUnitStep extends PlanStep {
  const CreateUnitStep(this.unit);
  final PlannedUnit unit;
}

final class AddItemStep extends PlanStep {
  const AddItemStep({
    required this.unit,
    required this.name,
    required this.quantity,
  });
  final PlannedUnit unit;
  final String name;
  final int quantity;
}

final class MoveItemStep extends PlanStep {
  const MoveItemStep({required this.item, required this.to});
  final Item item;
  final PlannedUnit to;
}

final class MoveUnitStep extends PlanStep {
  const MoveUnitStep({required this.unit, required this.to});
  final StorageUnit unit;
  final PlannedRoom to;
}

final class ExportLabelsStep extends PlanStep {
  const ExportLabelsStep(this.units);
  final List<PlannedUnit> units;
}

/// Result of planning a request.
sealed class PlanOutcome {
  const PlanOutcome();
}

/// Everything resolved. [steps] is empty for read-only requests.
final class PlanReady extends PlanOutcome {
  const PlanReady({
    required this.homeId,
    required this.calls,
    required this.steps,
    required this.preview,
    required this.answers,
  });

  final String homeId;

  /// The calls this plan came from, kept so it can be rebuilt at Confirm.
  final List<AssistantCall> calls;
  final List<PlanStep> steps;

  /// Lines shown on the confirmation card.
  final List<String> preview;

  /// Replies to read-only actions such as "where is my passport".
  final List<String> answers;
}

/// One choice offered when a name is missing or matches several things.
final class PlanOption {
  const PlanOption({required this.label, required this.value});
  final String label;
  final String value;
}

/// The planner needs the user to choose before it can continue.
final class PlanQuestion extends PlanOutcome {
  const PlanQuestion({
    required this.question,
    required this.options,
    required this.calls,
    required this.callIndex,
    required this.argument,
    this.listIndex,
  });

  final String question;
  final List<PlanOption> options;
  final List<AssistantCall> calls;
  final int callIndex;
  final String argument;

  /// Position inside [argument] when that argument is a list.
  final int? listIndex;

  /// Returns the calls with the chosen [value] filled in.
  List<AssistantCall> answer(String value) {
    final call = calls[callIndex];
    final index = listIndex;
    Object? filled = value;
    if (index != null) {
      final raw = call.arguments[argument];
      final list = <Object?>[if (raw is List) ...raw else raw];
      list[index] = value;
      filled = list;
    }
    return [
      for (var i = 0; i < calls.length; i++)
        if (i == callIndex) call.withArgument(argument, filled) else calls[i],
    ];
  }
}

/// The request cannot be done. Nothing has been changed.
final class PlanRejected extends PlanOutcome {
  const PlanRejected(this.message);
  final String message;
}
