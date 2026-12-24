import 'package:flutter_test/flutter_test.dart';
import 'package:homestock/features/assistant/domain/entities/assistant_call.dart';
import 'package:homestock/features/assistant/domain/entities/assistant_plan.dart';
import 'package:homestock/features/assistant/domain/services/assistant_executor.dart';
import 'package:homestock/features/assistant/domain/services/assistant_planner.dart';
import 'package:homestock/features/assistant/domain/services/home_snapshot.dart';
import 'package:homestock/features/assistant/domain/services/rule_matcher.dart';
import 'package:homestock/features/inventory/data/repositories/mock_item_repository.dart';
import 'package:homestock/features/movement/data/repositories/mock_movement_repository.dart';
import 'package:homestock/features/qr/domain/services/qr_pdf_service.dart';
import 'package:homestock/features/rooms/data/repositories/mock_room_repository.dart';
import 'package:homestock/features/storage/data/repositories/mock_storage_repository.dart';
import 'package:homestock/features/storage/domain/entities/storage_position.dart';
import 'package:homestock/features/storage/domain/entities/storage_unit.dart';
import 'package:homestock/shared/data/mock_database.dart';

const homeId = 'home-001';

void main() {
  final db = MockDatabase.instance;
  final rooms = MockRoomRepository(db: db);
  final storage = MockStorageRepository(db: db);
  final items = MockItemRepository(db: db);
  late List<StorageUnit> labelled;
  late AssistantExecutor executor;

  setUp(() {
    db.clearAllData();
    labelled = [];
    executor = AssistantExecutor(
      rooms: rooms,
      storage: storage,
      items: items,
      movement: MockMovementRepository(db: db),
      exportLabels: (units, roomNames) async {
        labelled = units;
        return '/tmp/labels.pdf';
      },
    );
  });

  Future<PlanOutcome> planCalls(List<AssistantCall> calls) async {
    final snapshot = await HomeSnapshot.load(
      homeId: homeId,
      rooms: rooms,
      storage: storage,
      items: items,
    );
    return AssistantPlanner(snapshot).plan(calls);
  }

  Future<PlanOutcome> plan(String message) =>
      planCalls(RuleMatcher.match(message)!);

  Future<ExecutionReport> run(String message) async {
    final outcome = await plan(message);
    expect(outcome, isA<PlanReady>(), reason: message);
    final report = await executor.run(outcome as PlanReady);
    expect(report.error, isNull, reason: message);
    return report;
  }

  Future<String> rejection(String message) async {
    final outcome = await plan(message);
    expect(outcome, isA<PlanRejected>(), reason: message);
    return (outcome as PlanRejected).message;
  }

  List<String> unitNames() => db.storageUnits.map((u) => u.name).toList();

  test('planning changes nothing until the plan is run', () async {
    final outcome = await plan('create 4 shelves in study');
    expect((outcome as PlanReady).preview, [
      'Create room Study',
      'Create 4 units in Study: Shelf 1, Shelf 2, Shelf 3, Shelf 4',
    ]);
    expect(db.rooms, isEmpty);
    expect(db.storageUnits, isEmpty);
  });

  test('creates shelves in a new room and labels only those', () async {
    await run('create a drawer in study');
    final report = await run('create 4 shelves in study and print their labels');
    expect(db.rooms.single.name, 'Study');
    expect(
      labelled.map((u) => u.name),
      ['Shelf 1', 'Shelf 2', 'Shelf 3', 'Shelf 4'],
    );
    expect(report.pdfPath, '/tmp/labels.pdf');
  });

  test('every record in a batch gets its own ID', () async {
    await run('create 20 shelves in study');
    expect(db.storageUnits.map((u) => u.id).toSet(), hasLength(20));
    expect(db.storageUnits.map((u) => u.qrId).toSet(), hasLength(20));
    await run('add pens, books, cups and plates to Shelf 1');
    expect(db.items.map((i) => i.id).toSet(), hasLength(4));
    await run('move everything from Shelf 1 to Shelf 2');
    expect(db.movementRecords.map((m) => m.id).toSet(), hasLength(4));
  });

  test('numbering continues after existing units', () async {
    await run('create 2 shelves in study');
    await run('create 2 more shelves in study');
    expect(unitNames(), ['Shelf 1', 'Shelf 2', 'Shelf 3', 'Shelf 4']);
  });

  test('undo removes only what the batch created', () async {
    await run('create 2 shelves in study');
    final report = await run('create 3 shelves in study');
    expect(await executor.undo(report), isEmpty);
    expect(unitNames(), ['Shelf 1', 'Shelf 2']);
    expect(db.rooms, hasLength(1));
  });

  test('undo keeps a unit that has been used since', () async {
    final report = await run('create 2 shelves in study');
    await run('add a lamp to Shelf 1');
    final kept = await executor.undo(report);
    expect(kept, [
      'Kept Shelf 1: it has items in it.',
      'Kept room Study: it has storage units.',
    ]);
    expect(unitNames(), ['Shelf 1']);
    expect(db.items.single.name, 'Lamp');
  });

  test('undoing a move adds a reverse movement record', () async {
    await run('create 2 shelves in study');
    await run('add a lamp to Shelf 1');
    final origin = db.items.single.currentStorageId;
    final report = await run('move the lamp to Shelf 2');
    expect(db.items.single.currentStorageId, isNot(origin));
    expect(await executor.undo(report), isEmpty);
    expect(db.items.single.currentStorageId, origin);
    expect(db.movementRecords, hasLength(2));
  });

  test('moving a unit clears its position and undo restores it', () async {
    await run('create 2 shelves in study');
    await run('create rooms Garage');
    final position = StoragePosition(
      storageId: db.storageUnits.first.id,
      latitude: 1,
      longitude: 2,
      registeredAt: DateTime(2026),
    );
    await storage.registerStoragePosition(
      homeId: homeId,
      storageId: db.storageUnits.first.id,
      position: position,
    );
    final report = await run('move Shelf 1 to the garage');
    expect(db.storageUnits.first.position, isNull);
    expect(db.storageUnits.first.isPositionRegistered, isFalse);
    expect(await executor.undo(report), isEmpty);
    expect(db.storageUnits.first.position, position);
    expect(db.storageUnits.first.isPositionRegistered, isTrue);
    expect(db.rooms.first.id, db.storageUnits.first.roomId);
  });

  test('asks when a name matches two units, then uses the answer', () async {
    await run('create a shelf called Books in study');
    await run('create a shelf called Books in garage');
    final question = await plan('add a lamp to Books') as PlanQuestion;
    expect(
      question.options.map((o) => o.label),
      ['Books (Study)', 'Books (Garage)'],
    );
    final answered = await planCalls(question.answer(question.options[1].value));
    await executor.run(answered as PlanReady);
    expect(db.items.single.currentStorageId, db.storageUnits.last.id);

    // Naming the room avoids the question.
    await run('add a cup to Books in the study');
    expect(db.items.last.currentStorageId, db.storageUnits.first.id);
  });

  test('rejects unsafe, unknown or impossible actions', () async {
    await run('create 2 shelves in study');
    expect(await rejection('add a lamp to Shelf 9'), contains("can't find"));
    expect(await rejection('create 21 shelves in study'), contains('1 to 20'));
    expect(await rejection('create 3 boxes in Shelf 1'), contains('not a room'));

    for (final call in const [
      AssistantCall('delete_everything'),
      AssistantCall('create_rooms', {
        'names': ['A'],
        'sql': 'x',
      }),
      AssistantCall('create_storage_units', {'count': -1, 'type': 'Shelf'}),
      AssistantCall('create_storage_units', {
        'count': 2,
        'type': {'a': 1},
      }),
    ]) {
      expect(await planCalls([call]), isA<PlanRejected>(), reason: '$call');
    }
  });

  test('one bad action rejects the whole request', () async {
    final outcome = await planCalls(const [
      AssistantCall('create_rooms', {
        'names': ['Attic'],
      }),
      AssistantCall('add_items', {
        'items': ['lamp'],
        'unit': 'Nowhere',
      }),
    ]);
    expect(outcome, isA<PlanRejected>());
    expect(db.rooms, isEmpty);
  });

  test('a later action can use a unit created earlier in the request', () async {
    final outcome = await planCalls(const [
      AssistantCall('create_storage_units', {
        'type': 'Shelf',
        'count': 1,
        'room': 'Attic',
      }),
      AssistantCall('add_items', {
        'items': ['3 pens'],
        'unit': 'Shelf 1',
      }),
    ]);
    await executor.run(outcome as PlanReady);
    expect(db.items.single.quantity, 3);
    expect(db.items.single.currentStorageId, db.storageUnits.single.id);
  });

  test('a failed step stops the plan and can be undone', () async {
    final failing = AssistantExecutor(
      rooms: rooms,
      storage: storage,
      items: items,
      movement: MockMovementRepository(db: db),
      exportLabels: (_, __) async => throw StateError('no printer'),
    );
    final outcome = await plan('create 2 shelves in study and print their labels');
    final report = await failing.run(outcome as PlanReady);
    expect(report.error, contains('no printer'));
    expect(db.storageUnits, hasLength(2));
    expect(await failing.undo(report), isEmpty);
    expect(db.storageUnits, isEmpty);
    expect(db.rooms, isEmpty);
  });

  test('finds items and lists contents', () async {
    await run('create 2 shelves in study');
    await run('add a passport and 3 pens to Shelf 1');
    final found = await plan('where is my passport?') as PlanReady;
    expect(found.steps, isEmpty);
    expect(found.answers.single, 'Found:\n• Passport: Shelf 1 (Study)');
    final contents = await plan("what's in Shelf 1") as PlanReady;
    expect(
      contents.answers.single,
      'In Shelf 1 (Study):\n• Passport\n• Pens × 3',
    );
    final empty = await plan("what's in Shelf 2") as PlanReady;
    expect(empty.answers.single, 'Shelf 2 (Study) is empty.');
  });

  test('label sheet PDF holds several pages of labels', () async {
    await run('create 9 shelves in study');
    final bytes = await QrPdfService.buildLabelSheetPdfBytes(
      storageUnits: db.storageUnits,
      roomNames: {db.rooms.single.id: 'Study'},
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    final pages =
        RegExp(r'/Type\s*/Page\b(?!s)').allMatches(String.fromCharCodes(bytes));
    expect(pages, hasLength(2));
  });
}
