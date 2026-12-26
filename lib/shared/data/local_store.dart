import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../features/home/domain/entities/home_entity.dart';
import '../../features/inventory/domain/entities/item.dart';
import '../../features/movement/domain/entities/movement_record.dart';
import '../../features/rooms/domain/entities/boundary_point.dart';
import '../../features/rooms/domain/entities/room.dart';
import '../../features/rooms/domain/entities/room_boundary.dart';
import '../../features/storage/domain/entities/storage_position.dart';
import '../../features/storage/domain/entities/storage_unit.dart';
import 'mock_database.dart';

/// Keeps the contents of a [MockDatabase] in one file on the phone.
///
/// Every change is written soon after it happens. The new file is written
/// beside the old one and then swapped in, and the previous version is kept as
/// a backup, so a crash during a save cannot destroy the data.
class LocalStore {
  LocalStore(this.file, {MockDatabase? db}) : _db = db ?? MockDatabase.instance;

  static const int version = 1;
  static const String fileName = 'homestock_data.json';

  final File file;
  final MockDatabase _db;

  /// Why the last save failed, or null if it worked.
  final ValueNotifier<String?> error = ValueNotifier(null);

  String _activeHomeId = 'home-001';
  bool _dirty = false;
  Future<void>? _saving;

  File get _backup => File('${file.path}.bak');
  File get _temporary => File('${file.path}.tmp');

  String get activeHomeId => _activeHomeId;
  set activeHomeId(String value) {
    if (value == _activeHomeId) return;
    _activeHomeId = value;
    _changed();
  }

  /// Fills the database from the file, then starts saving changes.
  ///
  /// A file that cannot be read is set aside, never overwritten, and the backup
  /// is used instead. With neither, the app starts empty.
  Future<void> open() async {
    _db.clearAllData();
    for (final source in [file, _backup]) {
      if (!await source.exists()) continue;
      try {
        _restore(jsonDecode(await source.readAsString()) as Map<String, Object?>);
        break;
      } catch (e) {
        debugPrint('Could not read ${source.path}: $e');
        _db.clearAllData();
        final stamp = DateTime.now().millisecondsSinceEpoch;
        await source.rename('${source.path}.unreadable-$stamp');
      }
    }
    _db.onChanged = _changed;
  }

  void _changed() {
    _dirty = true;
    // Wait for the current event to finish, so a change that touches several
    // records is saved whole.
    _saving ??= Future(_saveUntilClean);
  }

  /// Completes when every change made so far is on disk.
  Future<void> flush() async {
    while (_saving != null) {
      await _saving;
    }
  }

  Future<void> _saveUntilClean() async {
    try {
      while (_dirty) {
        _dirty = false;
        final text = jsonEncode(_snapshot());
        await file.parent.create(recursive: true);
        await _temporary.writeAsString(text, flush: true);
        if (await file.exists()) await file.rename(_backup.path);
        await _temporary.rename(file.path);
        // After "Clear All Data", the backup must not keep the old records.
        if (_db.isEmpty && await _backup.exists()) await _backup.delete();
      }
      error.value = null;
    } catch (e) {
      debugPrint('Could not save: $e');
      error.value = 'Your last change could not be saved on this phone.';
    } finally {
      _saving = null;
    }
  }

  // --- Reading and writing records -----------------------------------------

  Map<String, Object?> _snapshot() => {
        'version': version,
        'active_home_id': _activeHomeId,
        'last_label_number': _db.lastLabelNumber,
        'homes': [
          for (final h in _db.homes)
            {
              'id': h.id,
              'owner_id': h.ownerId,
              'name': h.name,
              'address': h.address,
              'created_at': _time(h.createdAt),
              'updated_at': _time(h.updatedAt),
            },
        ],
        'rooms': [
          for (final r in _db.rooms)
            {
              'id': r.id,
              'home_id': r.homeId,
              'name': r.name,
              'description': r.description,
              'boundary': _boundaryToJson(r.boundary),
              'created_at': _time(r.createdAt),
              'updated_at': _time(r.updatedAt),
            },
        ],
        'storage_units': [
          for (final s in _db.storageUnits)
            {
              'id': s.id,
              'home_id': s.homeId,
              'room_id': s.roomId,
              'qr_id': s.qrId,
              'name': s.name,
              'type': s.type,
              'description': s.description,
              'capacity_items': s.capacityItems,
              'expected_categories': s.expectedCategories,
              'position': _positionToJson(s.position),
              'item_count': s.itemCount,
              'is_position_registered': s.isPositionRegistered,
              'created_at': _time(s.createdAt),
              'updated_at': _time(s.updatedAt),
            },
        ],
        'items': [
          for (final i in _db.items)
            {
              'id': i.id,
              'home_id': i.homeId,
              'current_storage_id': i.currentStorageId,
              'name': i.name,
              'description': i.description,
              'category': i.category,
              'quantity': i.quantity,
              'image_url': i.imageUrl,
              'tags': i.tags,
              'created_at': _time(i.createdAt),
              'updated_at': _time(i.updatedAt),
            },
        ],
        'movement_records': [
          for (final m in _db.movementRecords)
            {
              'id': m.id,
              'item_id': m.itemId,
              'home_id': m.homeId,
              'from_storage_id': m.fromStorageId,
              'to_storage_id': m.toStorageId,
              'from_room_id': m.fromRoomId,
              'to_room_id': m.toRoomId,
              'note': m.note,
              'moved_at': _time(m.movedAt),
            },
        ],
      };

  /// Reads everything before changing the database, so a bad record cannot
  /// leave it half filled.
  void _restore(Map<String, Object?> json) {
    if (json['version'] != version) {
      throw FormatException('Unknown data version ${json['version']}');
    }
    final homes = _records(json, 'homes', (r) {
      return HomeEntity(
        id: r['id']! as String,
        ownerId: r['owner_id']! as String,
        name: r['name']! as String,
        address: r['address'] as String?,
        createdAt: _date(r['created_at']),
        updatedAt: _date(r['updated_at']),
      );
    });
    if (homes.isEmpty) throw const FormatException('No home in the file');
    final rooms = _records(json, 'rooms', (r) {
      return Room(
        id: r['id']! as String,
        homeId: r['home_id']! as String,
        name: r['name']! as String,
        description: r['description'] as String?,
        boundary: _boundaryFromJson(r['boundary']),
        createdAt: _date(r['created_at']),
        updatedAt: _date(r['updated_at']),
      );
    });
    final units = _records(json, 'storage_units', (r) {
      return StorageUnit(
        id: r['id']! as String,
        homeId: r['home_id']! as String,
        roomId: r['room_id']! as String,
        qrId: r['qr_id']! as String,
        name: r['name']! as String,
        type: r['type']! as String,
        description: r['description'] as String?,
        capacityItems: r['capacity_items'] as int?,
        expectedCategories: _strings(r['expected_categories']),
        position: _positionFromJson(r['position']),
        itemCount: r['item_count']! as int,
        isPositionRegistered: r['is_position_registered']! as bool,
        createdAt: _date(r['created_at']),
        updatedAt: _date(r['updated_at']),
      );
    });
    final items = _records(json, 'items', (r) {
      return Item(
        id: r['id']! as String,
        homeId: r['home_id']! as String,
        currentStorageId: r['current_storage_id']! as String,
        name: r['name']! as String,
        description: r['description'] as String?,
        category: r['category'] as String?,
        quantity: r['quantity']! as int,
        imageUrl: r['image_url'] as String?,
        tags: _strings(r['tags']),
        createdAt: _date(r['created_at']),
        updatedAt: _date(r['updated_at']),
      );
    });
    final movements = _records(json, 'movement_records', (r) {
      return MovementRecord(
        id: r['id']! as String,
        itemId: r['item_id']! as String,
        homeId: r['home_id']! as String,
        fromStorageId: r['from_storage_id']! as String,
        toStorageId: r['to_storage_id']! as String,
        fromRoomId: r['from_room_id'] as String?,
        toRoomId: r['to_room_id'] as String?,
        note: r['note'] as String?,
        movedAt: _date(r['moved_at']),
      );
    });
    final lastLabel = json['last_label_number']! as int;
    final active = json['active_home_id'] as String?;

    _db.replaceAll(
      homes: homes,
      rooms: rooms,
      storageUnits: units,
      items: items,
      movementRecords: movements,
      lastLabelNumber: lastLabel,
    );
    _activeHomeId = homes.any((h) => h.id == active) ? active! : homes.first.id;
  }

  static List<T> _records<T>(
    Map<String, Object?> json,
    String key,
    T Function(Map<String, Object?>) read,
  ) =>
      [
        for (final record in json[key]! as List)
          read(record as Map<String, Object?>),
      ];

  static String _time(DateTime time) => time.toUtc().toIso8601String();
  static DateTime _date(Object? value) =>
      DateTime.parse(value! as String).toLocal();
  static List<String> _strings(Object? value) =>
      [for (final text in value! as List) text as String];

  static Map<String, Object?>? _boundaryToJson(RoomBoundary? b) => b == null
      ? null
      : {
          'room_id': b.roomId,
          'is_complete': b.isComplete,
          'captured_at': _time(b.capturedAt),
          'points': [
            for (final p in b.points)
              {
                'id': p.id,
                'latitude': p.latitude,
                'longitude': p.longitude,
                'accuracy_metres': p.accuracyMetres,
                'index': p.index,
                'captured_at': _time(p.capturedAt),
              },
          ],
        };

  static RoomBoundary? _boundaryFromJson(Object? value) {
    if (value == null) return null;
    final json = value as Map<String, Object?>;
    return RoomBoundary(
      roomId: json['room_id']! as String,
      isComplete: json['is_complete']! as bool,
      capturedAt: _date(json['captured_at']),
      points: _records(json, 'points', (p) {
        return BoundaryPoint(
          id: p['id']! as String,
          latitude: (p['latitude']! as num).toDouble(),
          longitude: (p['longitude']! as num).toDouble(),
          accuracyMetres: (p['accuracy_metres'] as num?)?.toDouble(),
          index: p['index']! as int,
          capturedAt: _date(p['captured_at']),
        );
      }),
    );
  }

  static Map<String, Object?>? _positionToJson(StoragePosition? p) => p == null
      ? null
      : {
          'storage_id': p.storageId,
          'latitude': p.latitude,
          'longitude': p.longitude,
          'accuracy_metres': p.accuracyMetres,
          'registered_at': _time(p.registeredAt),
        };

  static StoragePosition? _positionFromJson(Object? value) {
    if (value == null) return null;
    final json = value as Map<String, Object?>;
    return StoragePosition(
      storageId: json['storage_id']! as String,
      latitude: (json['latitude']! as num).toDouble(),
      longitude: (json['longitude']! as num).toDouble(),
      accuracyMetres: (json['accuracy_metres'] as num?)?.toDouble(),
      registeredAt: _date(json['registered_at']),
    );
  }
}
