import 'dart:math' as math;

import '../../features/rooms/domain/entities/boundary_point.dart';
import '../../features/rooms/domain/entities/room_boundary.dart';
import '../errors/failures.dart';
import '../result/result.dart';

/// Pure-Dart spatial service for HomeStock.
///
/// Responsibilities:
/// - Construct and validate room boundary polygons.
/// - Perform point-in-polygon tests (ray-casting algorithm).
/// - Calculate distances between GPS coordinates.
///
/// This class has zero Flutter or Firebase dependencies.
/// Every method is independently unit-testable.
///
/// # Algorithm: Ray-casting (even-odd rule)
/// For a point P, cast a horizontal ray to the right.
/// Count polygon edge crossings. Odd count = inside; even count = outside.
/// Reference: W. Randolph Franklin, "PNPOLY" (1970).
final class SpatialService {
  const SpatialService();

  // ---------------------------------------------------------------------------
  // Polygon validation
  // ---------------------------------------------------------------------------

  /// Validates that [boundary] can form a usable polygon.
  ///
  /// Returns [Result.success] with the validated boundary,
  /// or [Result.failure] with a descriptive failure.
  Result<RoomBoundary> validateBoundary(RoomBoundary boundary) {
    const minPoints = 3;
    if (boundary.points.length < minPoints) {
      return Result.failure(
        InsufficientBoundaryPointsFailure(
          count: boundary.points.length,
          min: minPoints,
        ),
      );
    }

    // Check for degenerate polygons (all points identical or collinear).
    if (_isDegenerate(boundary.points)) {
      return Result.failure(
        const InvalidPolygonFailure(
          message:
              'Room boundary is degenerate (all points are the same or collinear). '
              'Capture points from different corners of the room.',
        ),
      );
    }

    return Result.success(boundary);
  }

  /// Returns true if all [points] are so close together that they cannot
  /// form a meaningful polygon (within ~10cm of each other).
  bool _isDegenerate(List<BoundaryPoint> points) {
    const threshold = 0.000001; // ~0.1m in decimal degrees
    final first = points.first;
    final allSame = points.every(
      (p) =>
          (p.latitude - first.latitude).abs() < threshold &&
          (p.longitude - first.longitude).abs() < threshold,
    );
    if (allSame) return true;

    // Check for collinearity using cross product of consecutive edges.
    if (points.length == 3) {
      final a = points[0];
      final b = points[1];
      final c = points[2];
      final cross = (b.latitude - a.latitude) * (c.longitude - a.longitude) -
          (b.longitude - a.longitude) * (c.latitude - a.latitude);
      return cross.abs() < threshold;
    }

    return false;
  }

  // ---------------------------------------------------------------------------
  // Point-in-polygon (ray-casting)
  // ---------------------------------------------------------------------------

  /// Determines whether the point ([latitude], [longitude]) lies inside
  /// the polygon defined by [boundary].
  ///
  /// Uses the ray-casting (even-odd) algorithm.
  /// Points exactly on the boundary edge may return either true or false
  /// (edge-case behaviour is acceptable given GPS imprecision).
  ///
  /// Returns [Result.failure] with [StorageOutsideRoomFailure] if outside,
  /// or [Result.failure] with [InvalidPolygonFailure] if the boundary is invalid.
  Result<bool> isPointInBoundary({
    required double latitude,
    required double longitude,
    required RoomBoundary boundary,
  }) {
    final validationResult = validateBoundary(boundary);
    if (validationResult.isFailure) {
      return Result.failure(validationResult.failureOrNull!);
    }

    final inside = _rayCasting(
      latitude: latitude,
      longitude: longitude,
      points: boundary.points,
    );

    if (!inside) {
      return Result.failure(const StorageOutsideRoomFailure());
    }

    return Result.success(true);
  }

  /// Raw ray-casting implementation.
  ///
  /// [latitude] / [longitude]: the test point.
  /// [points]: ordered polygon vertices.
  bool _rayCasting({
    required double latitude,
    required double longitude,
    required List<BoundaryPoint> points,
  }) {
    var inside = false;
    final n = points.length;

    var j = n - 1;
    for (var i = 0; i < n; i++) {
      final xi = points[i].longitude;
      final yi = points[i].latitude;
      final xj = points[j].longitude;
      final yj = points[j].latitude;

      // Does the ray from (longitude, latitude) cross this edge?
      final intersect = ((yi > latitude) != (yj > latitude)) &&
          (longitude < (xj - xi) * (latitude - yi) / (yj - yi) + xi);

      if (intersect) inside = !inside;
      j = i;
    }

    return inside;
  }

  // ---------------------------------------------------------------------------
  // Distance calculation (Haversine formula)
  // ---------------------------------------------------------------------------

  /// Calculates the great-circle distance in metres between two GPS points
  /// using the Haversine formula.
  ///
  /// Accurate to within ~0.5% for distances up to hundreds of kilometres.
  double distanceMetres({
    required double lat1,
    required double lng1,
    required double lat2,
    required double lng2,
  }) {
    const earthRadiusM = 6371000.0;
    final dLat = _toRadians(lat2 - lat1);
    final dLng = _toRadians(lng2 - lng1);

    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);

    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusM * c;
  }

  double _toRadians(double degrees) => degrees * math.pi / 180.0;

  // ---------------------------------------------------------------------------
  // Polygon area & perimeter calculation (Geodesic / Shoelace formula)
  // ---------------------------------------------------------------------------

  /// Calculates the approximate planar surface area of the room boundary polygon
  /// in square metres using the Shoelace formula projected on spherical coordinates.
  double polygonAreaMetres(List<BoundaryPoint> points) {
    if (points.length < 3) return 0.0;
    const earthRadiusM = 6371000.0;
    double area = 0.0;
    final n = points.length;

    for (int i = 0; i < n; i++) {
      final j = (i + 1) % n;
      final lat1 = _toRadians(points[i].latitude);
      final lng1 = _toRadians(points[i].longitude);
      final lat2 = _toRadians(points[j].latitude);
      final lng2 = _toRadians(points[j].longitude);

      area += (lng2 - lng1) * (2.0 + math.sin(lat1) + math.sin(lat2));
    }

    area = (area * earthRadiusM * earthRadiusM / 4.0).abs();
    return area;
  }

  /// Calculates the total perimeter of the room boundary polygon in metres.
  double polygonPerimeterMetres(List<BoundaryPoint> points) {
    if (points.length < 2) return 0.0;
    double perimeter = 0.0;
    final n = points.length;

    for (int i = 0; i < n; i++) {
      final j = (i + 1) % n;
      perimeter += distanceMetres(
        lat1: points[i].latitude,
        lng1: points[i].longitude,
        lat2: points[j].latitude,
        lng2: points[j].longitude,
      );
    }

    return perimeter;
  }

  // ---------------------------------------------------------------------------
  // Polygon centroid (for map centering)
  // ---------------------------------------------------------------------------

  /// Calculates the arithmetic centroid of the polygon (not area-weighted).
  ///
  /// Used to centre the map view on the room.
  /// Returns (latitude, longitude) pair.
  (double latitude, double longitude) polygonCentroid(
    List<BoundaryPoint> points,
  ) {
    if (points.isEmpty) return (0, 0);
    final lat = points.map((p) => p.latitude).reduce((a, b) => a + b) /
        points.length;
    final lng = points.map((p) => p.longitude).reduce((a, b) => a + b) /
        points.length;
    return (lat, lng);
  }

  // ---------------------------------------------------------------------------
  // Coordinate normalisation (for map rendering)
  // ---------------------------------------------------------------------------

  /// Converts GPS [points] to normalised canvas coordinates within
  /// a [canvasWidth] × [canvasHeight] rectangle, with [paddingFraction] margin.
  ///
  /// Returns a list of (x, y) pairs in the same order as [points].
  ///
  /// Used by the room map [CustomPainter] to render the polygon.
  List<(double x, double y)> normaliseToCanvas({
    required List<BoundaryPoint> points,
    required double canvasWidth,
    required double canvasHeight,
    double paddingFraction = 0.1,
  }) {
    if (points.isEmpty) return [];
    if (points.length == 1) {
      return [(canvasWidth / 2, canvasHeight / 2)];
    }

    final lats = points.map((p) => p.latitude);
    final lngs = points.map((p) => p.longitude);

    final minLat = lats.reduce(math.min);
    final maxLat = lats.reduce(math.max);
    final minLng = lngs.reduce(math.min);
    final maxLng = lngs.reduce(math.max);

    final latRange = maxLat - minLat;
    final lngRange = maxLng - minLng;

    // Avoid division by zero for single-latitude or single-longitude boundaries.
    final effectiveLat = latRange == 0 ? 1.0 : latRange;
    final effectiveLng = lngRange == 0 ? 1.0 : lngRange;

    final padW = canvasWidth * paddingFraction;
    final padH = canvasHeight * paddingFraction;
    final drawW = canvasWidth - 2 * padW;
    final drawH = canvasHeight - 2 * padH;

    return points.map((p) {
      final normLat = (p.latitude - minLat) / effectiveLat;
      final normLng = (p.longitude - minLng) / effectiveLng;

      // Latitude increases northward (up), but canvas y increases downward.
      final x = padW + normLng * drawW;
      final y = padH + (1.0 - normLat) * drawH;
      return (x, y);
    }).toList();
  }

  /// Converts a single GPS point to canvas coordinates using
  /// the same bounds as [polygonPoints].
  ///
  /// Used to place storage markers on the room map.
  (double x, double y)? normalisePointToCanvas({
    required double latitude,
    required double longitude,
    required List<BoundaryPoint> polygonPoints,
    required double canvasWidth,
    required double canvasHeight,
    double paddingFraction = 0.1,
  }) {
    if (polygonPoints.isEmpty) return null;

    final lats = polygonPoints.map((p) => p.latitude);
    final lngs = polygonPoints.map((p) => p.longitude);

    final minLat = lats.reduce(math.min);
    final maxLat = lats.reduce(math.max);
    final minLng = lngs.reduce(math.min);
    final maxLng = lngs.reduce(math.max);

    final latRange = maxLat - minLat;
    final lngRange = maxLng - minLng;

    final effectiveLat = latRange == 0 ? 1.0 : latRange;
    final effectiveLng = lngRange == 0 ? 1.0 : lngRange;

    final padW = canvasWidth * paddingFraction;
    final padH = canvasHeight * paddingFraction;
    final drawW = canvasWidth - 2 * padW;
    final drawH = canvasHeight - 2 * padH;

    final normLat = (latitude - minLat) / effectiveLat;
    final normLng = (longitude - minLng) / effectiveLng;

    final x = padW + normLng * drawW;
    final y = padH + (1.0 - normLat) * drawH;
    return (x, y);
  }

  // ---------------------------------------------------------------------------
  // Polygon ordering & indoor-GPS regularization
  // ---------------------------------------------------------------------------

  /// Orders [points] counter-clockwise around their arithmetic centroid so
  /// polygon edges connect cleanly around the perimeter without self-intersecting
  /// bowties or crossed lines.
  List<BoundaryPoint> orderVerticesCounterClockwise(List<BoundaryPoint> points) {
    if (points.length < 3) return List<BoundaryPoint>.from(points);
    final (cLat, cLng) = polygonCentroid(points);
    final sorted = List<BoundaryPoint>.from(points)
      ..sort((a, b) {
        final angleA = math.atan2(a.latitude - cLat, a.longitude - cLng);
        final angleB = math.atan2(b.latitude - cLat, b.longitude - cLng);
        return angleA.compareTo(angleB);
      });
    return [
      for (var i = 0; i < sorted.length; i++) sorted[i].copyWith(index: i),
    ];
  }

  /// Fits a clean 4-corner axis-aligned rectangle around the GPS bounding box
  /// of [points], ensuring a minimum span (~4m) when indoor GPS drift collapses
  /// points onto a near-collinear line.
  List<BoundaryPoint> fitCleanRectangle(List<BoundaryPoint> points) {
    if (points.isEmpty) return [];
    final now = DateTime.now();
    final lats = points.map((p) => p.latitude);
    final lngs = points.map((p) => p.longitude);
    var minLat = lats.reduce(math.min);
    var maxLat = lats.reduce(math.max);
    var minLng = lngs.reduce(math.min);
    var maxLng = lngs.reduce(math.max);

    // Ensure at least ~4 metres span on each axis (0.000036 deg ≈ 4m)
    const minSpan = 0.000036;
    if ((maxLat - minLat) < minSpan) {
      final mid = (minLat + maxLat) / 2;
      minLat = mid - minSpan / 2;
      maxLat = mid + minSpan / 2;
    }
    if ((maxLng - minLng) < minSpan) {
      final mid = (minLng + maxLng) / 2;
      minLng = mid - minSpan / 2;
      maxLng = mid + minSpan / 2;
    }

    final avgAcc = points
            .map((p) => p.accuracyMetres ?? 5.0)
            .reduce((a, b) => a + b) /
        points.length;

    return [
      BoundaryPoint(
        id: 'rect-0',
        latitude: maxLat,
        longitude: minLng,
        accuracyMetres: avgAcc,
        capturedAt: now,
        index: 0,
      ),
      BoundaryPoint(
        id: 'rect-1',
        latitude: maxLat,
        longitude: maxLng,
        accuracyMetres: avgAcc,
        capturedAt: now,
        index: 1,
      ),
      BoundaryPoint(
        id: 'rect-2',
        latitude: minLat,
        longitude: maxLng,
        accuracyMetres: avgAcc,
        capturedAt: now,
        index: 2,
      ),
      BoundaryPoint(
        id: 'rect-3',
        latitude: minLat,
        longitude: minLng,
        accuracyMetres: avgAcc,
        capturedAt: now,
        index: 3,
      ),
    ];
  }

  /// Aspect-ratio-preserving projection of [points] onto a [canvasWidth] ×
  /// [canvasHeight] canvas, centered cleanly with [paddingFraction] margin.
  ///
  /// Unlike [normaliseToCanvas], this uses a uniform scale factor so real room
  /// proportions are preserved instead of distorting narrow rooms into squares.
  List<(double x, double y)> normaliseAspectPreserving({
    required List<BoundaryPoint> points,
    required double canvasWidth,
    required double canvasHeight,
    double paddingFraction = 0.16,
  }) {
    if (points.isEmpty) return [];
    if (points.length == 1) return [(canvasWidth / 2, canvasHeight / 2)];

    final lats = points.map((p) => p.latitude);
    final lngs = points.map((p) => p.longitude);
    final minLat = lats.reduce(math.min);
    final maxLat = lats.reduce(math.max);
    final minLng = lngs.reduce(math.min);
    final maxLng = lngs.reduce(math.max);

    final midLatRad = _toRadians((minLat + maxLat) / 2);
    final cosLat = math.cos(midLatRad).abs().clamp(0.1, 1.0);

    final spanX = (maxLng - minLng) * cosLat;
    final spanY = maxLat - minLat;

    final padW = canvasWidth * paddingFraction;
    final padH = canvasHeight * paddingFraction;
    final drawW = canvasWidth - 2 * padW;
    final drawH = canvasHeight - 2 * padH;

    if (spanX == 0 && spanY == 0) {
      return List.filled(points.length, (canvasWidth / 2, canvasHeight / 2));
    }

    // Clamp extreme aspect ratios (> 4:1) caused by indoor GPS drift so the
    // polygon remains legible and clearly connected on screen.
    final maxSpan = math.max(spanX, spanY);
    final effSpanX = math.max(spanX, maxSpan * 0.25);
    final effSpanY = math.max(spanY, maxSpan * 0.25);

    final scale = math.min(drawW / effSpanX, drawH / effSpanY);
    final usedW = spanX * scale;
    final usedH = spanY * scale;
    final offsetX = (canvasWidth - usedW) / 2;
    final offsetY = (canvasHeight - usedH) / 2;

    return points.map((p) {
      final x = offsetX + ((p.longitude - minLng) * cosLat) * scale;
      final y = offsetY + (maxLat - p.latitude) * scale;
      return (x, y);
    }).toList();
  }

  /// Projects a single GPS point ([latitude], [longitude]) into the exact same
  /// aspect-ratio-preserving coordinate frame as [normaliseAspectPreserving]
  /// for [polygonPoints], so storage markers align 1:1 with the drawn room box.
  (double x, double y)? normalisePointAspectPreserving({
    required double latitude,
    required double longitude,
    required List<BoundaryPoint> polygonPoints,
    required double canvasWidth,
    required double canvasHeight,
    double paddingFraction = 0.16,
  }) {
    if (polygonPoints.isEmpty) return null;

    final lats = polygonPoints.map((p) => p.latitude);
    final lngs = polygonPoints.map((p) => p.longitude);
    final minLat = lats.reduce(math.min);
    final maxLat = lats.reduce(math.max);
    final minLng = lngs.reduce(math.min);
    final maxLng = lngs.reduce(math.max);

    final midLatRad = _toRadians((minLat + maxLat) / 2);
    final cosLat = math.cos(midLatRad).abs().clamp(0.1, 1.0);

    final spanX = (maxLng - minLng) * cosLat;
    final spanY = maxLat - minLat;

    final padW = canvasWidth * paddingFraction;
    final padH = canvasHeight * paddingFraction;
    final drawW = canvasWidth - 2 * padW;
    final drawH = canvasHeight - 2 * padH;

    if (spanX == 0 && spanY == 0) {
      return (canvasWidth / 2, canvasHeight / 2);
    }

    final maxSpan = math.max(spanX, spanY);
    final effSpanX = math.max(spanX, maxSpan * 0.25);
    final effSpanY = math.max(spanY, maxSpan * 0.25);

    final scale = math.min(drawW / effSpanX, drawH / effSpanY);
    final usedW = spanX * scale;
    final usedH = spanY * scale;
    final offsetX = (canvasWidth - usedW) / 2;
    final offsetY = (canvasHeight - usedH) / 2;

    final x = offsetX + ((longitude - minLng) * cosLat) * scale;
    final y = offsetY + (maxLat - latitude) * scale;
    return (x, y);
  }

  /// Exact inverse of [normalisePointAspectPreserving]: converts a 2D canvas
  /// tap/drag coordinate ([x], [y]) back into a real WGS-84 `(latitude, longitude)`
  /// coordinate relative to [polygonPoints].
  (double latitude, double longitude)? canvasToCoordinateAspectPreserving({
    required double x,
    required double y,
    required List<BoundaryPoint> polygonPoints,
    required double canvasWidth,
    required double canvasHeight,
    double paddingFraction = 0.16,
  }) {
    if (polygonPoints.isEmpty) return null;

    final lats = polygonPoints.map((p) => p.latitude);
    final lngs = polygonPoints.map((p) => p.longitude);
    final minLat = lats.reduce(math.min);
    final maxLat = lats.reduce(math.max);
    final minLng = lngs.reduce(math.min);
    final maxLng = lngs.reduce(math.max);

    final midLatRad = _toRadians((minLat + maxLat) / 2);
    final cosLat = math.cos(midLatRad).abs().clamp(0.1, 1.0);

    final spanX = (maxLng - minLng) * cosLat;
    final spanY = maxLat - minLat;

    final padW = canvasWidth * paddingFraction;
    final padH = canvasHeight * paddingFraction;
    final drawW = canvasWidth - 2 * padW;
    final drawH = canvasHeight - 2 * padH;

    if (spanX == 0 && spanY == 0) {
      return (minLat, minLng);
    }

    final maxSpan = math.max(spanX, spanY);
    final effSpanX = math.max(spanX, maxSpan * 0.25);
    final effSpanY = math.max(spanY, maxSpan * 0.25);

    final scale = math.min(drawW / effSpanX, drawH / effSpanY);
    final usedW = spanX * scale;
    final usedH = spanY * scale;
    final offsetX = (canvasWidth - usedW) / 2;
    final offsetY = (canvasHeight - usedH) / 2;

    final lng = minLng + ((x - offsetX) / scale) / cosLat;
    final lat = maxLat - ((y - offsetY) / scale);
    return (lat, lng);
  }

  /// Offsets a real GPS anchor ([anchorLat], [anchorLng]) by local metric
  /// displacements ([dxMetres] East, [dyMetres] North) with sub-decimetre
  /// precision for indoor room corner placement.
  (double latitude, double longitude) offsetCoordinateByMetres({
    required double anchorLat,
    required double anchorLng,
    required double dxMetres,
    required double dyMetres,
  }) {
    const metresPerDegLat = 111320.0;
    final cosLat = math.cos(_toRadians(anchorLat)).abs().clamp(0.1, 1.0);
    final dLat = dyMetres / metresPerDegLat;
    final dLng = dxMetres / (metresPerDegLat * cosLat);
    return (anchorLat + dLat, anchorLng + dLng);
  }

  /// Converts a GPS point ([latitude], [longitude]) into local metric offsets
  /// `(dxMetres East, dyMetres North)` relative to ([anchorLat], [anchorLng]).
  (double dxMetres, double dyMetres) coordinateToLocalMetres({
    required double anchorLat,
    required double anchorLng,
    required double latitude,
    required double longitude,
  }) {
    const metresPerDegLat = 111320.0;
    final cosLat = math.cos(_toRadians(anchorLat)).abs().clamp(0.1, 1.0);
    final dy = (latitude - anchorLat) * metresPerDegLat;
    final dx = (longitude - anchorLng) * metresPerDegLat * cosLat;
    return (dx, dy);
  }

  /// Predicts the intended architectural room shape from noisy indoor GPS
  /// [rawPoints] and returns a clean, regularized polygon anchored to the
  /// exact captured GPS centroid.
  ///
  /// - Skewed/sliver 4-corner captures (or collapsed 3+ point GPS clusters with
  ///   acute angles < 45° or low rectangularity) are automatically regularized
  ///   into a crisp 90° **Rectangle** with realistic residential proportions.
  /// - 5–6 corner captures with a concave notch are regularized into an
  ///   orthogonal **L-Shape**.
  /// - Well-formed 3-corner triangles or clean user-drawn polygons are kept.
  ({String shapeLabel, List<BoundaryPoint> points}) predictRoomShape(
    List<BoundaryPoint> rawPoints,
  ) {
    if (rawPoints.length < 3) {
      return (shapeLabel: 'Capturing...', points: List.from(rawPoints));
    }

    final ordered = orderVerticesCounterClockwise(rawPoints);
    final (cLat, cLng) = polygonCentroid(ordered);

    // Project to local metric coordinates (metres) around centroid
    final local = ordered
        .map(
          (p) => coordinateToLocalMetres(
            anchorLat: cLat,
            anchorLng: cLng,
            latitude: p.latitude,
            longitude: p.longitude,
          ),
        )
        .toList();

    // Compute bounding box & PCA principal spans
    double minX = local.first.$1, maxX = local.first.$1;
    double minY = local.first.$2, maxY = local.first.$2;
    for (final (x, y) in local) {
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }
    final spanX = maxX - minX;
    final spanY = maxY - minY;
    final bboxArea = spanX * spanY;

    // Shoelace planar area in m²
    double polyArea = 0;
    for (var i = 0; i < local.length; i++) {
      final j = (i + 1) % local.length;
      polyArea += local[i].$1 * local[j].$2 - local[j].$1 * local[i].$2;
    }
    polyArea = polyArea.abs() / 2.0;

    // Check minimum interior angle to detect skewed kites / thin slivers
    double minAngleDeg = 180.0;
    int reflexCount = 0;
    for (var i = 0; i < local.length; i++) {
      final prev = local[(i - 1 + local.length) % local.length];
      final curr = local[i];
      final next = local[(i + 1) % local.length];
      final v1x = prev.$1 - curr.$1;
      final v1y = prev.$2 - curr.$2;
      final v2x = next.$1 - curr.$1;
      final v2y = next.$2 - curr.$2;
      final len1 = math.sqrt(v1x * v1x + v1y * v1y);
      final len2 = math.sqrt(v2x * v2x + v2y * v2y);
      if (len1 > 1e-6 && len2 > 1e-6) {
        final cosA = ((v1x * v2x + v1y * v2y) / (len1 * len2)).clamp(-1.0, 1.0);
        final angleDeg = math.acos(cosA) * 180.0 / math.pi;
        if (angleDeg < minAngleDeg) minAngleDeg = angleDeg;
        // Cross product sign for CCW polygon: negative => reflex (concave) corner
        final cross = v1x * v2y - v1y * v2x;
        if (cross > 0) reflexCount++;
      }
    }

    final rectangularity = bboxArea > 1e-3 ? (polyArea / bboxArea) : 0.0;
    final isSkewedOrCollapsed =
        minAngleDeg < 50.0 || rectangularity < 0.62 || bboxArea < 1.0;

    // Compute realistic room dimensions (width, height) from captured span
    double roomW = spanX;
    double roomH = spanY;
    final major = math.max(roomW, roomH).clamp(3.2, 20.0);
    // Clamp aspect ratio to a natural residential room (max 1.8:1 when GPS skewed)
    if (roomW < major * 0.55) roomW = major * 0.72;
    if (roomH < major * 0.55) roomH = major * 0.72;

    final now = DateTime.now();
    final avgAcc = ordered
            .map((p) => p.accuracyMetres ?? 2.0)
            .reduce((a, b) => a + b) /
        ordered.length;

    BoundaryPoint makePt(int idx, double dx, double dy) {
      final (lat, lng) = offsetCoordinateByMetres(
        anchorLat: cLat,
        anchorLng: cLng,
        dxMetres: dx,
        dyMetres: dy,
      );
      return BoundaryPoint(
        id: 'pred-$idx',
        latitude: lat,
        longitude: lng,
        accuracyMetres: avgAcc,
        capturedAt: now,
        index: idx,
      );
    }

    // 1. L-Shaped room prediction (5-6 corners with a concave notch)
    if (ordered.length >= 5 && ordered.length <= 6 && reflexCount >= 1) {
      final hw = roomW / 2;
      final hh = roomH / 2;
      return (
        shapeLabel: 'Predicted: L-Shaped Room',
        points: [
          makePt(0, -hw, hh),
          makePt(1, 0, hh),
          makePt(2, 0, 0),
          makePt(3, hw, 0),
          makePt(4, hw, -hh),
          makePt(5, -hw, -hh),
        ],
      );
    }

    // 2. Rectangular room prediction (4 corners, OR skewed/collapsed GPS points)
    if (ordered.length == 4 || isSkewedOrCollapsed) {
      final hw = roomW / 2;
      final hh = roomH / 2;
      return (
        shapeLabel: 'Predicted: Rectangular Room',
        points: [
          makePt(0, -hw, hh),
          makePt(1, hw, hh),
          makePt(2, hw, -hh),
          makePt(3, -hw, -hh),
        ],
      );
    }

    // 3. Clean well-formed triangle (3 corners, all angles >= 50°)
    if (ordered.length == 3) {
      return (shapeLabel: 'Predicted: Triangular Room', points: ordered);
    }

    // 4. Clean custom multi-corner polygon
    return (
      shapeLabel: 'Custom Polygon (${ordered.length} corners)',
      points: ordered,
    );
  }
}
