import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homestock/features/inventory/data/repositories/mock_item_repository.dart';
import 'package:homestock/features/movement/data/repositories/mock_movement_repository.dart';
import 'package:homestock/features/rooms/data/repositories/mock_room_repository.dart';
import 'package:homestock/features/rooms/domain/entities/boundary_point.dart';
import 'package:homestock/features/storage/data/repositories/mock_storage_repository.dart';
import 'package:homestock/features/storage/domain/entities/storage_position.dart';
import 'package:homestock/shared/data/local_store.dart';
import 'package:homestock/shared/data/mock_database.dart';

void main() {
  const home = 'home-001';
  final db = MockDatabase.instance;
  late Directory folder;
  late File file;
  final opened = <LocalStore>[];

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('homestock_store_');
    file = File('${folder.path}/${LocalStore.fileName}');
  });

  tearDown(() async {
    db.onChanged = null;
    db.clearAllData();
    // A save may still be running, and it needs the folder.
    for (final store in opened) {
      await store.flush();
    }
    opened.clear();
    await folder.delete(recursive: true);
  });

  Future<LocalStore> openEmpty() async {
    final store = LocalStore(file);
    opened.add(store);
    await store.open();
    return store;
  }

  /// Closes the app and opens it again.
  Future<LocalStore> restart(LocalStore old) async {
    await old.flush();
    db
      ..onChanged = null
      ..clearAllData();
    return openEmpty();
  }

  /// A room with an outline, two shelves, a placed shelf and a moved item.
  Future<void> fill() async {
    final room = (await MockRoomRepository().createRoom(
      homeId: home,
      name: 'Study',
    ))
        .valueOrNull!;
    await MockRoomRepository().saveRoomBoundary(
      homeId: home,
      roomId: room.id,
      points: [
        for (final (i, (lat, lng)) in const [
          (12.0, 79.0),
          (12.0, 79.00004),
          (12.00003, 79.00004),
          (12.00003, 79.0),
        ].indexed)
          BoundaryPoint(
            id: 'p$i',
            latitude: lat,
            longitude: lng,
            accuracyMetres: i == 0 ? null : 4.5,
            index: i,
            capturedAt: DateTime.now(),
          ),
      ],
    );
    final storage = MockStorageRepository();
    final units = [
      for (final name in ['Shelf 1', 'Shelf 2'])
        (await storage.createStorageUnit(
          homeId: home,
          roomId: room.id,
          name: name,
          type: 'Shelf',
          capacityItems: 50,
          expectedCategories: ['Books'],
        ))
            .valueOrNull!,
    ];
    await storage.registerStoragePosition(
      homeId: home,
      storageId: units.first.id,
      position: StoragePosition(
        storageId: units.first.id,
        latitude: 12.00001,
        longitude: 79.00002,
        accuracyMetres: 0.1,
        registeredAt: DateTime.now(),
      ),
    );
    final item = (await MockItemRepository().createItem(
      homeId: home,
      storageId: units.first.id,
      name: 'Pens "blue" — ₹20',
      quantity: 3,
      tags: ['desk'],
    ))
        .valueOrNull!;
    await MockMovementRepository().moveItem(
      homeId: home,
      itemId: item.id,
      fromStorageId: units.first.id,
      toStorageId: units.last.id,
      note: 'tidy up',
    );
  }

  List<Object> everything() => [
        [...db.homes],
        [...db.rooms],
        [...db.storageUnits],
        [...db.items],
        [...db.movementRecords],
        for (final room in db.rooms)
          for (final p in room.boundary?.points ?? <BoundaryPoint>[])
            '${p.accuracyMetres}',
      ];

  test('starts empty, not with the sample data', () async {
    await openEmpty();
    expect(db.isEmpty, isTrue);
    expect(db.homes.single.name, 'My Home');
  });

  test('every record is the same after a restart', () async {
    final store = await openEmpty();
    await fill();
    final before = everything();
    await restart(store);
    expect(everything(), before);
    expect(db.items.single.quantity, 3);
    expect(db.rooms.single.totalItemCount, 3);
  });

  test('label numbers continue after a restart', () async {
    final store = await openEmpty();
    await fill();
    expect(db.storageUnits.last.qrId, 'HS-ST-00002');
    await restart(store);
    expect(db.nextStorageQrId(), 'HS-ST-00003');
  });

  test('the label of a deleted unit is not used again', () async {
    final store = await openEmpty();
    await fill();
    await MockStorageRepository().deleteStorageUnit(
      homeId: home,
      storageId: db.storageUnits.last.id,
    );
    await restart(store);
    expect(db.nextStorageQrId(), 'HS-ST-00003');
  });

  test('clearing the data removes it from the phone but not the numbering',
      () async {
    final store = await openEmpty();
    await fill();
    await store.flush();
    db.clearAllData(keepLabelNumbers: true);
    await store.flush();
    for (final f in folder.listSync().whereType<File>()) {
      expect(f.readAsStringSync(), isNot(contains('Pens')), reason: f.path);
    }
    await restart(store);
    expect(db.isEmpty, isTrue);
    expect(db.nextStorageQrId(), 'HS-ST-00003');
  });

  test('homes and the active home are kept', () async {
    final store = await openEmpty();
    final flat = db.createHome(name: 'City Flat', address: '5 Main Road');
    store.activeHomeId = flat.id;
    final again = await restart(store);
    expect(db.homes.map((h) => h.name), ['My Home', 'City Flat']);
    expect(again.activeHomeId, flat.id);
  });

  test('a damaged file is set aside and the backup is used', () async {
    final store = await openEmpty();
    await fill();
    await store.flush();
    db.nextStorageQrId(); // A second save, so that a backup exists.
    await store.flush();
    await file.writeAsString('{"version": 1, "homes": [');
    await restart(store);
    expect(db.items.single.name, startsWith('Pens'));
    expect(
      folder.listSync().where((f) => f.path.contains('.unreadable-')),
      hasLength(1),
    );
  });

  test('a file from a newer version is not overwritten', () async {
    const text = '{"version": 99}';
    await file.writeAsString(text);
    final store = await openEmpty();
    await fill();
    await store.flush();
    final kept =
        folder.listSync().singleWhere((f) => f.path.contains('.unreadable-'));
    expect(File(kept.path).readAsStringSync(), text);
  });

  test('a failed save is reported, and the next one clears it', () async {
    final store = await openEmpty();
    // A folder in the way of the temporary file makes writing impossible.
    final block = await Directory('${file.path}.tmp').create();
    db.nextStorageQrId();
    await store.flush();
    expect(store.error.value, isNotNull);
    await block.delete();
    db.nextStorageQrId();
    await store.flush();
    expect(store.error.value, isNull);
    expect(
      (jsonDecode(await file.readAsString()) as Map)['last_label_number'],
      2,
    );
  });

  test('many quick changes are all saved', () async {
    final store = await openEmpty();
    await fill();
    await Future.wait([
      for (var i = 0; i < 200; i++)
        MockItemRepository().createItem(
          homeId: home,
          storageId: db.storageUnits.first.id,
          name: 'Item $i',
          quantity: 1,
        ),
    ]);
    await restart(store);
    expect(db.items, hasLength(201));
    expect(db.rooms.single.totalItemCount, 203);
  });
}
