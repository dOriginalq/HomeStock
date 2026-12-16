import 'package:flutter_test/flutter_test.dart';
import 'package:homestock/core/services/location_service.dart';
import 'package:homestock/core/services/spatial_service.dart';
import 'package:homestock/features/inventory/data/repositories/mock_item_repository.dart';
import 'package:homestock/features/qr/domain/services/qr_pdf_service.dart';
import 'package:homestock/features/rooms/data/repositories/mock_room_repository.dart';
import 'package:homestock/features/rooms/domain/entities/boundary_point.dart';
import 'package:homestock/features/rooms/domain/entities/room_boundary.dart';
import 'package:homestock/features/search/data/repositories/mock_search_repository.dart';
import 'package:homestock/features/storage/data/repositories/mock_storage_repository.dart';
import 'package:homestock/features/storage/domain/entities/storage_unit.dart';
import 'package:homestock/shared/data/mock_database.dart';

void main() {
  late MockDatabase db;
  late MockRoomRepository roomRepo;
  late MockStorageRepository storageRepo;
  late MockItemRepository itemRepo;
  late MockSearchRepository searchRepo;

  setUp(() {
    db = MockDatabase.instance;
    roomRepo = MockRoomRepository(db: db);
    storageRepo = MockStorageRepository(db: db);
    itemRepo = MockItemRepository(db: db);
    searchRepo = MockSearchRepository(db: db);
  });

  group('Phase II Multi-Home & Container Relocation', () {
    test('Multi-home isolation: home-001 and home-002 rooms do not leak', () async {
      final home1Rooms = await roomRepo.getRooms('home-001');
      final home2Rooms = await roomRepo.getRooms('home-002');

      expect(home1Rooms.isSuccess, isTrue);
      expect(home2Rooms.isSuccess, isTrue);
      expect(home1Rooms.valueOrNull!.any((r) => r.name == 'Bedroom'), isTrue);
      expect(home1Rooms.valueOrNull!.any((r) => r.name == 'Main Cabin'), isFalse);
      expect(home2Rooms.valueOrNull!.any((r) => r.name == 'Main Cabin'), isTrue);
      expect(home2Rooms.valueOrNull!.any((r) => r.name == 'Bedroom'), isFalse);
    });

    test('Creating a new home adds it to MockDatabase', () {
      final before = db.homes.length;
      final created = db.createHome(name: 'Test Studio', address: '101 Main St');
      expect(db.homes.length, before + 1);
      expect(created.name, 'Test Studio');
      // Cleanup so singleton state remains tidy
      db.homes.removeWhere((h) => h.id == created.id);
    });

    test('O(1) container relocation moves all contained items to new room in search', () async {
      final storageRes = await storageRepo.createStorageUnit(
        homeId: 'home-002',
        roomId: 'room-cabin-main',
        name: 'Relocation Crate',
        type: 'Box',
      );
      final crate = storageRes.valueOrNull!;

      final itemRes = await itemRepo.createItem(
        homeId: 'home-002',
        storageId: crate.id,
        name: 'Compass Set',
        category: 'Tools',
        tags: const ['navigation', 'outdoor'],
      );
      final compass = itemRes.valueOrNull!;

      final newRoomRes = await roomRepo.createRoom(
        homeId: 'home-002',
        name: 'Boathouse',
      );
      final boathouse = newRoomRes.valueOrNull!;

      // O(1) update: change only the storage unit's roomId
      final updateRes = await storageRepo.updateStorageUnit(
        crate.copyWith(roomId: boathouse.id),
      );
      expect(updateRes.isSuccess, isTrue);

      // Search with roomIdFilter for Boathouse should resolve the Compass Set
      final searchRes = await searchRepo.searchItems(
        homeId: 'home-002',
        query: 'navigation',
        roomIdFilter: boathouse.id,
      );
      expect(searchRes.isSuccess, isTrue);
      expect(searchRes.valueOrNull!.length, 1);
      expect(searchRes.valueOrNull!.first.item.id, compass.id);
      expect(searchRes.valueOrNull!.first.room.id, boathouse.id);

      // Cleanup
      await itemRepo.deleteItem(homeId: 'home-002', itemId: compass.id);
      await storageRepo.deleteStorageUnit(homeId: 'home-002', storageId: crate.id);
      await roomRepo.deleteRoom(homeId: 'home-002', roomId: boathouse.id);
    });

    test('orderVerticesCounterClockwise untangles bowtie points into a valid simple polygon', () {
      const spatial = SpatialService();
      final now = DateTime.now();
      // Bowtie / crossed order: top-left, bottom-right, top-right, bottom-left
      final crossed = [
        BoundaryPoint(id: '1', latitude: 12.0005, longitude: 79.7770, capturedAt: now, index: 0),
        BoundaryPoint(id: '2', latitude: 12.0000, longitude: 79.7775, capturedAt: now, index: 1),
        BoundaryPoint(id: '3', latitude: 12.0005, longitude: 79.7775, capturedAt: now, index: 2),
        BoundaryPoint(id: '4', latitude: 12.0000, longitude: 79.7770, capturedAt: now, index: 3),
      ];
      final ordered = spatial.orderVerticesCounterClockwise(crossed);
      final boundary = RoomBoundary(
        roomId: 'r-test',
        points: ordered,
        capturedAt: now,
        isComplete: true,
      );
      expect(spatial.validateBoundary(boundary).isSuccess, isTrue);
      expect(
        spatial
            .isPointInBoundary(latitude: 12.00025, longitude: 79.77725, boundary: boundary)
            .isSuccess,
        isTrue,
      );
    });

    test('fitCleanRectangle converts noisy collinear indoor GPS points into a valid 4-corner room', () {
      const spatial = SpatialService();
      final now = DateTime.now();
      final noisyLine = [
        BoundaryPoint(id: '1', latitude: 12.00010, longitude: 79.77710, capturedAt: now, index: 0),
        BoundaryPoint(id: '2', latitude: 12.00011, longitude: 79.77711, capturedAt: now, index: 1),
        BoundaryPoint(id: '3', latitude: 12.00012, longitude: 79.77712, capturedAt: now, index: 2),
      ];
      final rect = spatial.fitCleanRectangle(noisyLine);
      expect(rect.length, 4);
      final boundary = RoomBoundary(
        roomId: 'r-rect',
        points: rect,
        capturedAt: now,
        isComplete: true,
      );
      expect(spatial.validateBoundary(boundary).isSuccess, isTrue);
      expect(spatial.polygonAreaMetres(rect), greaterThan(5.0));
    });

    test('offsetCoordinateByMetres & coordinateToLocalMetres preserve sub-metre (0.5m) precision', () {
      const spatial = SpatialService();
      const anchorLat = 12.0005;
      const anchorLng = 79.7771;
      final (lat, lng) = spatial.offsetCoordinateByMetres(
        anchorLat: anchorLat,
        anchorLng: anchorLng,
        dxMetres: 0.5,
        dyMetres: -0.8,
      );
      final (dx, dy) = spatial.coordinateToLocalMetres(
        anchorLat: anchorLat,
        anchorLng: anchorLng,
        latitude: lat,
        longitude: lng,
      );
      expect(dx, closeTo(0.5, 0.01));
      expect(dy, closeTo(-0.8, 0.01));
    });

    test('NativeLocationService.weightedAverage prioritizes tighter GPS fixes over noisy ±20m fixes', () {
      final now = DateTime.now();
      final samples = [
        BoundaryPoint(id: 's1', latitude: 12.0000, longitude: 79.7770, accuracyMetres: 20.0, capturedAt: now, index: 0),
        BoundaryPoint(id: 's2', latitude: 12.0010, longitude: 79.7780, accuracyMetres: 2.0, capturedAt: now, index: 0),
        BoundaryPoint(id: 's3', latitude: 12.0010, longitude: 79.7780, accuracyMetres: 2.0, capturedAt: now, index: 0),
      ];
      final avg = NativeLocationService.weightedAverage(
        samples: samples,
        index: 0,
        pointId: 'avg-0',
      );
      // The two ±2m fixes dominate the noisy ±20m fix
      expect(avg.latitude, closeTo(12.0010, 0.00005));
      expect(avg.accuracyMetres!, lessThan(2.0));
    });

    test('predictRoomShape regularizes skewed indoor GPS diamond/kite into a clean 4-corner Rectangle', () {
      const spatial = SpatialService();
      final now = DateTime.now();
      // Skewed diagonal kite like indoor GPS drift (acute spikes)
      final skewed = [
        BoundaryPoint(id: '1', latitude: 12.00040, longitude: 79.77700, capturedAt: now, index: 0),
        BoundaryPoint(id: '2', latitude: 12.00022, longitude: 79.77718, capturedAt: now, index: 1),
        BoundaryPoint(id: '3', latitude: 12.00000, longitude: 79.77735, capturedAt: now, index: 2),
        BoundaryPoint(id: '4', latitude: 12.00018, longitude: 79.77712, capturedAt: now, index: 3),
      ];
      final pred = spatial.predictRoomShape(skewed);
      expect(pred.shapeLabel, contains('Rectangular'));
      expect(pred.points.length, 4);
      final boundary = RoomBoundary(
        roomId: 'r-pred',
        points: pred.points,
        capturedAt: now,
        isComplete: true,
      );
      expect(spatial.validateBoundary(boundary).isSuccess, isTrue);
    });

    test('QrPdfService.buildLabelPdfBytes generates a valid non-empty PDF document', () async {
      final now = DateTime.now();
      final unit = StorageUnit(
        id: 'st-pdf-test',
        homeId: 'home-001',
        roomId: 'room-1',
        qrId: 'HS-ST-00001',
        name: 'Top Shelf',
        type: 'Shelf',
        createdAt: now,
        updatedAt: now,
      );
      final bytes = await QrPdfService.buildLabelPdfBytes(
        storageUnit: unit,
        roomName: 'Study Room',
      );
      expect(bytes.length, greaterThan(500));
      // Verify PDF magic header "%PDF-"
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });
}
