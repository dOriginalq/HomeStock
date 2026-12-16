# HomeStock: A Spatial Residential Inventory Management and Micro-Location System

**Dr. M. Auxilia*, Harish S, Laljith V, and Vaagishwar M**  
*Department of Computer Science and Business Systems, Sri Manakula Vinayagar Engineering College (An Autonomous Institution), Madagadipet, Puducherry – 605107, India*

## Abstract

Residential inventory management is a persistent everyday problem because households store hundreds of heterogeneous belongings across rooms, shelves, drawers, and boxes that are frequently reorganized. Existing household inventory applications record item locations as unstructured free text that silently becomes stale when a container is relocated, whereas automatic RFID and Bluetooth Low Energy (BLE) tracking systems impose prohibitive per-item hardware costs, room-level reader infrastructure, battery maintenance, and continuous indoor location surveillance. To overcome these drawbacks, this paper proposes HomeStock, a privacy-preserving Flutter mobile application that models a residence as a verifiable spatial hierarchy of Rooms, Storage Units, and Items. Each room boundary is captured on demand as an ordered GPS polygon, each storage unit is assigned a permanent QR identity (HS-ST-NNNNN), and every item inherits its physical location from its parent storage unit so relocating a container updates all contained items in O(1) operations while every item transfer appends an immutable movement audit record. Scanning a unit's QR label invokes single-shot GPS acquisition via geolocator and validates physical containment against the room polygon using an O(n) ray-casting point-in-polygon (PNPOLY) algorithm, issuing a non-blocking warning when indoor GPS drift exceeds room bounds. Experimental evaluation across 59 automated tests and a 500-item synthetic residence (10 rooms, 50 storage units) demonstrates mean latencies of 0.8 µs for 4-corner PNPOLY containment checks, 7.0 µs for QR encode/decode round-trips, 12.0 µs for atomic item moves, and 289.3 µs for 500-item hierarchical search. Statistical comparison against existing flat-catalogue systems via Student's t-test confirms a significant 95.8% mean reduction in container-relocation write operations (T = 3.107 > 2.306 at p < 0.05, 95% confidence).

**Keywords:** Household inventory; Spatial data model; Point-in-polygon (PNPOLY); QR code identity; Flutter; Cloud Firestore; Location privacy

## 1. Introduction

Modern households accumulate hundreds of personal documents, electronics, tools, seasonal clothing, and kitchen supplies distributed across multiple rooms and nested storage containers. Keeping accurate track of where items are stored is difficult because physical storage layouts change continuously while human memory degrades rapidly. Existing approaches to object organization and localization fall into three distinct families: (i) catalogue-based spreadsheets and mobile inventory apps (such as Microsoft Excel, Notion, and Sortly) that rely on user-typed text descriptions; (ii) automatic radio-based tracking systems including commercial Bluetooth trackers (Apple AirTag, Tile, Samsung SmartTag), active RFID tags, and BLE/Wi-Fi indoor positioning prototypes; and (iii) enterprise Warehouse Management Systems (WMS) such as SAP Extended Warehouse Management.

Each existing family exhibits critical drawbacks in an ordinary residential setting. Flat catalogues represent locations as unverified strings (e.g., 'Garage shelf'), causing silent record drift whenever a box is moved because every item inside must be edited individually; they also overwrite prior locations, erasing movement history. Conversely, RFID and BLE systems require attaching a battery-powered tag to every object and often installing beacons in every room, creating high recurring hardware cost and continuous indoor surveillance that violates household privacy. Enterprise WMS solutions prove that a structured parent-container hierarchy is the most reliable basis for retrieval, but assume fixed engineered aisles, dedicated scanners, and trained staff.

The main contributions of this paper are summarized as follows:

- A three-level hierarchical spatial data model (Room -> Storage Unit -> Item) in which items inherit coordinates from their parent container, eliminating stale-record drift and reducing container-relocation updates from O(k) to O(1).
- A pure-Dart geometric verification engine (SpatialService) combining degenerate-polygon validation with Franklin's O(n) ray-casting point-in-polygon (PNPOLY) test and a soft-warning path tailored to noisy indoor smartphone GPS.
- A container-level permanent QR identity scheme (HS-ST-NNNNN) wired to live camera scanning (mobile_scanner), single-shot on-demand GPS capture (geolocator), printable QR label cards (QrPrintCard), multi-home switching, and a switchable Mock/Cloud Firestore backend with FirestoreSearchRepository and immutable movement audit logs.
- A comprehensive empirical and statistical evaluation comprising 59 automated tests, a 500-item synthetic residence scaling study (10 rooms, 50 storage units), indoor GPS noise Monte Carlo sensitivity analysis, and Student's t-test comparison against existing systems.

The rest of this paper is organized as follows. Section 2 reviews related works on RFID/BLE tracking, indoor localization, smartphone GPS accuracy, point-in-polygon geometry, QR inventory systems, warehouse storage, and location privacy, concluding with a comparative summary table. Section 3 presents the proposed HomeStock system architecture and hierarchical spatial data model. Section 4 details the proposed algorithms with formal pseudocode and complexity analysis. Section 5 reports the implementation, application screenshots, mathematical evaluation formulas, scaling benchmarks, indoor GPS sensitivity results, and statistical comparison between existing systems (ES) and the proposed system (PS). Section 6 concludes the paper and outlines future research directions.

## 2. Related Works

### 2.1 An Introduction to RFID Technology (Want, 2006) [1]
Want surveys passive and active RFID architectures, explaining how passive tags harvest reader energy while active tags carry onboard batteries to extend range without line of sight. **Drawback: Every tracked object requires an individual tag and every room requires reader infrastructure, making per-item household deployment financially and physically impractical.**

### 2.2 Active RFID Attached Object Clustering for Finding Lost Objects (Tanbo et al., 2017) [2]
Tanbo et al. apply Bluetooth-enabled active RFID tags to lost-object recovery and introduce the Number of Nearest Neighbour Candidates (NNNC) metric to evaluate proximity clustering. **Drawback: Still requires a powered tag on every object, reports only relative proximity to other objects rather than room/shelf containment, and suffers from RSSI multipath distortion.**

### 2.3 Location Fingerprinting with Bluetooth Low Energy Beacons (Faragher & Harle, 2015) [3]
Faragher and Harle evaluate BLE beacon fingerprinting across 600 m² with 19 beacons, achieving < 2.6 m error (95th percentile) at 1 beacon per 30 m² versus < 8.5 m for Wi-Fi. **Drawback: Requires dense beacon installation, calibration, and continuous power-draining scanning; even 2.6 m error can misclassify adjacent shelves or rooms.**

### 2.4 A Survey of Indoor Localization Systems and Technologies (Zafari et al., 2019) [4]
Zafari et al. systematically compare Wi-Fi, RFID, UWB, and BLE indoor localization systems across energy efficiency, cost, latency, scalability, and accuracy. **Drawback: Demonstrates that every high-accuracy indoor localization system demands costly infrastructure or continuous sensing, offering no lightweight solution for ordinary homes.**

### 2.5 Accuracy of iPhone Locations: Assisted GPS, Wi-Fi, and Cellular (Zandbergen, 2009) [5]
Zandbergen benchmarks consumer smartphone positioning, measuring median outdoor errors of 8 m for assisted GPS, 74 m for Wi-Fi positioning, and 600 m for cellular positioning. **Drawback: Confirms that raw smartphone GPS cannot reliably identify a shelf or room indoors on its own, motivating HomeStock's soft-warning containment check.**

### 2.6 The Point in Polygon Problem for Arbitrary Polygons (Hormann & Agathos, 2001) [6]
Hormann and Agathos analyze even-odd ray-crossing and winding-number algorithms for arbitrary polygons, including explicit edge/vertex boundary handling. **Drawback: Solves only the pure geometric primitive without addressing noisy real-world GPS coordinates or uncertain containment outcomes in mobile applications.**

### 2.7 Mobile Based Inventory Management System with QR Code (Kar et al., 2022) [7]
Kar et al. build a smartphone QR inventory application with two-step user authentication and employee activity logging for organizational shipments. **Drawback: Tracks stock quantities and user actions for enterprise shipments but lacks any spatial room-boundary model or physical containment verification.**

### 2.8 QR Code-Based Inventory Monitoring System (Noguerra, 2023) [8]
Noguerra assigns unique QR codes containing SKU metadata to individual items for mobile stock-in/stock-out monitoring, scoring 4.5/5 on a subjective usability scale. **Drawback: Per-item QR tagging does not scale to small, varied household items, lacks spatial containment verification, and omits objective latency or scaling benchmarks.**

### 2.9 Research on Warehouse Operation: A Comprehensive Review (Gu et al., 2007) [9]
Gu et al. review receiving, storage location assignment, order picking, and shipping in warehouses, proving that structured parent-bin locations underpin accurate retrieval. **Drawback: Assumes engineered aisles, fixed bin numbering, dedicated scanning hardware, and trained personnel—conditions absent in residential homes.**

### 2.10 A Survey of Computational Location Privacy (Krumm, 2009) [10]
Krumm demonstrates that stored continuous GPS traces expose sensitive personal routines and home identities even when anonymized. **Drawback: Highlights the severe privacy risk of continuous background tracking, which HomeStock mitigates through strictly on-demand, single-shot location capture.**

### Table 1. Comparison of Existing Work with Proposed Work

| S.No | Researchers / System | Approach / Model | Structured Hierarchy | Containment Check | No Per-Item HW | On-Demand Privacy | Movement Audit | Primary Drawback |
|---|---|---|---|---|---|---|---|---|
| 1 | Want (2006) [1] | Passive/Active RFID | No | No | No | No | No | Per-item tags & room readers |
| 2 | Tanbo et al. (2017) [2] | Active RFID + BLE Clustering | No | No | No | No | No | Battery tags; noisy RSSI |
| 3 | Faragher & Harle (2015) [3] | BLE Beacon Fingerprinting | No | Implicit | No | No | No | Dense beacons; 2.6m error |
| 4 | Zafari et al. (2019) [4] | UWB/Wi-Fi/BLE IPS Survey | No | Implicit | No | No | No | High infrastructure/energy cost |
| 5 | Kar et al. (2022) [7] | Mobile QR Inventory | No | No | Partial | Yes | Activity log | No room/spatial containment |
| 6 | Noguerra (2023) [8] | Per-Item QR Monitoring | No | No | No | Yes | Stock in/out | Per-item labels; no geometry |
| 7 | Gu et al. (2007) [9] | Enterprise WMS Bins | Yes | Aisle/Bin | Yes | N/A | Yes | Requires engineered warehouse |
| 8 | Flat Catalogues (Sortly/Excel) | Free-Text Folders | Text only | No | Yes | Yes | No | O(k) stale records on box move |
| 9 | Our Work (HomeStock) | Spatial Polygon + Unit QR | Yes (3-Tier) | Yes (PNPOLY) | Yes (Unit QR) | Yes (0 bg) | Yes (Immutable) | Manual moves outside app unseen |

## 3. Proposed Architecture

![Hierarchical Spatial Data Model](figures/fig_hierarchy.png)

![Proposed Architecture](figures/fig_architecture_phase2.png)

## 4. Proposed Algorithms

### Algorithm 1: Room Boundary Validation & PNPOLY Containment
```text
Algorithm 1: ValidateBoundaryAndContainment(B, p_lat, p_lng)
Input:  Room boundary polygon B = [(lat_0, lng_0), ..., (lat_{n-1}, lng_{n-1})],
        storage unit GPS point p = (p_lat, p_lng)
Output: ContainmentStatus in {INSIDE, OUTSIDE_WARNING, INVALID_POLYGON}

1:  if |B| < 3 then
2:      return INVALID_POLYGON  // InsufficientBoundaryPointsFailure
3:  if AllPointsIdentical(B) or AllPointsCollinear(B) then
4:      return INVALID_POLYGON  // InvalidPolygonFailure
5:  inside <- false
6:  j <- |B| - 1
7:  for i <- 0 to |B| - 1 do
8:      (x_i, y_i) <- (B[i].lng, B[i].lat)
9:      (x_j, y_j) <- (B[j].lng, B[j].lat)
10:     if ((y_i > p_lat) != (y_j > p_lat)) then
11:         x_int <- (x_j - x_i) * (p_lat - y_i) / (y_j - y_i) + x_i
12:         if p_lng < x_int then
13:             inside <- not inside
14:     j <- i
15: if inside == true then
16:     return INSIDE
17: else
18:     return OUTSIDE_WARNING  // Non-blocking warning due to indoor GPS drift
```

![Spatial Containment Validation](figures/fig_containment.png)

### Algorithm 2: QR Storage Identity Validation & Spatial Registration
```text
Algorithm 2: ScanQrAndRegisterStoragePosition(rawPayload, homeId)
Input:  Scanned QR JSON string rawPayload, active household homeId
Output: Result<StorageUnit> with updated physical coordinates

1:  json <- ParseJSON(rawPayload)
2:  if json is malformed or "id" not matching /^HS-ST-[0-9]{5}$/ then
3:      return Failure(InvalidQrPayloadFailure)
4:  unit <- StorageRepo.getStorageUnitByQrId(homeId, json["id"])
5:  if unit not found then
6:      return Failure(StorageNotFoundFailure)
7:  point <- LocationService.getCurrentLocation()  // Single-shot geolocator
8:  room <- RoomRepo.getRoom(homeId, unit.roomId)
9:  if room.boundary != null then
10:     status <- ValidateBoundaryAndContainment(room.boundary, point.lat, point.lng)
11:     if status == OUTSIDE_WARNING then
12:         DisplayWarning("Position outside room polygon; accuracy: +/-" + point.acc + "m")
13: StorageRepo.registerStoragePosition(homeId, unit.id, point)
14: return Success(unit)
```

### Algorithm 3: Atomic Hierarchical Item Movement
```text
Algorithm 3: AtomicHierarchicalItemMove(homeId, itemId, fromStId, toStId, note)
Input:  homeId, itemId, source storage fromStId, destination toStId, optional note
Output: Result<Item> and appended immutable MovementRecord

1:  Begin Atomic Transaction (Firestore.runTransaction / MockDB Lock)
2:  item <- FetchItem(homeId, itemId)
3:  dest <- FetchStorageUnit(homeId, toStId)
4:  if item == null or dest == null then
5:      Abort Transaction; return Failure(NotFoundFailure)
6:  now <- CurrentTimestamp()
7:  Update item: currentStorageId <- toStId, updatedAt <- now
8:  Decrement StorageUnit[fromStId].itemCount by item.quantity (clamped >= 0)
9:  Increment StorageUnit[toStId].itemCount by item.quantity
10: Append MovementRecord(itemId, fromStId, toStId, fromRoomId, toRoomId, note, now)
11: Commit Transaction  // Firestore rules forbid update/delete on movement_records
12: return Success(updatedItem)
```

## 5. Implementation and Results

![Room Map Dashboard](figures/fig_screen_home.png)

![Search and Movement History](figures/fig_screen_search_history.png)

![Scaling Benchmarks](figures/fig_scaling.png)

![Indoor GPS Noise Sensitivity](figures/fig_gps_sensitivity.png)

![ES vs PS Comparison](figures/fig_es_vs_ps.png)

## 6. Conclusion and Future Work

HomeStock achieves sub-millisecond spatial containment and 500-item search (289.3 µs) with a statistically significant 95.8% reduction in container-relocation database writes (Student's t-test: T = 3.107 > 2.306 at p < 0.05).

## References

[1] R. Want, "An introduction to RFID technology," IEEE Pervasive Computing, vol. 5, no. 1, pp. 25–33, 2006, doi: 10.1109/MPRV.2006.2.

[2] M. Tanbo, R. Nojiri, Y. Kawakita, and H. Ichikawa, "Active RFID attached object clustering method with new evaluation criterion for finding lost objects," Mobile Information Systems, vol. 2017, 3637814, 2017, doi: 10.1155/2017/3637814.

[3] R. Faragher and R. Harle, "Location fingerprinting with Bluetooth Low Energy beacons," IEEE Journal on Selected Areas in Communications, vol. 33, no. 11, pp. 2418–2428, 2015, doi: 10.1109/JSAC.2015.2430281.

[4] F. Zafari, A. Gkelias, and K. K. Leung, "A survey of indoor localization systems and technologies," IEEE Communications Surveys & Tutorials, vol. 21, no. 3, pp. 2568–2599, 2019, doi: 10.1109/COMST.2019.2911558.

[5] P. A. Zandbergen, "Accuracy of iPhone locations: A comparison of assisted GPS, WiFi and cellular positioning," Transactions in GIS, vol. 13, no. s1, pp. 5–25, 2009, doi: 10.1111/j.1467-9671.2009.01152.x.

[6] K. Hormann and A. Agathos, "The point in polygon problem for arbitrary polygons," Computational Geometry, vol. 20, no. 3, pp. 131–144, 2001, doi: 10.1016/S0925-7721(01)00012-8.

[7] S. Kar, S. Bhimrajka, A. Kumar, and S. Mukherjee, "Mobile based inventory management system with QR code," in Proc. IEEE Int. Conf. Electronics, Computing and Communication Technologies (CONECCT), 2022, pp. 1–6, doi: 10.1109/CONECCT55679.2022.9865739.

[8] C. P. Noguerra Jr., "Design and evaluation of an innovative mobile solution: QR code-based inventory monitoring system," Int. J. of Advanced Engineering and Management Research, vol. 8, no. 3, pp. 231–242, 2023, doi: 10.51505/ijaemr.2023.8317.

[9] J. Gu, M. Goetschalckx, and L. F. McGinnis, "Research on warehouse operation: A comprehensive review," European Journal of Operational Research, vol. 177, no. 1, pp. 1–21, 2007, doi: 10.1016/j.ejor.2006.02.025.

[10] J. Krumm, "A survey of computational location privacy," Personal and Ubiquitous Computing, vol. 13, no. 6, pp. 391–399, 2009, doi: 10.1007/s00779-008-0212-5.

[11] W. R. Franklin, "PNPOLY – Point inclusion in polygon test." [Online]. Available: https://wrfranklin.org/Research/Short_Notes/pnpoly.html

[12] H. Butler, M. Daly, A. Doyle, S. Gillies, S. Hagen, and T. Schaub, "The GeoJSON format," IETF RFC 7946, Aug. 2016, doi: 10.17487/RFC7946.

[13] ISO/IEC 18004:2024, Information technology — Automatic identification and data capture techniques — QR code bar code symbology specification, International Organization for Standardization, 2024.

[14] Google, "Flutter documentation." [Online]. Available: https://docs.flutter.dev

[15] Google, "Cloud Firestore documentation." [Online]. Available: https://firebase.google.com/docs/firestore
