import '../../../../core/result/result.dart';
import '../../../inventory/domain/entities/item.dart';
import '../../../inventory/domain/repositories/item_repository.dart';
import '../../../movement/domain/repositories/movement_repository.dart';
import '../../../rooms/domain/repositories/room_repository.dart';
import '../../../storage/domain/entities/storage_unit.dart';
import '../../../storage/domain/repositories/storage_repository.dart';
import '../entities/assistant_plan.dart';

/// Saves labels for [units] as one PDF, opens it, and returns the file path.
typedef LabelExporter = Future<String> Function(
  List<StorageUnit> units,
  Map<String, String> roomNames,
);

/// Something the executor did, with what is needed to reverse it.
sealed class UndoEntry {
  const UndoEntry();
}

final class CreatedRoom extends UndoEntry {
  const CreatedRoom({required this.id, required this.name});
  final String id;
  final String name;
}

final class CreatedUnit extends UndoEntry {
  const CreatedUnit({required this.id, required this.name});
  final String id;
  final String name;
}

final class CreatedItem extends UndoEntry {
  const CreatedItem(this.item);
  final Item item;
}

final class MovedItem extends UndoEntry {
  const MovedItem({
    required this.id,
    required this.name,
    required this.fromStorageId,
    required this.toStorageId,
    this.fromRoomId,
    this.toRoomId,
  });
  final String id;
  final String name;
  final String fromStorageId;
  final String toStorageId;
  final String? fromRoomId;
  final String? toRoomId;
}

final class MovedUnit extends UndoEntry {
  const MovedUnit({required this.before, required this.toRoomId});
  final StorageUnit before;
  final String toRoomId;
}

/// What happened when a plan ran.
final class ExecutionReport {
  const ExecutionReport({
    required this.homeId,
    required this.undo,
    this.pdfPath,
    this.error,
  });

  final String homeId;

  /// Changes that were made, oldest first.
  final List<UndoEntry> undo;
  final String? pdfPath;

  /// Why the plan stopped early, or null if every step ran.
  final String? error;
}

/// Runs confirmed plans through the app's existing repositories.
final class AssistantExecutor {
  const AssistantExecutor({
    required this.rooms,
    required this.storage,
    required this.items,
    required this.movement,
    required this.exportLabels,
  });

  final RoomRepository rooms;
  final StorageRepository storage;
  final ItemRepository items;
  final MovementRepository movement;
  final LabelExporter exportLabels;

  /// Runs the steps of [plan] in order and stops at the first failure.
  Future<ExecutionReport> run(PlanReady plan) async {
    final homeId = plan.homeId;
    final undo = <UndoEntry>[];
    final roomIds = <PlannedRoom, String>{};
    final units = <PlannedUnit, StorageUnit>{};
    String? pdfPath;

    String roomId(PlannedRoom room) => room.existing?.id ?? roomIds[room]!;
    StorageUnit unitOf(PlannedUnit unit) => unit.existing ?? units[unit]!;

    try {
      for (final step in plan.steps) {
        switch (step) {
          case CreateRoomStep(:final room):
            final created = _unwrap(
              await rooms.createRoom(homeId: homeId, name: room.name),
            );
            roomIds[room] = created.id;
            undo.add(CreatedRoom(id: created.id, name: created.name));

          case CreateUnitStep(:final unit):
            final created = _unwrap(
              await storage.createStorageUnit(
                homeId: homeId,
                roomId: roomId(unit.room),
                name: unit.name,
                type: unit.type,
              ),
            );
            units[unit] = created;
            undo.add(CreatedUnit(id: created.id, name: created.name));

          case AddItemStep(:final unit, :final name, :final quantity):
            final created = _unwrap(
              await items.createItem(
                homeId: homeId,
                storageId: unitOf(unit).id,
                name: name,
                quantity: quantity,
              ),
            );
            undo.add(CreatedItem(created));

          case MoveItemStep(:final item, :final to):
            final from = await storage.getStorageUnit(
              homeId: homeId,
              storageId: item.currentStorageId,
            );
            final moved = MovedItem(
              id: item.id,
              name: item.name,
              fromStorageId: item.currentStorageId,
              toStorageId: unitOf(to).id,
              fromRoomId: from.valueOrNull?.roomId,
              toRoomId: roomId(to.room),
            );
            _unwrap(
              await movement.moveItem(
                homeId: homeId,
                itemId: moved.id,
                fromStorageId: moved.fromStorageId,
                toStorageId: moved.toStorageId,
                fromRoomId: moved.fromRoomId,
                toRoomId: moved.toRoomId,
                note: 'Moved by the assistant',
              ),
            );
            undo.add(moved);

          case MoveUnitStep(:final unit, :final to):
            // Reload it, so the write does not carry a stale item count.
            final current = _unwrap(
              await storage.getStorageUnit(homeId: homeId, storageId: unit.id),
            );
            final target = roomId(to);
            _unwrap(
              await storage.updateStorageUnit(
                current.copyWith(
                  roomId: target,
                  clearPosition: true,
                  updatedAt: DateTime.now(),
                ),
              ),
            );
            undo.add(MovedUnit(before: current, toRoomId: target));

          case ExportLabelsStep(units: final planned):
            final labelled = <StorageUnit>[];
            final names = <String, String>{};
            for (final unit in planned) {
              // Reload, because an earlier step may have moved the unit.
              final current = _unwrap(
                await storage.getStorageUnit(
                  homeId: homeId,
                  storageId: unitOf(unit).id,
                ),
              );
              labelled.add(current);
              if (!names.containsKey(current.roomId)) {
                final room = await rooms.getRoom(
                  homeId: homeId,
                  roomId: current.roomId,
                );
                names[current.roomId] =
                    room.valueOrNull?.name ?? unit.room.name;
              }
            }
            pdfPath = await exportLabels(labelled, names);
        }
      }
    } on _StepFailed catch (e) {
      return _report(homeId, undo, pdfPath, e.message);
    } catch (e) {
      return _report(homeId, undo, pdfPath, '$e');
    }
    return _report(homeId, undo, pdfPath, null);
  }

  /// Reverses [report], newest change first.
  ///
  /// Only things that batch created are removed, and only if nothing has been
  /// put in them since. Returns one line for each change that was kept.
  Future<List<String>> undo(ExecutionReport report) async {
    final kept = <String>[];
    for (final entry in report.undo.reversed) {
      try {
        final reason = await _undoOne(report.homeId, entry);
        if (reason != null) kept.add(reason);
      } on _StepFailed catch (e) {
        kept.add(e.message);
      } catch (e) {
        kept.add('$e');
      }
    }
    return kept;
  }

  Future<String?> _undoOne(String homeId, UndoEntry entry) async {
    switch (entry) {
      case CreatedRoom(:final id, :final name):
        final units = await storage
            .watchStorageUnitsForRoom(homeId: homeId, roomId: id)
            .first;
        if (units.isNotEmpty) return 'Kept room $name: it has storage units.';
        _unwrap(await rooms.deleteRoom(homeId: homeId, roomId: id));

      case CreatedUnit(:final id, :final name):
        final contents = await items
            .watchItemsForStorage(homeId: homeId, storageId: id)
            .first;
        if (contents.isNotEmpty) return 'Kept $name: it has items in it.';
        _unwrap(await storage.deleteStorageUnit(homeId: homeId, storageId: id));

      case CreatedItem(:final item):
        final current =
            (await items.getItem(homeId: homeId, itemId: item.id)).valueOrNull;
        if (current == null) return null; // Already removed by the user.
        if (current.currentStorageId != item.currentStorageId ||
            current.quantity != item.quantity ||
            current.name != item.name) {
          return 'Kept ${current.name}: it was changed afterwards.';
        }
        _unwrap(await items.deleteItem(homeId: homeId, itemId: item.id));

      case MovedItem():
        final current =
            (await items.getItem(homeId: homeId, itemId: entry.id)).valueOrNull;
        if (current == null || current.currentStorageId != entry.toStorageId) {
          return 'Left ${entry.name} where it is: it was changed afterwards.';
        }
        // History is append-only, so an undone move is a second, reverse move.
        _unwrap(
          await movement.moveItem(
            homeId: homeId,
            itemId: entry.id,
            fromStorageId: entry.toStorageId,
            toStorageId: entry.fromStorageId,
            fromRoomId: entry.toRoomId,
            toRoomId: entry.fromRoomId,
            note: 'Assistant move undone',
          ),
        );

      case MovedUnit(:final before, :final toRoomId):
        final current = (await storage.getStorageUnit(
          homeId: homeId,
          storageId: before.id,
        ))
            .valueOrNull;
        if (current == null ||
            current.roomId != toRoomId ||
            current.isPositionRegistered) {
          return 'Left ${before.name} where it is: it was changed afterwards.';
        }
        _unwrap(
          await storage.updateStorageUnit(
            current.copyWith(
              roomId: before.roomId,
              position: before.position,
              isPositionRegistered: before.isPositionRegistered,
              updatedAt: DateTime.now(),
            ),
          ),
        );
    }
    return null;
  }

  static ExecutionReport _report(
    String homeId,
    List<UndoEntry> undo,
    String? pdfPath,
    String? error,
  ) =>
      ExecutionReport(
        homeId: homeId,
        undo: List.unmodifiable(undo),
        pdfPath: pdfPath,
        error: error,
      );

  static T _unwrap<T>(Result<T> result) => result.when(
        success: (value) => value,
        failure: (failure) => throw _StepFailed(failure.message),
      );
}

final class _StepFailed implements Exception {
  const _StepFailed(this.message);
  final String message;
}
