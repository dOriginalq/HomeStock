import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/result/result.dart';
import '../../../inventory/data/models/item_model.dart';
import '../../../rooms/data/models/room_model.dart';
import '../../../rooms/domain/entities/room.dart';
import '../../../storage/data/models/storage_model.dart';
import '../../../storage/domain/entities/storage_unit.dart';
import '../../domain/entities/item_search_result.dart';
import '../../domain/repositories/search_repository.dart';

/// Cloud Firestore implementation of [SearchRepository].
///
/// Queries `homes/{homeId}/items`, resolves each matching item's parent
/// [StorageUnit] and [Room] in parallel, and applies optional category,
/// room, and case-insensitive substring filters over name, description,
/// category, and tags.
class FirestoreSearchRepository implements SearchRepository {
  FirestoreSearchRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _homeDoc(String homeId) =>
      _firestore.collection(AppConstants.colHomes).doc(homeId);

  @override
  Future<Result<List<ItemSearchResult>>> searchItems({
    required String homeId,
    required String query,
    String? categoryFilter,
    String? roomIdFilter,
  }) async {
    try {
      final homeRef = _homeDoc(homeId);

      // Fetch items (pre-filtered by category when provided), storage units, and rooms in parallel.
      Query<Map<String, dynamic>> itemQuery =
          homeRef.collection(AppConstants.colItems);
      if (categoryFilter != null && categoryFilter.isNotEmpty) {
        itemQuery = itemQuery.where('category', isEqualTo: categoryFilter);
      }

      final snapshots = await Future.wait([
        itemQuery.get(),
        homeRef.collection(AppConstants.colStorageUnits).get(),
        homeRef.collection(AppConstants.colRooms).get(),
      ]);

      final items = snapshots[0]
          .docs
          .map((doc) => ItemModel.fromFirestore(doc).toEntity())
          .toList();

      final storageById = <String, StorageUnit>{
        for (final doc in snapshots[1].docs)
          doc.id: StorageUnitModel.fromFirestore(doc).toEntity(),
      };

      final roomById = <String, Room>{
        for (final doc in snapshots[2].docs)
          doc.id: RoomModel.fromFirestore(doc).toEntity(),
      };

      final lowerQuery = query.toLowerCase().trim();
      final results = <ItemSearchResult>[];

      for (final item in items) {
        if (lowerQuery.isNotEmpty) {
          final matchName = item.name.toLowerCase().contains(lowerQuery);
          final matchDesc =
              item.description?.toLowerCase().contains(lowerQuery) ?? false;
          final matchCat =
              item.category?.toLowerCase().contains(lowerQuery) ?? false;
          final matchTag =
              item.tags.any((t) => t.toLowerCase().contains(lowerQuery));
          if (!matchName && !matchDesc && !matchCat && !matchTag) {
            continue;
          }
        }

        final storageUnit = storageById[item.currentStorageId];
        if (storageUnit == null) continue;

        if (roomIdFilter != null &&
            roomIdFilter.isNotEmpty &&
            storageUnit.roomId != roomIdFilter) {
          continue;
        }

        final room = roomById[storageUnit.roomId];
        if (room == null) continue;

        results.add(
          ItemSearchResult(
            item: item,
            storageUnit: storageUnit,
            room: room,
          ),
        );
      }

      return Result.success(results);
    } on FirebaseException catch (e) {
      return Result.failure(
        FirebaseFailure(
          message: e.message ?? 'Firestore search error',
          code: e.code,
        ),
      );
    } catch (e) {
      return Result.failure(UnexpectedFailure(message: e.toString()));
    }
  }
}
