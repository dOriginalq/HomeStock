import '../../../inventory/domain/entities/item.dart';
import '../../../inventory/domain/repositories/item_repository.dart';
import '../../../rooms/domain/entities/room.dart';
import '../../../rooms/domain/repositories/room_repository.dart';
import '../../../storage/domain/entities/storage_unit.dart';
import '../../../storage/domain/repositories/storage_repository.dart';

/// What one home contains at the moment a request is planned.
///
/// It is never sent to the model server, which receives only the message text.
final class HomeSnapshot {
  const HomeSnapshot({
    required this.homeId,
    this.rooms = const [],
    this.units = const [],
    this.items = const [],
  });

  final String homeId;
  final List<Room> rooms;
  final List<StorageUnit> units;
  final List<Item> items;

  static Future<HomeSnapshot> load({
    required String homeId,
    required RoomRepository rooms,
    required StorageRepository storage,
    required ItemRepository items,
  }) async =>
      HomeSnapshot(
        homeId: homeId,
        rooms: await rooms.watchRooms(homeId).first,
        units: await storage.watchAllStorageUnits(homeId).first,
        items: await items.watchAllItems(homeId).first,
      );
}
