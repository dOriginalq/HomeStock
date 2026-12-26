import 'dart:async';

import '../../features/authentication/domain/entities/user_entity.dart';
import '../../features/home/domain/entities/home_entity.dart';
import '../../features/inventory/domain/entities/item.dart';
import '../../features/movement/domain/entities/movement_record.dart';
import '../../features/rooms/domain/entities/boundary_point.dart';
import '../../features/rooms/domain/entities/room.dart';
import '../../features/rooms/domain/entities/room_boundary.dart';
import '../../features/storage/domain/entities/storage_position.dart';
import '../../features/storage/domain/entities/storage_unit.dart';

/// In-memory reactive database singleton used by the app when Firestore is off,
/// and by tests.
///
/// Starts with sample data for tests. The app replaces it with the user's own
/// records at launch, and `LocalStore` writes every change to the phone.
class MockDatabase {
  MockDatabase._() {
    _initializeData();
  }

  static final MockDatabase instance = MockDatabase._();

  // Streams / Controllers for reactive UI updates
  final _roomsController = StreamController<List<Room>>.broadcast();
  final _storageController = StreamController<List<StorageUnit>>.broadcast();
  final _itemsController = StreamController<List<Item>>.broadcast();
  final _movementController = StreamController<List<MovementRecord>>.broadcast();

  // Storage
  final List<UserEntity> users = [];
  final List<HomeEntity> homes = [];
  final List<Room> rooms = [];
  final List<StorageUnit> storageUnits = [];
  final List<Item> items = [];
  final List<MovementRecord> movementRecords = [];

  int _storageIdCounter = 42;

  /// Called after any change to the records.
  void Function()? onChanged;

  /// Number on the newest QR label. It only goes up, so a printed label can
  /// never come to mean a different storage unit.
  int get lastLabelNumber => _storageIdCounter;

  bool get isEmpty =>
      rooms.isEmpty &&
      storageUnits.isEmpty &&
      items.isEmpty &&
      movementRecords.isEmpty;

  Stream<List<Room>> watchRooms(String homeId) => _roomsController.stream;
  Stream<List<StorageUnit>> watchStorageUnits() => _storageController.stream;
  Stream<List<Item>> watchItems() => _itemsController.stream;
  Stream<List<MovementRecord>> watchMovement() => _movementController.stream;

  void notifyRoomsChanged() {
    _roomsController.add(List.unmodifiable(rooms));
    onChanged?.call();
  }

  void notifyStorageChanged() {
    _storageController.add(List.unmodifiable(storageUnits));
    onChanged?.call();
  }

  void notifyItemsChanged() {
    _itemsController.add(List.unmodifiable(items));
    onChanged?.call();
  }

  void notifyMovementChanged() {
    _movementController.add(List.unmodifiable(movementRecords));
    onChanged?.call();
  }

  String nextStorageQrId() {
    _storageIdCounter++;
    onChanged?.call();
    return 'HS-ST-${_storageIdCounter.toString().padLeft(5, '0')}';
  }

  /// Creates and registers a new residence (HomeEntity) for multi-home support.
  HomeEntity createHome({required String name, String? address}) {
    final now = DateTime.now();
    final home = HomeEntity(
      id: 'home-${(homes.length + 1).toString().padLeft(3, '0')}',
      ownerId: users.isNotEmpty ? users.first.id : 'user-001',
      name: name,
      address: address,
      createdAt: now,
      updatedAt: now,
    );
    homes.add(home);
    onChanged?.call();
    return home;
  }

  /// Clears all seeded/existing rooms, storage units, items, and movement
  /// history so the user starts with a completely clean slate for real-world
  /// GPS boundary capture and QR registration.
  ///
  /// With [keepLabelNumbers], new storage units continue after the last label
  /// number, so labels printed before the reset are not reused.
  void clearAllData({bool keepLabelNumbers = false}) {
    final now = DateTime.now();
    homes
      ..clear()
      ..add(
        HomeEntity(
          id: 'home-001',
          ownerId: users.isNotEmpty ? users.first.id : 'user-001',
          name: 'My Home',
          createdAt: now,
          updatedAt: now,
        ),
      );
    rooms.clear();
    storageUnits.clear();
    items.clear();
    movementRecords.clear();
    if (!keepLabelNumbers) _storageIdCounter = 0;

    notifyRoomsChanged();
    notifyStorageChanged();
    notifyItemsChanged();
    notifyMovementChanged();
  }

  /// Replaces every record, for example with those saved on the phone.
  void replaceAll({
    required List<HomeEntity> homes,
    required List<Room> rooms,
    required List<StorageUnit> storageUnits,
    required List<Item> items,
    required List<MovementRecord> movementRecords,
    required int lastLabelNumber,
  }) {
    this.homes
      ..clear()
      ..addAll(homes);
    this.rooms
      ..clear()
      ..addAll(rooms);
    this.storageUnits
      ..clear()
      ..addAll(storageUnits);
    this.items
      ..clear()
      ..addAll(items);
    this.movementRecords
      ..clear()
      ..addAll(movementRecords);

    // Never fall behind a label that is already in use.
    _storageIdCounter = lastLabelNumber;
    for (final unit in storageUnits) {
      final number = int.tryParse(unit.qrId.split('-').last) ?? 0;
      if (number > _storageIdCounter) _storageIdCounter = number;
    }

    recalculateRoomCounts();
    notifyStorageChanged();
    notifyItemsChanged();
    notifyMovementChanged();
  }

  /// Synchronizes denormalized storageUnitCount and totalItemCount on all rooms.
  void recalculateRoomCounts() {
    for (var i = 0; i < rooms.length; i++) {
      final r = rooms[i];
      final units = storageUnits
          .where((s) => s.homeId == r.homeId && s.roomId == r.id)
          .toList();
      final totalItems = units.fold<int>(0, (sum, u) => sum + u.itemCount);
      if (r.storageUnitCount != units.length || r.totalItemCount != totalItems) {
        rooms[i] = r.copyWith(
          storageUnitCount: units.length,
          totalItemCount: totalItems,
        );
      }
    }
    notifyRoomsChanged();
  }

  void _initializeData() {
    final now = DateTime.now();

    // 1. Current Test User
    final currentUser = UserEntity(
      id: 'user-001',
      email: 'demo@homestock.io',
      displayName: 'Demo User',
      createdAt: DateTime(2024, 1, 1),
    );
    users.add(currentUser);

    // 2. Default Homes (multi-home support)
    final defaultHome = HomeEntity(
      id: 'home-001',
      ownerId: currentUser.id,
      name: 'Oakwood Residence',
      address: '742 Evergreen Terrace',
      createdAt: now.subtract(const Duration(days: 30)),
      updatedAt: now,
    );
    final secondaryHome = HomeEntity(
      id: 'home-002',
      ownerId: currentUser.id,
      name: 'Lakeview Cottage',
      address: '14 Pine Shore Road',
      createdAt: now.subtract(const Duration(days: 15)),
      updatedAt: now,
    );
    homes.addAll([defaultHome, secondaryHome]);

    // 3. Bedroom Boundary Polygon (5 points matching reference UI)
    // Points forming the clean room polygon:
    final bedroomBoundaryPoints = [
      BoundaryPoint(
        id: 'pt-1',
        latitude: 37.7755,
        longitude: -122.4195,
        capturedAt: now.subtract(const Duration(days: 10)),
        accuracyMetres: 1.8,
        index: 0,
      ),
      BoundaryPoint(
        id: 'pt-2',
        latitude: 37.7755,
        longitude: -122.4184,
        capturedAt: now.subtract(const Duration(days: 10)),
        accuracyMetres: 1.9,
        index: 1,
      ),
      BoundaryPoint(
        id: 'pt-3',
        latitude: 37.7745,
        longitude: -122.4184,
        capturedAt: now.subtract(const Duration(days: 10)),
        accuracyMetres: 2.1,
        index: 2,
      ),
      BoundaryPoint(
        id: 'pt-4',
        latitude: 37.7745,
        longitude: -122.4190,
        capturedAt: now.subtract(const Duration(days: 10)),
        accuracyMetres: 2.0,
        index: 3,
      ),
      BoundaryPoint(
        id: 'pt-5',
        latitude: 37.7745,
        longitude: -122.4195,
        capturedAt: now.subtract(const Duration(days: 10)),
        accuracyMetres: 1.7,
        index: 4,
      ),
    ];

    final bedroomBoundary = RoomBoundary(
      roomId: 'room-bedroom',
      points: bedroomBoundaryPoints,
      capturedAt: now.subtract(const Duration(days: 10)),
      isComplete: true,
    );

    final livingRoomBoundary = RoomBoundary(
      roomId: 'room-living',
      points: [
        BoundaryPoint(
          id: 'lr-1',
          latitude: 37.7755,
          longitude: -122.4182,
          capturedAt: now.subtract(const Duration(days: 9)),
          accuracyMetres: 1.9,
          index: 0,
        ),
        BoundaryPoint(
          id: 'lr-2',
          latitude: 37.7755,
          longitude: -122.4170,
          capturedAt: now.subtract(const Duration(days: 9)),
          accuracyMetres: 2.0,
          index: 1,
        ),
        BoundaryPoint(
          id: 'lr-3',
          latitude: 37.7745,
          longitude: -122.4170,
          capturedAt: now.subtract(const Duration(days: 9)),
          accuracyMetres: 2.1,
          index: 2,
        ),
        BoundaryPoint(
          id: 'lr-4',
          latitude: 37.7745,
          longitude: -122.4182,
          capturedAt: now.subtract(const Duration(days: 9)),
          accuracyMetres: 1.8,
          index: 3,
        ),
      ],
      capturedAt: now.subtract(const Duration(days: 9)),
      isComplete: true,
    );

    final studyRoomBoundary = RoomBoundary(
      roomId: 'room-study',
      points: [
        BoundaryPoint(
          id: 'sr-1',
          latitude: 37.7743,
          longitude: -122.4195,
          capturedAt: now.subtract(const Duration(days: 8)),
          accuracyMetres: 1.7,
          index: 0,
        ),
        BoundaryPoint(
          id: 'sr-2',
          latitude: 37.7743,
          longitude: -122.4184,
          capturedAt: now.subtract(const Duration(days: 8)),
          accuracyMetres: 2.0,
          index: 1,
        ),
        BoundaryPoint(
          id: 'sr-3',
          latitude: 37.7735,
          longitude: -122.4184,
          capturedAt: now.subtract(const Duration(days: 8)),
          accuracyMetres: 1.9,
          index: 2,
        ),
        BoundaryPoint(
          id: 'sr-4',
          latitude: 37.7735,
          longitude: -122.4195,
          capturedAt: now.subtract(const Duration(days: 8)),
          accuracyMetres: 1.8,
          index: 3,
        ),
      ],
      capturedAt: now.subtract(const Duration(days: 8)),
      isComplete: true,
    );

    // 4. Rooms
    final bedroom = Room(
      id: 'room-bedroom',
      homeId: defaultHome.id,
      name: 'Bedroom',
      description: 'Primary master bedroom on 2nd floor',
      boundary: bedroomBoundary,
      storageUnitCount: 3,
      totalItemCount: 12,
      createdAt: now.subtract(const Duration(days: 10)),
      updatedAt: now,
    );

    final livingRoom = Room(
      id: 'room-living',
      homeId: defaultHome.id,
      name: 'Living Room',
      description: 'Main living area with media console',
      boundary: livingRoomBoundary,
      storageUnitCount: 1,
      totalItemCount: 2,
      createdAt: now.subtract(const Duration(days: 9)),
      updatedAt: now,
    );

    final studyRoom = Room(
      id: 'room-study',
      homeId: defaultHome.id,
      name: 'Study Room',
      description: 'Home office and library',
      boundary: studyRoomBoundary,
      storageUnitCount: 1,
      totalItemCount: 2,
      createdAt: now.subtract(const Duration(days: 8)),
      updatedAt: now,
    );

    // Secondary Home (Lakeview Cottage) Rooms
    final cabinMainBoundary = RoomBoundary(
      roomId: 'room-cabin-main',
      points: [
        BoundaryPoint(
          id: 'cm-1',
          latitude: 38.9399,
          longitude: -119.9775,
          capturedAt: now.subtract(const Duration(days: 12)),
          accuracyMetres: 2.0,
          index: 0,
        ),
        BoundaryPoint(
          id: 'cm-2',
          latitude: 38.9399,
          longitude: -119.9765,
          capturedAt: now.subtract(const Duration(days: 12)),
          accuracyMetres: 2.1,
          index: 1,
        ),
        BoundaryPoint(
          id: 'cm-3',
          latitude: 38.9390,
          longitude: -119.9765,
          capturedAt: now.subtract(const Duration(days: 12)),
          accuracyMetres: 1.9,
          index: 2,
        ),
        BoundaryPoint(
          id: 'cm-4',
          latitude: 38.9390,
          longitude: -119.9775,
          capturedAt: now.subtract(const Duration(days: 12)),
          accuracyMetres: 1.8,
          index: 3,
        ),
      ],
      capturedAt: now.subtract(const Duration(days: 12)),
      isComplete: true,
    );

    final cabinMainRoom = Room(
      id: 'room-cabin-main',
      homeId: secondaryHome.id,
      name: 'Main Cabin',
      description: 'Open-plan living & gear staging room',
      boundary: cabinMainBoundary,
      storageUnitCount: 2,
      totalItemCount: 3,
      createdAt: now.subtract(const Duration(days: 12)),
      updatedAt: now,
    );

    rooms.addAll([bedroom, livingRoom, studyRoom, cabinMainRoom]);

    // 5. Storage Units in Bedroom (Matching UI Screenshot)
    final shelfA = StorageUnit(
      id: 'storage-shelf-a',
      homeId: defaultHome.id,
      roomId: bedroom.id,
      qrId: 'HS-ST-00042',
      name: 'Shelf A',
      type: 'Shelf',
      description: 'Floating wooden wall shelf above desk',
      capacityItems: 50,
      expectedCategories: const ['Books', 'Documents', 'Electronics'],
      position: StoragePosition(
        storageId: 'storage-shelf-a',
        latitude: 37.7752,
        longitude: -122.4190,
        accuracyMetres: 2.2,
        registeredAt: now.subtract(const Duration(days: 5)),
      ),
      itemCount: 5,
      isPositionRegistered: true,
      createdAt: now.subtract(const Duration(days: 5)),
      updatedAt: now,
    );

    final drawer1 = StorageUnit(
      id: 'storage-drawer-1',
      homeId: defaultHome.id,
      roomId: bedroom.id,
      qrId: 'HS-ST-00043',
      name: 'Drawer 1',
      type: 'Drawer',
      description: 'Top drawer of bedside nightstand',
      capacityItems: 20,
      expectedCategories: const ['Electronics', 'Clothing'],
      position: StoragePosition(
        storageId: 'storage-drawer-1',
        latitude: 37.7747,
        longitude: -122.4194,
        accuracyMetres: 2.5,
        registeredAt: now.subtract(const Duration(days: 4)),
      ),
      itemCount: 3,
      isPositionRegistered: true,
      createdAt: now.subtract(const Duration(days: 4)),
      updatedAt: now,
    );

    final wardrobe = StorageUnit(
      id: 'storage-wardrobe',
      homeId: defaultHome.id,
      roomId: bedroom.id,
      qrId: 'HS-ST-00044',
      name: 'Wardrobe',
      type: 'Wardrobe',
      description: 'Double-door wooden wardrobe closet',
      capacityItems: 100,
      expectedCategories: const ['Clothing'],
      position: StoragePosition(
        storageId: 'storage-wardrobe',
        latitude: 37.7748,
        longitude: -122.4186,
        accuracyMetres: 2.0,
        registeredAt: now.subtract(const Duration(days: 3)),
      ),
      itemCount: 4,
      isPositionRegistered: true,
      createdAt: now.subtract(const Duration(days: 3)),
      updatedAt: now,
    );

    final mediaConsole = StorageUnit(
      id: 'storage-media-console',
      homeId: defaultHome.id,
      roomId: livingRoom.id,
      qrId: 'HS-ST-00045',
      name: 'Media Console',
      type: 'Cabinet',
      description: 'Low oak media cabinet under TV',
      capacityItems: 30,
      expectedCategories: const ['Electronics', 'Household'],
      position: StoragePosition(
        storageId: 'storage-media-console',
        latitude: 37.7751,
        longitude: -122.4176,
        accuracyMetres: 2.0,
        registeredAt: now.subtract(const Duration(days: 4)),
      ),
      itemCount: 2,
      isPositionRegistered: true,
      createdAt: now.subtract(const Duration(days: 4)),
      updatedAt: now,
    );

    final studyCabinet = StorageUnit(
      id: 'storage-study-cabinet',
      homeId: defaultHome.id,
      roomId: studyRoom.id,
      qrId: 'HS-ST-00046',
      name: 'Study Cabinet',
      type: 'Cabinet',
      description: 'Lockable filing and gear cabinet in Study Room',
      capacityItems: 40,
      expectedCategories: const ['Documents', 'Electronics', 'Books'],
      position: StoragePosition(
        storageId: 'storage-study-cabinet',
        latitude: 37.7739,
        longitude: -122.4190,
        accuracyMetres: 1.9,
        registeredAt: now.subtract(const Duration(days: 6)),
      ),
      itemCount: 2,
      isPositionRegistered: true,
      createdAt: now.subtract(const Duration(days: 6)),
      updatedAt: now,
    );

    final cabinGearLocker = StorageUnit(
      id: 'storage-cabin-locker',
      homeId: secondaryHome.id,
      roomId: cabinMainRoom.id,
      qrId: 'HS-ST-00047',
      name: 'Gear Locker',
      type: 'Cupboard',
      description: 'Waterproof outdoor gear & lantern locker',
      capacityItems: 35,
      expectedCategories: const ['Sports', 'Tools', 'Household'],
      position: StoragePosition(
        storageId: 'storage-cabin-locker',
        latitude: 38.9395,
        longitude: -119.9770,
        accuracyMetres: 2.1,
        registeredAt: now.subtract(const Duration(days: 10)),
      ),
      itemCount: 2,
      isPositionRegistered: true,
      createdAt: now.subtract(const Duration(days: 10)),
      updatedAt: now,
    );

    final cabinPantryBox = StorageUnit(
      id: 'storage-cabin-box',
      homeId: secondaryHome.id,
      roomId: cabinMainRoom.id,
      qrId: 'HS-ST-00048',
      name: 'Pantry Bin',
      type: 'Box',
      description: 'Sealed dry goods & camping cookware bin',
      capacityItems: 25,
      expectedCategories: const ['Kitchen', 'Food'],
      position: StoragePosition(
        storageId: 'storage-cabin-box',
        latitude: 38.9393,
        longitude: -119.9768,
        accuracyMetres: 2.3,
        registeredAt: now.subtract(const Duration(days: 9)),
      ),
      itemCount: 1,
      isPositionRegistered: true,
      createdAt: now.subtract(const Duration(days: 9)),
      updatedAt: now,
    );

    _storageIdCounter = 48;
    storageUnits.addAll([
      shelfA,
      drawer1,
      wardrobe,
      mediaConsole,
      studyCabinet,
      cabinGearLocker,
      cabinPantryBox,
    ]);

    // 6. Items inside Storage Units
    items.addAll([
      // Shelf A (5 items)
      Item(
        id: 'item-001',
        homeId: defaultHome.id,
        currentStorageId: shelfA.id,
        name: 'Data Structures & Algorithms Book',
        category: 'Books',
        quantity: 1,
        description: 'Hardcover university textbook',
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now,
      ),
      Item(
        id: 'item-002',
        homeId: defaultHome.id,
        currentStorageId: shelfA.id,
        name: 'Digital SLR Camera',
        category: 'Electronics',
        quantity: 1,
        description: 'Canon EOS Rebel with 50mm lens',
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now,
      ),
      Item(
        id: 'item-003',
        homeId: defaultHome.id,
        currentStorageId: shelfA.id,
        name: 'HDMI 2.1 Ultra High Speed Cable',
        category: 'Electronics',
        quantity: 2,
        description: 'Braided 2m 4K@120Hz cable',
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now,
      ),
      Item(
        id: 'item-004',
        homeId: defaultHome.id,
        currentStorageId: shelfA.id,
        name: 'Grid Moleskine Notebook',
        category: 'Documents',
        quantity: 1,
        description: 'Black pocket journal',
        createdAt: now.subtract(const Duration(days: 4)),
        updatedAt: now,
      ),
      Item(
        id: 'item-005',
        homeId: defaultHome.id,
        currentStorageId: shelfA.id,
        name: 'Passport & Travel Documents Folder',
        category: 'Documents',
        quantity: 1,
        description: 'Leather organizer with international documents',
        createdAt: now.subtract(const Duration(days: 4)),
        updatedAt: now,
      ),

      // Drawer 1 (3 items)
      Item(
        id: 'item-006',
        homeId: defaultHome.id,
        currentStorageId: drawer1.id,
        name: '65W USB-C GaN Charger',
        category: 'Electronics',
        quantity: 1,
        description: 'Multi-port travel adapter',
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now,
      ),
      Item(
        id: 'item-007',
        homeId: defaultHome.id,
        currentStorageId: drawer1.id,
        name: 'Noise Cancelling Earbuds',
        category: 'Electronics',
        quantity: 1,
        description: 'Wireless earbuds in charging case',
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now,
      ),
      Item(
        id: 'item-008',
        homeId: defaultHome.id,
        currentStorageId: drawer1.id,
        name: 'Reading Glasses & Microfiber Cloth',
        category: 'Household',
        quantity: 1,
        description: '+1.50 diopter frame in hard case',
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now,
      ),

      // Wardrobe (4 items)
      Item(
        id: 'item-009',
        homeId: defaultHome.id,
        currentStorageId: wardrobe.id,
        name: 'Wool Winter Coat',
        category: 'Clothing',
        quantity: 1,
        description: 'Charcoal grey overcoat',
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now,
      ),
      Item(
        id: 'item-010',
        homeId: defaultHome.id,
        currentStorageId: wardrobe.id,
        name: 'Formal Navy Suit',
        category: 'Clothing',
        quantity: 1,
        description: 'Tailored 2-piece wool suit on garment hanger',
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now,
      ),
      Item(
        id: 'item-011',
        homeId: defaultHome.id,
        currentStorageId: wardrobe.id,
        name: 'Cotton Oxford Button-Down Shirts',
        category: 'Clothing',
        quantity: 5,
        description: 'Assorted white and light blue shirts',
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now,
      ),
      Item(
        id: 'item-012',
        homeId: defaultHome.id,
        currentStorageId: wardrobe.id,
        name: 'Denim Jeans',
        category: 'Clothing',
        quantity: 3,
        description: 'Slim straight fit dark wash jeans',
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now,
      ),

      // Living Room - Media Console
      Item(
        id: 'item-013',
        homeId: defaultHome.id,
        currentStorageId: mediaConsole.id,
        name: 'Bluetooth Soundbar Remote',
        category: 'Electronics',
        quantity: 1,
        description: 'Replacement IR & Bluetooth remote control',
        tags: const ['living room', 'audio', 'remote'],
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now,
      ),
      Item(
        id: 'item-014',
        homeId: defaultHome.id,
        currentStorageId: mediaConsole.id,
        name: 'Board Game Collection',
        category: 'Toys',
        quantity: 1,
        description: 'Catan and Ticket to Ride boxed sets',
        tags: const ['games', 'family'],
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now,
      ),

      // Study Room - Study Cabinet
      Item(
        id: 'item-015',
        homeId: defaultHome.id,
        currentStorageId: studyCabinet.id,
        name: 'Tax Return Archive Folder',
        category: 'Documents',
        quantity: 1,
        description: '2023-2026 financial filings and receipts',
        tags: const ['tax', 'finance', 'important'],
        createdAt: now.subtract(const Duration(days: 6)),
        updatedAt: now,
      ),
      Item(
        id: 'item-016',
        homeId: defaultHome.id,
        currentStorageId: studyCabinet.id,
        name: 'Portable SSD 2TB Backup',
        category: 'Electronics',
        quantity: 1,
        description: 'Encrypted USB-C solid state drive',
        tags: const ['backup', 'storage', 'usb-c'],
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now,
      ),

      // Lakeview Cottage (home-002) Items
      Item(
        id: 'item-101',
        homeId: secondaryHome.id,
        currentStorageId: cabinGearLocker.id,
        name: 'Rechargeable LED Camp Lantern',
        category: 'Household',
        quantity: 2,
        description: 'Water-resistant 1000-lumen lantern',
        tags: const ['camping', 'emergency', 'light'],
        createdAt: now.subtract(const Duration(days: 10)),
        updatedAt: now,
      ),
      Item(
        id: 'item-102',
        homeId: secondaryHome.id,
        currentStorageId: cabinGearLocker.id,
        name: 'Multi-Tool & Utility Kit',
        category: 'Tools',
        quantity: 1,
        description: 'Stainless steel folding multi-tool with bit set',
        tags: const ['tools', 'repair'],
        createdAt: now.subtract(const Duration(days: 9)),
        updatedAt: now,
      ),
      Item(
        id: 'item-103',
        homeId: secondaryHome.id,
        currentStorageId: cabinPantryBox.id,
        name: 'Titanium Camp Stove & Kettle',
        category: 'Kitchen',
        quantity: 1,
        description: 'Compact backpacking stove and 1L kettle',
        tags: const ['cooking', 'outdoor'],
        createdAt: now.subtract(const Duration(days: 8)),
        updatedAt: now,
      ),
    ]);

    // 7. Movement History Records
    movementRecords.add(
      MovementRecord(
        id: 'mov-001',
        itemId: 'item-002',
        homeId: defaultHome.id,
        fromStorageId: 'storage-study-cabinet',
        toStorageId: shelfA.id,
        fromRoomId: studyRoom.id,
        toRoomId: bedroom.id,
        note: 'Moved camera to bedroom shelf for upcoming trip packing',
        movedAt: now.subtract(const Duration(days: 1)),
      ),
    );
  }
}
