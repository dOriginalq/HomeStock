"""Generate publication-ready HomeStock research paper in DOCX, PDF, and Markdown
matching HOD's handwritten structure notes and the SpringerPlus reference paper format.
"""
import json
from pathlib import Path

from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml import OxmlElement, parse_xml
from docx.oxml.ns import nsdecls, qn
from docx.shared import Inches, Pt, RGBColor

from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_JUSTIFY, TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import inch
from reportlab.platypus import (
    Image as RLImage,
    KeepTogether,
    Paragraph,
    SimpleDocTemplate,
    Spacer,
    Table as RLTable,
    TableStyle,
)

ROOT = Path(__file__).resolve().parents[1]
DOC_DIR = ROOT / "documentation"
FIG_DIR = DOC_DIR / "figures"

TITLE = "HomeStock: A Spatial Residential Inventory Management and Micro-Location System"
AUTHORS = "Dr. M. Auxilia*, Harish S, Laljith V, and Vaagishwar M"
AFFILIATION = (
    "Department of Computer Science and Business Systems, "
    "Sri Manakula Vinayagar Engineering College (An Autonomous Institution), "
    "Madagadipet, Puducherry – 605107, India"
)

ABSTRACT_TEXT = (
    "Residential inventory management is a persistent everyday problem because households store "
    "hundreds of heterogeneous belongings across rooms, shelves, drawers, and boxes that are "
    "frequently reorganized. Existing household inventory applications record item locations as "
    "unstructured free text that silently becomes stale when a container is relocated, whereas "
    "automatic RFID and Bluetooth Low Energy (BLE) tracking systems impose prohibitive per-item "
    "hardware costs, room-level reader infrastructure, battery maintenance, and continuous indoor "
    "location surveillance. To overcome these drawbacks, this paper proposes HomeStock, a "
    "privacy-preserving Flutter mobile application that models a residence as a verifiable "
    "spatial hierarchy of Rooms, Storage Units, and Items. Each room boundary is captured on "
    "demand as an ordered GPS polygon, each storage unit is assigned a permanent QR identity "
    "(HS-ST-NNNNN), and every item inherits its physical location from its parent storage unit "
    "so relocating a container updates all contained items in O(1) operations while every item "
    "transfer appends an immutable movement audit record. Scanning a unit's QR label invokes "
    "single-shot GPS acquisition via geolocator and validates physical containment against the "
    "room polygon using an O(n) ray-casting point-in-polygon (PNPOLY) algorithm, issuing a "
    "non-blocking warning when indoor GPS drift exceeds room bounds. Experimental evaluation "
    "across 59 automated tests and a 500-item synthetic residence (10 rooms, 50 storage units) "
    "demonstrates mean latencies of 0.8 µs for 4-corner PNPOLY containment checks, 7.0 µs for "
    "QR encode/decode round-trips, 12.0 µs for atomic item moves, and 289.3 µs for 500-item "
    "hierarchical search. Statistical comparison against existing flat-catalogue systems via "
    "Student's t-test confirms a significant 95.8% mean reduction in container-relocation write "
    "operations (T = 3.107 > 2.306 at p < 0.05, 95% confidence)."
)

KEYWORDS = (
    "Household inventory; Spatial data model; Point-in-polygon (PNPOLY); QR code identity; "
    "Flutter; Cloud Firestore; Location privacy"
)

INTRO_P1 = (
    "Modern households accumulate hundreds of personal documents, electronics, tools, seasonal "
    "clothing, and kitchen supplies distributed across multiple rooms and nested storage "
    "containers. Keeping accurate track of where items are stored is difficult because physical "
    "storage layouts change continuously while human memory degrades rapidly. Existing approaches "
    "to object organization and localization fall into three distinct families: (i) catalogue-based "
    "spreadsheets and mobile inventory apps (such as Microsoft Excel, Notion, and Sortly) that "
    "rely on user-typed text descriptions; (ii) automatic radio-based tracking systems including "
    "commercial Bluetooth trackers (Apple AirTag, Tile, Samsung SmartTag), active RFID tags, and "
    "BLE/Wi-Fi indoor positioning prototypes; and (iii) enterprise Warehouse Management Systems "
    "(WMS) such as SAP Extended Warehouse Management."
)

INTRO_P2 = (
    "Each existing family exhibits critical drawbacks in an ordinary residential setting. Flat "
    "catalogues represent locations as unverified strings (e.g., 'Garage shelf'), causing silent "
    "record drift whenever a box is moved because every item inside must be edited individually; "
    "they also overwrite prior locations, erasing movement history. Conversely, RFID and BLE "
    "systems require attaching a battery-powered tag to every object and often installing beacons "
    "in every room, creating high recurring hardware cost and continuous indoor surveillance that "
    "violates household privacy. Enterprise WMS solutions prove that a structured parent-container "
    "hierarchy is the most reliable basis for retrieval, but assume fixed engineered aisles, "
    "dedicated scanners, and trained staff."
)

CONTRIBUTIONS = [
    "A three-level hierarchical spatial data model (Room -> Storage Unit -> Item) in which items "
    "inherit coordinates from their parent container, eliminating stale-record drift and reducing "
    "container-relocation updates from O(k) to O(1).",
    "A pure-Dart geometric verification engine (SpatialService) combining degenerate-polygon "
    "validation with Franklin's O(n) ray-casting point-in-polygon (PNPOLY) test and a soft-warning "
    "path tailored to noisy indoor smartphone GPS.",
    "A container-level permanent QR identity scheme (HS-ST-NNNNN) wired to live camera scanning "
    "(mobile_scanner), single-shot on-demand GPS capture (geolocator), printable QR label cards "
    "(QrPrintCard), multi-home switching, and a switchable Mock/Cloud Firestore backend with "
    "FirestoreSearchRepository and immutable movement audit logs.",
    "A comprehensive empirical and statistical evaluation comprising 59 automated tests, a "
    "500-item synthetic residence scaling study (10 rooms, 50 storage units), indoor GPS noise "
    "Monte Carlo sensitivity analysis, and Student's t-test comparison against existing systems.",
]

ORG_PARA = (
    "The rest of this paper is organized as follows. Section 2 reviews related works on RFID/BLE "
    "tracking, indoor localization, smartphone GPS accuracy, point-in-polygon geometry, QR "
    "inventory systems, warehouse storage, and location privacy, concluding with a comparative "
    "summary table. Section 3 presents the proposed HomeStock system architecture and hierarchical "
    "spatial data model. Section 4 details the proposed algorithms with formal pseudocode and "
    "complexity analysis. Section 5 reports the implementation, application screenshots, "
    "mathematical evaluation formulas, scaling benchmarks, indoor GPS sensitivity results, and "
    "statistical comparison between existing systems (ES) and the proposed system (PS). Section 6 "
    "concludes the paper and outlines future research directions."
)

RELATED_WORKS = [
    (
        "2.1 An Introduction to RFID Technology (Want, 2006) [1]",
        "Want surveys passive and active RFID architectures, explaining how passive tags harvest "
        "reader energy while active tags carry onboard batteries to extend range without line of sight.",
        "Drawback: Every tracked object requires an individual tag and every room requires reader "
        "infrastructure, making per-item household deployment financially and physically impractical.",
    ),
    (
        "2.2 Active RFID Attached Object Clustering for Finding Lost Objects (Tanbo et al., 2017) [2]",
        "Tanbo et al. apply Bluetooth-enabled active RFID tags to lost-object recovery and introduce "
        "the Number of Nearest Neighbour Candidates (NNNC) metric to evaluate proximity clustering.",
        "Drawback: Still requires a powered tag on every object, reports only relative proximity to "
        "other objects rather than room/shelf containment, and suffers from RSSI multipath distortion.",
    ),
    (
        "2.3 Location Fingerprinting with Bluetooth Low Energy Beacons (Faragher & Harle, 2015) [3]",
        "Faragher and Harle evaluate BLE beacon fingerprinting across 600 m² with 19 beacons, "
        "achieving < 2.6 m error (95th percentile) at 1 beacon per 30 m² versus < 8.5 m for Wi-Fi.",
        "Drawback: Requires dense beacon installation, calibration, and continuous power-draining "
        "scanning; even 2.6 m error can misclassify adjacent shelves or rooms.",
    ),
    (
        "2.4 A Survey of Indoor Localization Systems and Technologies (Zafari et al., 2019) [4]",
        "Zafari et al. systematically compare Wi-Fi, RFID, UWB, and BLE indoor localization systems "
        "across energy efficiency, cost, latency, scalability, and accuracy.",
        "Drawback: Demonstrates that every high-accuracy indoor localization system demands costly "
        "infrastructure or continuous sensing, offering no lightweight solution for ordinary homes.",
    ),
    (
        "2.5 Accuracy of iPhone Locations: Assisted GPS, Wi-Fi, and Cellular (Zandbergen, 2009) [5]",
        "Zandbergen benchmarks consumer smartphone positioning, measuring median outdoor errors of "
        "8 m for assisted GPS, 74 m for Wi-Fi positioning, and 600 m for cellular positioning.",
        "Drawback: Confirms that raw smartphone GPS cannot reliably identify a shelf or room "
        "indoors on its own, motivating HomeStock's soft-warning containment check.",
    ),
    (
        "2.6 The Point in Polygon Problem for Arbitrary Polygons (Hormann & Agathos, 2001) [6]",
        "Hormann and Agathos analyze even-odd ray-crossing and winding-number algorithms for "
        "arbitrary polygons, including explicit edge/vertex boundary handling.",
        "Drawback: Solves only the pure geometric primitive without addressing noisy real-world "
        "GPS coordinates or uncertain containment outcomes in mobile applications.",
    ),
    (
        "2.7 Mobile Based Inventory Management System with QR Code (Kar et al., 2022) [7]",
        "Kar et al. build a smartphone QR inventory application with two-step user authentication "
        "and employee activity logging for organizational shipments.",
        "Drawback: Tracks stock quantities and user actions for enterprise shipments but lacks any "
        "spatial room-boundary model or physical containment verification.",
    ),
    (
        "2.8 QR Code-Based Inventory Monitoring System (Noguerra, 2023) [8]",
        "Noguerra assigns unique QR codes containing SKU metadata to individual items for mobile "
        "stock-in/stock-out monitoring, scoring 4.5/5 on a subjective usability scale.",
        "Drawback: Per-item QR tagging does not scale to small, varied household items, lacks "
        "spatial containment verification, and omits objective latency or scaling benchmarks.",
    ),
    (
        "2.9 Research on Warehouse Operation: A Comprehensive Review (Gu et al., 2007) [9]",
        "Gu et al. review receiving, storage location assignment, order picking, and shipping in "
        "warehouses, proving that structured parent-bin locations underpin accurate retrieval.",
        "Drawback: Assumes engineered aisles, fixed bin numbering, dedicated scanning hardware, and "
        "trained personnel—conditions absent in residential homes.",
    ),
    (
        "2.10 A Survey of Computational Location Privacy (Krumm, 2009) [10]",
        "Krumm demonstrates that stored continuous GPS traces expose sensitive personal routines "
        "and home identities even when anonymized.",
        "Drawback: Highlights the severe privacy risk of continuous background tracking, which "
        "HomeStock mitigates through strictly on-demand, single-shot location capture.",
    ),
]

TABLE1_HEADERS = [
    "S.No", "Researchers / System", "Approach / Model",
    "Structured Hierarchy", "Containment Check", "No Per-Item HW",
    "On-Demand Privacy", "Movement Audit", "Primary Drawback"
]
TABLE1_ROWS = [
    ["1", "Want (2006) [1]", "Passive/Active RFID", "No", "No", "No", "No", "No", "Per-item tags & room readers"],
    ["2", "Tanbo et al. (2017) [2]", "Active RFID + BLE Clustering", "No", "No", "No", "No", "No", "Battery tags; noisy RSSI"],
    ["3", "Faragher & Harle (2015) [3]", "BLE Beacon Fingerprinting", "No", "Implicit", "No", "No", "No", "Dense beacons; 2.6m error"],
    ["4", "Zafari et al. (2019) [4]", "UWB/Wi-Fi/BLE IPS Survey", "No", "Implicit", "No", "No", "No", "High infrastructure/energy cost"],
    ["5", "Kar et al. (2022) [7]", "Mobile QR Inventory", "No", "No", "Partial", "Yes", "Activity log", "No room/spatial containment"],
    ["6", "Noguerra (2023) [8]", "Per-Item QR Monitoring", "No", "No", "No", "Yes", "Stock in/out", "Per-item labels; no geometry"],
    ["7", "Gu et al. (2007) [9]", "Enterprise WMS Bins", "Yes", "Aisle/Bin", "Yes", "N/A", "Yes", "Requires engineered warehouse"],
    ["8", "Flat Catalogues (Sortly/Excel)", "Free-Text Folders", "Text only", "No", "Yes", "Yes", "No", "O(k) stale records on box move"],
    ["9", "Our Work (HomeStock)", "Spatial Polygon + Unit QR", "Yes (3-Tier)", "Yes (PNPOLY)", "Yes (Unit QR)", "Yes (0 bg)", "Yes (Immutable)", "Manual moves outside app unseen"],
]

ALG1_CODE = """Algorithm 1: ValidateBoundaryAndContainment(B, p_lat, p_lng)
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
18:     return OUTSIDE_WARNING  // Non-blocking warning due to indoor GPS drift"""

ALG2_CODE = """Algorithm 2: ScanQrAndRegisterStoragePosition(rawPayload, homeId)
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
14: return Success(unit)"""

ALG3_CODE = """Algorithm 3: AtomicHierarchicalItemMove(homeId, itemId, fromStId, toStId, note)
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
12: return Success(updatedItem)"""

REFERENCES = [
    "[1] R. Want, \"An introduction to RFID technology,\" IEEE Pervasive Computing, vol. 5, no. 1, pp. 25–33, 2006, doi: 10.1109/MPRV.2006.2.",
    "[2] M. Tanbo, R. Nojiri, Y. Kawakita, and H. Ichikawa, \"Active RFID attached object clustering method with new evaluation criterion for finding lost objects,\" Mobile Information Systems, vol. 2017, 3637814, 2017, doi: 10.1155/2017/3637814.",
    "[3] R. Faragher and R. Harle, \"Location fingerprinting with Bluetooth Low Energy beacons,\" IEEE Journal on Selected Areas in Communications, vol. 33, no. 11, pp. 2418–2428, 2015, doi: 10.1109/JSAC.2015.2430281.",
    "[4] F. Zafari, A. Gkelias, and K. K. Leung, \"A survey of indoor localization systems and technologies,\" IEEE Communications Surveys & Tutorials, vol. 21, no. 3, pp. 2568–2599, 2019, doi: 10.1109/COMST.2019.2911558.",
    "[5] P. A. Zandbergen, \"Accuracy of iPhone locations: A comparison of assisted GPS, WiFi and cellular positioning,\" Transactions in GIS, vol. 13, no. s1, pp. 5–25, 2009, doi: 10.1111/j.1467-9671.2009.01152.x.",
    "[6] K. Hormann and A. Agathos, \"The point in polygon problem for arbitrary polygons,\" Computational Geometry, vol. 20, no. 3, pp. 131–144, 2001, doi: 10.1016/S0925-7721(01)00012-8.",
    "[7] S. Kar, S. Bhimrajka, A. Kumar, and S. Mukherjee, \"Mobile based inventory management system with QR code,\" in Proc. IEEE Int. Conf. Electronics, Computing and Communication Technologies (CONECCT), 2022, pp. 1–6, doi: 10.1109/CONECCT55679.2022.9865739.",
    "[8] C. P. Noguerra Jr., \"Design and evaluation of an innovative mobile solution: QR code-based inventory monitoring system,\" Int. J. of Advanced Engineering and Management Research, vol. 8, no. 3, pp. 231–242, 2023, doi: 10.51505/ijaemr.2023.8317.",
    "[9] J. Gu, M. Goetschalckx, and L. F. McGinnis, \"Research on warehouse operation: A comprehensive review,\" European Journal of Operational Research, vol. 177, no. 1, pp. 1–21, 2007, doi: 10.1016/j.ejor.2006.02.025.",
    "[10] J. Krumm, \"A survey of computational location privacy,\" Personal and Ubiquitous Computing, vol. 13, no. 6, pp. 391–399, 2009, doi: 10.1007/s00779-008-0212-5.",
    "[11] W. R. Franklin, \"PNPOLY – Point inclusion in polygon test.\" [Online]. Available: https://wrfranklin.org/Research/Short_Notes/pnpoly.html",
    "[12] H. Butler, M. Daly, A. Doyle, S. Gillies, S. Hagen, and T. Schaub, \"The GeoJSON format,\" IETF RFC 7946, Aug. 2016, doi: 10.17487/RFC7946.",
    "[13] ISO/IEC 18004:2024, Information technology — Automatic identification and data capture techniques — QR code bar code symbology specification, International Organization for Standardization, 2024.",
    "[14] Google, \"Flutter documentation.\" [Online]. Available: https://docs.flutter.dev",
    "[15] Google, \"Cloud Firestore documentation.\" [Online]. Available: https://firebase.google.com/docs/firestore",
]


def set_cell_shading(cell, fill_hex):
    shading = parse_xml(f'<w:shd {nsdecls("w")} w:fill="{fill_hex}"/>')
    cell._tc.get_or_add_tcPr().append(shading)


def add_styled_table_docx(doc, headers, rows, caption):
    p_cap = doc.add_paragraph()
    p_cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p_cap.paragraph_format.space_before = Pt(8)
    p_cap.paragraph_format.space_after = Pt(4)
    r = p_cap.add_run(caption)
    r.bold = True
    r.font.size = Pt(9.5)
    r.font.name = "Times New Roman"

    tbl = doc.add_table(rows=1 + len(rows), cols=len(headers))
    tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
    tbl.style = "Table Grid"

    for c_idx, h in enumerate(headers):
        cell = tbl.rows[0].cells[c_idx]
        set_cell_shading(cell, "1A2352")
        p = cell.paragraphs[0]
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        run = p.add_run(h)
        run.bold = True
        run.font.size = Pt(8.5)
        run.font.name = "Times New Roman"
        run.font.color.rgb = RGBColor(0xFF, 0xFF, 0xFF)

    for r_idx, row in enumerate(rows):
        is_last_ours = ("Our Work" in str(row[1]) if len(row) > 1 else False) or ("HomeStock" in str(row[0]))
        bg = "E8F5E9" if is_last_ours else ("F7F9FC" if r_idx % 2 == 1 else "FFFFFF")
        for c_idx, val in enumerate(row):
            cell = tbl.rows[r_idx + 1].cells[c_idx]
            set_cell_shading(cell, bg)
            p = cell.paragraphs[0]
            p.alignment = WD_ALIGN_PARAGRAPH.LEFT if c_idx in (1, 2, len(row) - 1) else WD_ALIGN_PARAGRAPH.CENTER
            run = p.add_run(str(val))
            run.bold = is_last_ours
            run.font.size = Pt(8.2)
            run.font.name = "Times New Roman"

    doc.add_paragraph().paragraph_format.space_after = Pt(2)


def add_code_box_docx(doc, code_text):
    tbl = doc.add_table(rows=1, cols=1)
    tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
    tbl.style = "Table Grid"
    cell = tbl.rows[0].cells[0]
    set_cell_shading(cell, "F4F6FA")
    p = cell.paragraphs[0]
    p.paragraph_format.space_before = Pt(4)
    p.paragraph_format.space_after = Pt(4)
    run = p.add_run(code_text)
    run.font.name = "Consolas"
    run.font.size = Pt(8.2)
    doc.add_paragraph().paragraph_format.space_after = Pt(2)


def add_figure_docx(doc, img_name, width_in, caption):
    p_img = doc.add_paragraph()
    p_img.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p_img.paragraph_format.space_before = Pt(6)
    p_img.paragraph_format.space_after = Pt(2)
    p_img.add_run().add_picture(str(FIG_DIR / img_name), width=Inches(width_in))

    p_cap = doc.add_paragraph()
    p_cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p_cap.paragraph_format.space_after = Pt(8)
    r = p_cap.add_run(caption)
    r.italic = True
    r.font.size = Pt(9.0)
    r.font.name = "Times New Roman"


def build_docx():
    doc = Document()
    for s in doc.sections:
        s.top_margin = Inches(0.8)
        s.bottom_margin = Inches(0.8)
        s.left_margin = Inches(0.85)
        s.right_margin = Inches(0.85)

    style = doc.styles["Normal"]
    style.font.name = "Times New Roman"
    style.font.size = Pt(10.5)

    def add_heading(text, level=1):
        p = doc.add_paragraph()
        p.paragraph_format.space_before = Pt(10 if level == 1 else 7)
        p.paragraph_format.space_after = Pt(4)
        r = p.add_run(text)
        r.bold = True
        r.font.name = "Times New Roman"
        r.font.size = Pt(12 if level == 1 else 10.5)
        r.font.color.rgb = RGBColor(0x1A, 0x23, 0x52)
        return p

    def add_body(text, bold_prefix=None):
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
        p.paragraph_format.space_after = Pt(5)
        if bold_prefix:
            rb = p.add_run(bold_prefix)
            rb.bold = True
            rb.font.name = "Times New Roman"
            rb.font.size = Pt(10.5)
        r = p.add_run(text)
        r.font.name = "Times New Roman"
        r.font.size = Pt(10.5)
        return p

    # Title Block
    pt = doc.add_paragraph()
    pt.alignment = WD_ALIGN_PARAGRAPH.CENTER
    rt = pt.add_run(TITLE)
    rt.bold = True
    rt.font.size = Pt(15)
    rt.font.name = "Times New Roman"
    rt.font.color.rgb = RGBColor(0x1A, 0x23, 0x52)

    pa = doc.add_paragraph()
    pa.alignment = WD_ALIGN_PARAGRAPH.CENTER
    ra = pa.add_run(AUTHORS + "\n")
    ra.bold = True
    ra.font.size = Pt(10.5)
    ra.font.name = "Times New Roman"
    raff = pa.add_run(AFFILIATION)
    raff.italic = True
    raff.font.size = Pt(9.5)
    raff.font.name = "Times New Roman"

    # Abstract & Keywords
    add_heading("Abstract", 1)
    add_body(ABSTRACT_TEXT)
    add_body(KEYWORDS, bold_prefix="Keywords: ")

    # 1. Introduction
    add_heading("1. Introduction", 1)
    add_body(INTRO_P1)
    add_body(INTRO_P2)
    add_body("The main contributions of this paper are summarized as follows:")
    for c in CONTRIBUTIONS:
        p = doc.add_paragraph(style="List Bullet")
        p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
        r = p.add_run(c)
        r.font.name = "Times New Roman"
        r.font.size = Pt(10.0)
    add_body(ORG_PARA)

    # 2. Related Works
    add_heading("2. Related Works", 1)
    for title_rw, desc, drawback in RELATED_WORKS:
        add_heading(title_rw, 2)
        add_body(desc + " " + drawback)
    add_styled_table_docx(
        doc, TABLE1_HEADERS, TABLE1_ROWS,
        "Table 1. Comparison of existing work with the proposed HomeStock system."
    )

    # 3. Proposed Architecture
    add_heading("3. Proposed Architecture", 1)
    add_body(
        "HomeStock is engineered as a three-layer Flutter/Dart mobile architecture that strictly "
        "isolates pure geometric and identity logic from UI widgets, smartphone hardware sensors, "
        "and cloud persistence. Figure 1 illustrates the three-tier hierarchical spatial data model "
        "(Room -> Storage Unit -> Item), while Figure 2 depicts the complete Phase II wired system "
        "architecture."
    )
    add_figure_docx(doc, "fig_hierarchy.png", 4.6, "Figure 1. Hierarchical spatial data model of HomeStock.")
    add_figure_docx(doc, "fig_architecture_phase2.png", 6.2, "Figure 2. Proposed HomeStock three-layer system architecture (Phase II wired).")
    add_body(
        "The Presentation Layer implements Material 3 screens with go_router navigation and Riverpod "
        "state management, including the interactive room map dashboard, corner-by-corner GPS "
        "boundary capture, live camera QR scanner (mobile_scanner), printable label preview "
        "(QrPrintCard), hierarchical item search, movement history audit viewer, authentication "
        "screens, and a multi-home & backend-switch settings panel. The pure-Dart Domain Layer "
        "houses SpatialService (boundary validation, PNPOLY ray casting, Haversine distance, "
        "polygon area/perimeter/centroid, and screen-canvas projection), QrIdentity (HS-ST-NNNNN "
        "generation and versioned JSON payload validation), and sealed Result<T> repository "
        "contracts. The Data and Hardware Adapter Layer switches transparently between the offline "
        "in-memory MockDatabase and live Cloud Firestore repositories (including "
        "FirestoreSearchRepository and transactional item moves) via useFirebaseBackendProvider, "
        "while NativeLocationService acquires single-shot GPS coordinates on demand via geolocator."
    )

    # 4. Proposed Algorithms
    add_heading("4. Proposed Algorithms", 1)
    add_heading("4.1 Room Boundary Validation and PNPOLY Containment Check", 2)
    add_body(
        "When a user scans a storage unit's QR label, HomeStock validates that the captured room "
        "polygon is non-degenerate (at least 3 non-collinear vertices) and then tests whether the "
        "phone's GPS coordinate lies inside the room polygon using Franklin's even-odd ray-casting "
        "algorithm (Algorithm 1, visualized in Figure 3). Casting a horizontal ray eastward from "
        "(p_lng, p_lat), each polygon edge (i, j) whose latitude range straddles p_lat is tested for "
        "intersection at x_int = (x_j - x_i)(p_lat - y_i)/(y_j - y_i) + x_i. Toggling a Boolean "
        "parity flag yields O(n) time complexity and O(1) auxiliary space. Because indoor GPS "
        "frequently exhibits 3–8 m drift, an outside result triggers a non-blocking warning while "
        "preserving the registered position for user review."
    )
    add_code_box_docx(doc, ALG1_CODE)
    add_figure_docx(doc, "fig_containment.png", 4.6, "Figure 3. Spatial boundary validation and PNPOLY containment workflow.")

    add_heading("4.2 QR Storage Identity Validation and Spatial Registration", 2)
    add_body(
        "Algorithm 2 enforces strict schema validation on scanned ISO/IEC 18004 QR payloads "
        "({'id': 'HS-ST-NNNNN', 'v': '1'}), resolves the container in the active household, reads "
        "single-shot GPS coordinates via geolocator (never in the background), runs Algorithm 1, "
        "and records the storage unit's physical position together with its reported GPS accuracy."
    )
    add_code_box_docx(doc, ALG2_CODE)

    add_heading("4.3 Atomic Hierarchical Item Movement and Immutable Audit Trail", 2)
    add_body(
        "Algorithm 3 executes every item relocation inside an atomic transaction: it verifies "
        "source and destination existence, updates the item's currentStorageId, atomically adjusts "
        "both storage units' item counts, and appends an immutable MovementRecord protected by "
        "Cloud Firestore security rules that deny subsequent updates or deletions."
    )
    add_code_box_docx(doc, ALG3_CODE)

    # 5. Implementation and Results
    add_heading("5. Implementation and Results", 1)
    add_heading("5.1 Implementation and Application Screenshots", 2)
    add_body(
        "HomeStock is implemented in Flutter 3.22+ / Dart 3.4+ with Riverpod, go_router, "
        "qr_flutter, mobile_scanner, geolocator, firebase_auth, and cloud_firestore. All 59 "
        "automated unit, widget, and end-to-end integration tests pass (25 SpatialService, 12 "
        "QrIdentity, 2 GeoJSON RFC 7946, 4 Authentication, 7 Repository, 8 Widget, and 1 "
        "Integration test). Figure 4 displays the interactive Room Map dashboard rendering a "
        "captured room polygon and registered storage units, and Figure 5 shows the hierarchical "
        "Search Inventory breadcrumb view and immutable Movement History screen."
    )
    add_figure_docx(doc, "fig_screen_home.png", 2.9, "Figure 4. HomeStock Room Map dashboard showing captured boundary polygon and storage units.")
    add_figure_docx(doc, "fig_screen_search_history.png", 5.6, "Figure 5. Hierarchical Search Inventory (left) and immutable Movement History audit log (right).")

    add_heading("5.2 Performance Evaluation Formulas", 2)
    add_body(
        "To evaluate latency stability, spatial distance, and statistical significance against "
        "existing systems, the following mathematical formulations are applied:"
    )
    formulas = [
        "1. Haversine Surface Distance:  d = 2R * atan2(sqrt(a), sqrt(1 - a)),  where a = sin²(Δφ/2) + cos(φ1)·cos(φ2)·sin²(Δλ/2),  R = 6,371,000 m.",
        "2. Mean Operation Latency:  x̄ = (1 / n) * Σ_{i=1}^{n} x_i",
        "3. Variance and Standard Deviation:  σ² = (1 / n) * Σ_{i=1}^{n} (x_i - x̄)²,    SD = sqrt(σ²)",
        "4. Coefficient of Variance:  CV = SD / x̄   (lower CV indicates higher runtime stability)",
        "5. Two-Sample Student's t-Test (ES vs. PS):  σ_d = sqrt(σ₁²/n₁ + σ₂²/n₂),    T = |x̄₁ - x̄₂| / σ_d,    df = n₁ + n₂ - 2",
    ]
    for f in formulas:
        p = doc.add_paragraph()
        p.paragraph_format.left_indent = Inches(0.25)
        p.paragraph_format.space_after = Pt(3)
        r = p.add_run(f)
        r.font.name = "Cambria Math"
        r.font.size = Pt(9.5)

    add_heading("5.3 Tabular Results, 500-Item Scaling, and GPS Sensitivity", 2)
    add_body(
        "Core domain operations were benchmarked in the Dart VM (Table 2, top), and scaling "
        "behavior was evaluated on a generated 500-item synthetic residence (10 rooms, 50 storage "
        "units, 500 items across 10 categories) over 10 repeated batches per scale point (Table 2, "
        "bottom, and Figure 6). Even at 500 items, hierarchical search averages 289.3 µs (0.29 ms), "
        "more than 55× faster than a single 16.6 ms display frame at 60 fps. Table 3 and Figure 7 "
        "quantify PNPOLY vertex scaling (4–32 corners) and indoor GPS noise sensitivity across "
        "5,000 Monte Carlo trials per error level on a 4 m × 5 m room, proving that at typical "
        "indoor GPS errors of 3–8 m, false-outside readings reach 50.4%–90.9%, mathematically "
        "validating HomeStock's non-blocking soft-warning design."
    )

    add_styled_table_docx(
        doc,
        ["Operation / Scale", "Repetitions", "Mean Latency (µs)", "SD (µs)", "CV", "Frame Budget (<16.6 ms)"],
        [
            ["Dart VM: PNPOLY Check (4 corners)", "10,000", "0.80", "—", "—", "0.005% (Pass)"],
            ["Dart VM: QR Encode & Decode", "5,000", "7.00", "—", "—", "0.042% (Pass)"],
            ["Dart VM: Hierarchical Search (12 items)", "1,000", "12.00", "—", "—", "0.072% (Pass)"],
            ["Dart VM: Atomic Move + Audit Record", "500", "12.00", "—", "—", "0.072% (Pass)"],
            ["Scaling Suite: Search (12 items)", "10 × 200", "5.40", "0.45", "0.083", "0.032% (Pass)"],
            ["Scaling Suite: Search (100 items)", "10 × 200", "60.86", "10.82", "0.178", "0.367% (Pass)"],
            ["Scaling Suite: Search (250 items)", "10 × 200", "147.89", "32.93", "0.223", "0.891% (Pass)"],
            ["Scaling Suite: Search (500 items)", "10 × 200", "289.31", "25.34", "0.088", "1.743% (Pass)"],
        ],
        "Table 2. Core domain latency and 500-item synthetic residence scaling benchmark results."
    )

    add_styled_table_docx(
        doc,
        ["Polygon Vertices (n)", "PNPOLY Mean (µs)", "PNPOLY SD (µs)", "GPS Error σ (m)", "Inside Pass Rate (%)", "Soft Warning Rate (%)"],
        [
            ["4 (Rectangle)", "0.635", "0.234", "0.5 m", "100.00%", "0.00%"],
            ["8 (L-Room+)", "1.027", "0.241", "1.0 m", "99.26%", "0.74%"],
            ["16 (Complex)", "2.130", "0.645", "2.0 m", "78.12%", "21.88%"],
            ["32 (High-Res)", "3.206", "0.784", "3.0 m", "49.58%", "50.42%"],
            ["—", "—", "—", "5.0 m", "22.94%", "77.06%"],
            ["—", "—", "—", "8.0 m", "9.06%", "90.94%"],
        ],
        "Table 3. PNPOLY vertex complexity scaling (left) and indoor GPS noise sensitivity on a 4 m × 5 m room (right)."
    )

    add_figure_docx(doc, "fig_scaling.png", 6.2, "Figure 6. (a) Hierarchical search latency scaling (12–500 items); (b) PNPOLY latency across 4–32 polygon vertices.")
    add_figure_docx(doc, "fig_gps_sensitivity.png", 5.2, "Figure 7. Indoor GPS noise sensitivity curve (5,000 Monte Carlo trials per σ level).")

    add_heading("5.4 Existing System (ES) vs. Proposed System (PS) Comparison and t-Test", 2)
    add_body(
        "Table 4 compares database record-update effort when relocating a storage container holding "
        "k ∈ {5, 10, 20, 35, 50} items. In an Existing System (ES: flat catalogue), every item carries "
        "an independent location string, requiring k separate record updates (mean x̄₁ = 24.0, "
        "variance σ₁² = 274.0, SD₁ = 16.553, CV₁ = 0.6897). In the Proposed System (PS: HomeStock), "
        "items inherit location from their parent container, requiring exactly 1 container update "
        "regardless of k (mean x̄₂ = 1.0, σ₂² = 0.0, SD₂ = 0.0, CV₂ = 0.0)—an average write "
        "reduction of 95.8%. Computing Student's t-test yields σ_d = sqrt(274.0/5 + 0/5) = 7.403 "
        "and T_calc = |24.0 - 1.0| / 7.403 = 3.107. At df = 5 + 5 - 2 = 8 degrees of freedom and "
        "p = 0.05 (two-tailed), the tabulated critical value is T_tab = 2.306. Since T_calc (3.107) "
        "> T_tab (2.306), the improvement of HomeStock over existing flat catalogues is "
        "statistically significant at the 95% confidence level. Table 5 and Figure 8 summarize both "
        "the write-complexity and per-item hardware cost advantages."
    )

    add_styled_table_docx(
        doc,
        ["S.No", "Items in Container (k)", "Existing System (ES) Writes", "Proposed System (PS) Writes", "Write Reduction (%)"],
        [
            ["1", "5", "5", "1", "80.0%"],
            ["2", "10", "10", "1", "90.0%"],
            ["3", "20", "20", "1", "95.0%"],
            ["4", "35", "35", "1", "97.1%"],
            ["5", "50", "50", "1", "98.0%"],
            ["Mean (x̄)", "24.0", "24.0 (SD=16.55, CV=0.69)", "1.0 (SD=0.00, CV=0.00)", "95.8% (T=3.107 > 2.306)"],
        ],
        "Table 4. Quantitative ES vs. PS container-relocation update effort and Student's t-test summary."
    )

    add_styled_table_docx(
        doc,
        ["Evaluation Property", "ES: Flat Catalogue", "ES: RFID / BLE Trackers", "PS: HomeStock (Proposed)"],
        [
            ["Location Representation", "Unstructured free text", "Noisy radio coordinates", "3-tier Room > Unit > Item"],
            ["Container Move Complexity", "O(k) edits (stale risk)", "Automatic (if tagged)", "O(1) single container update"],
            ["Hardware Cost (500 items)", "$0", "$1,550–$12,500 + batteries", "~$2.50 (50 printed QR labels)"],
            ["Spatial Containment Check", "No", "Implicit (2–8 m error)", "Yes — PNPOLY O(n) + warning"],
            ["Continuous Background Sensing", "No", "Yes (privacy risk)", "No (on-demand single-shot)"],
            ["Immutable Movement History", "No", "System-dependent", "Yes (Firestore rules enforced)"],
        ],
        "Table 5. Overall feature comparison between Existing Systems (ES) and Proposed System (PS)."
    )

    add_figure_docx(doc, "fig_es_vs_ps.png", 6.2, "Figure 8. Existing System (ES) vs. Proposed System (PS): (a) container relocation record writes; (b) hardware deployment cost (log scale).")

    # 6. Conclusion
    add_heading("6. Conclusion and Future Work", 1)
    add_body(
        "This paper presented HomeStock, a spatial residential inventory management and "
        "micro-location system that bridges the gap between error-prone text catalogues and "
        "expensive, privacy-invasive radio tracking systems. By combining user-captured room "
        "polygons, permanent container-level QR identities (HS-ST-NNNNN), an O(n) ray-casting "
        "containment check with soft indoor-GPS warnings, live hardware adapters (geolocator and "
        "mobile_scanner), a switchable Mock/Cloud Firestore backend with FirestoreSearchRepository, "
        "multi-home support, printable QR label sheets, and immutable movement audit logs, HomeStock "
        "delivers verifiable household inventory management on an ordinary smartphone. All 59 "
        "automated tests pass, core operations execute in 0.8–12.0 µs, 500-item hierarchical search "
        "completes in 289.3 µs, and Student's t-test confirms a statistically significant 95.8% "
        "reduction in container-relocation update overhead (T = 3.107 > 2.306, p < 0.05). Future "
        "work will focus on longitudinal multi-device indoor GPS field trials across concrete and "
        "multi-story residences, sensor fusion with smartphone barometers for floor-level "
        "disambiguation, and collaborative multi-user household conflict resolution under intermittent "
        "connectivity."
    )

    # References
    add_heading("References", 1)
    for ref in REFERENCES:
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
        p.paragraph_format.left_indent = Inches(0.3)
        p.paragraph_format.first_line_indent = Inches(-0.3)
        p.paragraph_format.space_after = Pt(3)
        r = p.add_run(ref)
        r.font.name = "Times New Roman"
        r.font.size = Pt(9.2)

    out_docx = DOC_DIR / "HomeStock_Publication_Paper.docx"
    doc.save(str(out_docx))
    print(f"Saved {out_docx}")


def build_pdf():
    out_pdf = DOC_DIR / "HomeStock_Publication_Paper.pdf"
    doc = SimpleDocTemplate(
        str(out_pdf),
        pagesize=A4,
        leftMargin=0.72 * inch,
        rightMargin=0.72 * inch,
        topMargin=0.72 * inch,
        bottomMargin=0.72 * inch,
        title=TITLE,
        author=AUTHORS,
    )

    styles = getSampleStyleSheet()
    navy = colors.HexColor("#1A2352")
    light_bg = colors.HexColor("#F4F6FA")
    green_bg = colors.HexColor("#E8F5E9")

    s_title = ParagraphStyle("TitleP", parent=styles["Title"], fontName="Times-Bold", fontSize=15, leading=19, textColor=navy, alignment=TA_CENTER, spaceAfter=6)
    s_auth = ParagraphStyle("AuthP", parent=styles["Normal"], fontName="Times-Bold", fontSize=10, leading=13, alignment=TA_CENTER, spaceAfter=2)
    s_aff = ParagraphStyle("AffP", parent=styles["Normal"], fontName="Times-Italic", fontSize=8.8, leading=11.5, alignment=TA_CENTER, spaceAfter=10, textColor=colors.HexColor("#374151"))
    s_h1 = ParagraphStyle("H1P", parent=styles["Heading1"], fontName="Times-Bold", fontSize=12, leading=15, textColor=navy, spaceBefore=10, spaceAfter=4)
    s_h2 = ParagraphStyle("H2P", parent=styles["Heading2"], fontName="Times-Bold", fontSize=10.3, leading=13, textColor=navy, spaceBefore=7, spaceAfter=3)
    s_body = ParagraphStyle("BodyP", parent=styles["Normal"], fontName="Times-Roman", fontSize=9.8, leading=13.2, alignment=TA_JUSTIFY, spaceAfter=5)
    s_bullet = ParagraphStyle("BulletP", parent=s_body, leftIndent=16, firstLineIndent=-10, spaceAfter=3)
    s_cap = ParagraphStyle("CapP", parent=styles["Normal"], fontName="Times-Italic", fontSize=8.8, leading=11, alignment=TA_CENTER, spaceBefore=3, spaceAfter=8)
    s_tcap = ParagraphStyle("TCapP", parent=styles["Normal"], fontName="Times-Bold", fontSize=9.0, leading=11.5, alignment=TA_CENTER, spaceBefore=8, spaceAfter=4)
    s_code = ParagraphStyle("CodeP", parent=styles["Normal"], fontName="Courier", fontSize=7.8, leading=10.2, alignment=TA_LEFT)
    s_form = ParagraphStyle("FormP", parent=styles["Normal"], fontName="Times-Italic", fontSize=9.3, leading=12.5, leftIndent=18, spaceAfter=3)
    s_ref = ParagraphStyle("RefP", parent=styles["Normal"], fontName="Times-Roman", fontSize=8.6, leading=11.2, leftIndent=20, firstLineIndent=-20, alignment=TA_JUSTIFY, spaceAfter=2.5)
    s_cell = ParagraphStyle("CellP", parent=styles["Normal"], fontName="Times-Roman", fontSize=7.8, leading=9.8, alignment=TA_LEFT)
    s_cell_c = ParagraphStyle("CellCP", parent=s_cell, alignment=TA_CENTER)
    s_cell_h = ParagraphStyle("CellHP", parent=styles["Normal"], fontName="Times-Bold", fontSize=7.8, leading=9.8, alignment=TA_CENTER, textColor=colors.white)

    story = []
    story.append(Paragraph(TITLE, s_title))
    story.append(Paragraph(AUTHORS, s_auth))
    story.append(Paragraph(AFFILIATION, s_aff))

    story.append(Paragraph("Abstract", s_h1))
    story.append(Paragraph(ABSTRACT_TEXT, s_body))
    story.append(Paragraph(f"<b>Keywords:</b> {KEYWORDS}", s_body))

    story.append(Paragraph("1. Introduction", s_h1))
    story.append(Paragraph(INTRO_P1, s_body))
    story.append(Paragraph(INTRO_P2, s_body))
    story.append(Paragraph("The main contributions of this paper are summarized as follows:", s_body))
    for c in CONTRIBUTIONS:
        story.append(Paragraph(f"• {c}", s_bullet))
    story.append(Paragraph(ORG_PARA, s_body))

    story.append(Paragraph("2. Related Works", s_h1))
    for t_rw, desc, drawback in RELATED_WORKS:
        story.append(Paragraph(t_rw, s_h2))
        story.append(Paragraph(f"{desc} <b>{drawback}</b>", s_body))

    def add_rl_table(headers, rows, col_widths, caption):
        story.append(Paragraph(caption, s_tcap))
        tdata = [[Paragraph(h, s_cell_h) for h in headers]]
        tstyle = [
            ("BACKGROUND", (0, 0), (-1, 0), navy),
            ("GRID", (0, 0), (-1, -1), 0.5, colors.HexColor("#9CA3AF")),
            ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
            ("TOPPADDING", (0, 0), (-1, -1), 3.5),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 3.5),
            ("LEFTPADDING", (0, 0), (-1, -1), 4),
            ("RIGHTPADDING", (0, 0), (-1, -1), 4),
        ]
        for idx, row in enumerate(rows):
            is_ours = ("Our Work" in str(row[1]) if len(row) > 1 else False) or ("Mean" in str(row[0]))
            r_cells = []
            for c_i, val in enumerate(row):
                txt = f"<b>{val}</b>" if is_ours else str(val)
                st = s_cell if c_i in (1, 2, len(row) - 1) else s_cell_c
                r_cells.append(Paragraph(txt, st))
            tdata.append(r_cells)
            if is_ours:
                tstyle.append(("BACKGROUND", (0, idx + 1), (-1, idx + 1), green_bg))
            elif idx % 2 == 1:
                tstyle.append(("BACKGROUND", (0, idx + 1), (-1, idx + 1), light_bg))
        t = RLTable(tdata, colWidths=col_widths, repeatRows=1)
        t.setStyle(TableStyle(tstyle))
        story.append(t)
        story.append(Spacer(1, 6))

    def add_rl_code(code_text):
        escaped = code_text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\n", "<br/>").replace("  ", "&nbsp;&nbsp;")
        t = RLTable([[Paragraph(escaped, s_code)]], colWidths=[6.8 * inch])
        t.setStyle(TableStyle([
            ("BACKGROUND", (0, 0), (-1, -1), light_bg),
            ("BOX", (0, 0), (-1, -1), 0.8, navy),
            ("TOPPADDING", (0, 0), (-1, -1), 6),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 6),
            ("LEFTPADDING", (0, 0), (-1, -1), 8),
            ("RIGHTPADDING", (0, 0), (-1, -1), 8),
        ]))
        story.append(KeepTogether([t, Spacer(1, 6)]))

    def add_rl_fig(img_name, width_in, caption):
        from PIL import Image as PILImage
        p = FIG_DIR / img_name
        with PILImage.open(p) as im:
            iw, ih = im.size
        h_in = width_in * (ih / iw)
        if h_in > 5.2:
            scale = 5.2 / h_in
            width_in *= scale
            h_in = 5.2
        img = RLImage(str(p), width=width_in * inch, height=h_in * inch)
        story.append(KeepTogether([img, Paragraph(caption, s_cap)]))

    add_rl_table(
        TABLE1_HEADERS, TABLE1_ROWS,
        [0.36*inch, 1.05*inch, 0.95*inch, 0.62*inch, 0.65*inch, 0.62*inch, 0.62*inch, 0.63*inch, 1.30*inch],
        "Table 1. Comparison of existing work with the proposed HomeStock system."
    )

    story.append(Paragraph("3. Proposed Architecture", s_h1))
    story.append(Paragraph(
        "HomeStock is engineered as a three-layer Flutter/Dart mobile architecture that isolates "
        "pure geometric and identity logic from UI widgets, smartphone hardware sensors, and cloud "
        "persistence. Figure 1 illustrates the three-tier hierarchical spatial data model, and "
        "Figure 2 depicts the Phase II wired system architecture including real geolocator GPS, "
        "mobile_scanner camera scanning, FirestoreSearchRepository, multi-home switching, "
        "QrPrintCard label export, and the global Mock/Firestore backend switch.", s_body
    ))
    add_rl_fig("fig_hierarchy.png", 4.0, "Figure 1. Hierarchical spatial data model of HomeStock.")
    add_rl_fig("fig_architecture_phase2.png", 6.4, "Figure 2. Proposed HomeStock three-layer system architecture (Phase II wired).")

    story.append(Paragraph("4. Proposed Algorithms", s_h1))
    story.append(Paragraph("4.1 Room Boundary Validation and PNPOLY Containment Check", s_h2))
    story.append(Paragraph(
        "Algorithm 1 validates that the room boundary has at least three non-collinear vertices and "
        "executes Franklin's ray-casting point-in-polygon check in O(n) time and O(1) space. "
        "Points outside the polygon trigger a non-blocking warning rather than rejection to "
        "accommodate indoor GPS noise (Figure 3).", s_body
    ))
    add_rl_code(ALG1_CODE)
    add_rl_fig("fig_containment.png", 4.0, "Figure 3. Spatial boundary validation and PNPOLY containment workflow.")

    story.append(Paragraph("4.2 QR Storage Identity Validation and Spatial Registration", s_h2))
    story.append(Paragraph(
        "Algorithm 2 parses and validates the HS-ST-NNNNN JSON payload, resolves the storage unit, "
        "captures single-shot GPS coordinates via geolocator, verifies room containment, and "
        "registers the storage position.", s_body
    ))
    add_rl_code(ALG2_CODE)

    story.append(Paragraph("4.3 Atomic Hierarchical Item Movement and Immutable Audit Trail", s_h2))
    story.append(Paragraph(
        "Algorithm 3 relocates an item atomically, updating source and destination counts and "
        "appending an immutable MovementRecord enforced by Firestore security rules.", s_body
    ))
    add_rl_code(ALG3_CODE)

    story.append(Paragraph("5. Implementation and Results", s_h1))
    story.append(Paragraph("5.1 Implementation and Application Screenshots", s_h2))
    story.append(Paragraph(
        "All 59 automated unit, widget, and integration tests pass. Figure 4 shows the interactive "
        "Room Map dashboard, and Figure 5 displays the hierarchical Search Inventory and immutable "
        "Movement History screens.", s_body
    ))
    add_rl_fig("fig_screen_home.png", 2.7, "Figure 4. HomeStock Room Map dashboard showing captured boundary polygon and storage units.")
    add_rl_fig("fig_screen_search_history.png", 5.8, "Figure 5. Hierarchical Search Inventory (left) and immutable Movement History audit log (right).")

    story.append(Paragraph("5.2 Performance Evaluation Formulas", s_h2))
    for f in [
        "1. Haversine Surface Distance: d = 2R · atan2(√a, √(1 − a)), where a = sin²(Δφ/2) + cos(φ1)·cos(φ2)·sin²(Δλ/2), R = 6,371,000 m.",
        "2. Mean Operation Latency: x̄ = (1 / n) · Σ x_i",
        "3. Variance and Standard Deviation: σ² = (1 / n) · Σ (x_i − x̄)²,   SD = √σ²",
        "4. Coefficient of Variance: CV = SD / x̄",
        "5. Student's t-Test (ES vs. PS): σ_d = √(σ₁²/n₁ + σ₂²/n₂),   T = |x̄₁ − x̄₂| / σ_d,   df = n₁ + n₂ − 2",
    ]:
        story.append(Paragraph(f, s_form))

    story.append(Paragraph("5.3 Scaling Benchmarks and Indoor GPS Noise Sensitivity", s_h2))
    story.append(Paragraph(
        "Table 2 reports Dart VM micro-benchmarks alongside 10-run scaling benchmarks on the "
        "500-item synthetic residence (10 rooms, 50 storage units). Even at 500 items, hierarchical "
        "search completes in 289.31 µs (1.74% of a 16.6 ms frame). Table 3 and Figures 6–7 show "
        "linear O(n) PNPOLY vertex scaling and Monte Carlo indoor GPS noise sensitivity (5,000 "
        "trials per σ level).", s_body
    ))

    add_rl_table(
        ["Operation / Scale", "Repetitions", "Mean (µs)", "SD (µs)", "CV", "Frame Budget (<16.6 ms)"],
        [
            ["Dart VM: PNPOLY Check (4 corners)", "10,000", "0.80", "—", "—", "0.005% (Pass)"],
            ["Dart VM: QR Encode & Decode", "5,000", "7.00", "—", "—", "0.042% (Pass)"],
            ["Dart VM: Hierarchical Search (12 items)", "1,000", "12.00", "—", "—", "0.072% (Pass)"],
            ["Dart VM: Atomic Move + Audit Record", "500", "12.00", "—", "—", "0.072% (Pass)"],
            ["Scaling Suite: Search (12 items)", "10 × 200", "5.40", "0.45", "0.083", "0.032% (Pass)"],
            ["Scaling Suite: Search (100 items)", "10 × 200", "60.86", "10.82", "0.178", "0.367% (Pass)"],
            ["Scaling Suite: Search (250 items)", "10 × 200", "147.89", "32.93", "0.223", "0.891% (Pass)"],
            ["Scaling Suite: Search (500 items)", "10 × 200", "289.31", "25.34", "0.088", "1.743% (Pass)"],
        ],
        [2.2*inch, 0.85*inch, 0.85*inch, 0.75*inch, 0.75*inch, 1.4*inch],
        "Table 2. Core domain latency and 500-item synthetic residence scaling benchmark results."
    )
    add_rl_fig("fig_scaling.png", 6.4, "Figure 6. (a) Hierarchical search latency scaling (12–500 items); (b) PNPOLY latency across 4–32 polygon vertices.")
    add_rl_fig("fig_gps_sensitivity.png", 5.2, "Figure 7. Indoor GPS noise sensitivity curve (5,000 Monte Carlo trials per σ level).")

    story.append(Paragraph("5.4 Existing System (ES) vs. Proposed System (PS) Comparison and t-Test", s_h2))
    story.append(Paragraph(
        "Relocating a container of k ∈ {5, 10, 20, 35, 50} items requires k record writes in an "
        "existing flat catalogue (x̄₁ = 24.0, σ₁² = 274.0, SD₁ = 16.553, CV₁ = 0.6897) versus 1 "
        "container update in HomeStock (x̄₂ = 1.0, σ₂² = 0.0, SD₂ = 0.0, CV₂ = 0.0). Student's "
        "t-test yields σ_d = 7.403 and T_calc = 3.107 > T_tab(df=8, p=0.05) = 2.306, confirming a "
        "statistically significant 95.8% average write reduction at 95% confidence (Table 4, Table 5, "
        "and Figure 8).", s_body
    ))

    add_rl_table(
        ["S.No", "Items in Container (k)", "ES (Flat Catalogue) Writes", "PS (HomeStock) Writes", "Write Reduction (%)"],
        [
            ["1", "5", "5", "1", "80.0%"],
            ["2", "10", "10", "1", "90.0%"],
            ["3", "20", "20", "1", "95.0%"],
            ["4", "35", "35", "1", "97.1%"],
            ["5", "50", "50", "1", "98.0%"],
            ["Mean", "24.0", "24.0 (SD=16.55, CV=0.69)", "1.0 (SD=0.00, CV=0.00)", "95.8% (T=3.107 > 2.306)"],
        ],
        [0.6*inch, 1.25*inch, 1.7*inch, 1.65*inch, 1.6*inch],
        "Table 4. Quantitative ES vs. PS container-relocation update effort and Student's t-test summary."
    )

    add_rl_table(
        ["Evaluation Property", "ES: Flat Catalogue", "ES: RFID / BLE Trackers", "PS: HomeStock (Proposed)"],
        [
            ["Location Representation", "Unstructured free text", "Noisy radio coordinates", "3-tier Room > Unit > Item"],
            ["Container Move Complexity", "O(k) edits (stale risk)", "Automatic (if tagged)", "O(1) single container update"],
            ["Hardware Cost (500 items)", "$0", "$1,550–$12,500 + batteries", "~$2.50 (50 printed QR labels)"],
            ["Spatial Containment Check", "No", "Implicit (2–8 m error)", "Yes — PNPOLY O(n) + warning"],
            ["Continuous Background Sensing", "No", "Yes (privacy risk)", "No (on-demand single-shot)"],
            ["Immutable Movement History", "No", "System-dependent", "Yes (Firestore rules enforced)"],
        ],
        [1.55*inch, 1.55*inch, 1.75*inch, 1.95*inch],
        "Table 5. Feature comparison between Existing Systems (ES) and Proposed System (PS)."
    )

    add_rl_fig("fig_es_vs_ps.png", 6.4, "Figure 8. Existing System (ES) vs. Proposed System (PS): (a) container relocation record writes; (b) hardware deployment cost (log scale).")

    story.append(Paragraph("6. Conclusion and Future Work", s_h1))
    story.append(Paragraph(
        "HomeStock delivers structured, verifiable, and privacy-preserving household inventory "
        "management using only an ordinary smartphone and printed container QR labels. With real "
        "GPS (geolocator) and camera QR (mobile_scanner) adapters wired, Cloud Firestore search and "
        "atomic transactions implemented, multi-home and printable label support enabled, 59 passing "
        "automated tests, 289.3 µs search at 500 items, and a statistically significant 95.8% "
        "write reduction (T = 3.107 > 2.306, p < 0.05), HomeStock resolves the core drawbacks of "
        "both flat catalogues and per-item radio trackers. Future work will extend empirical "
        "validation to multi-story indoor GPS + barometer sensor fusion and multi-user conflict "
        "resolution.", s_body
    ))

    story.append(Paragraph("References", s_h1))
    for ref in REFERENCES:
        story.append(Paragraph(ref, s_ref))

    doc.build(story)
    print(f"Saved {out_pdf}")


def build_markdown():
    lines = [
        f"# {TITLE}\n",
        f"**{AUTHORS}**  ",
        f"*{AFFILIATION}*\n",
        "## Abstract\n",
        ABSTRACT_TEXT + "\n",
        f"**Keywords:** {KEYWORDS}\n",
        "## 1. Introduction\n",
        INTRO_P1 + "\n",
        INTRO_P2 + "\n",
        "The main contributions of this paper are summarized as follows:\n",
    ]
    for c in CONTRIBUTIONS:
        lines.append(f"- {c}")
    lines.append("\n" + ORG_PARA + "\n")
    lines.append("## 2. Related Works\n")
    for t_rw, desc, drawback in RELATED_WORKS:
        lines.append(f"### {t_rw}\n{desc} **{drawback}**\n")
    lines.append("### Table 1. Comparison of Existing Work with Proposed Work\n")
    lines.append("| " + " | ".join(TABLE1_HEADERS) + " |")
    lines.append("|" + "|".join(["---"] * len(TABLE1_HEADERS)) + "|")
    for row in TABLE1_ROWS:
        lines.append("| " + " | ".join(row) + " |")
    lines.extend([
        "\n## 3. Proposed Architecture\n",
        "![Hierarchical Spatial Data Model](figures/fig_hierarchy.png)\n",
        "![Proposed Architecture](figures/fig_architecture_phase2.png)\n",
        "## 4. Proposed Algorithms\n",
        "### Algorithm 1: Room Boundary Validation & PNPOLY Containment\n```text\n" + ALG1_CODE + "\n```\n",
        "![Spatial Containment Validation](figures/fig_containment.png)\n",
        "### Algorithm 2: QR Storage Identity Validation & Spatial Registration\n```text\n" + ALG2_CODE + "\n```\n",
        "### Algorithm 3: Atomic Hierarchical Item Movement\n```text\n" + ALG3_CODE + "\n```\n",
        "## 5. Implementation and Results\n",
        "![Room Map Dashboard](figures/fig_screen_home.png)\n",
        "![Search and Movement History](figures/fig_screen_search_history.png)\n",
        "![Scaling Benchmarks](figures/fig_scaling.png)\n",
        "![Indoor GPS Noise Sensitivity](figures/fig_gps_sensitivity.png)\n",
        "![ES vs PS Comparison](figures/fig_es_vs_ps.png)\n",
        "## 6. Conclusion and Future Work\n",
        "HomeStock achieves sub-millisecond spatial containment and 500-item search (289.3 µs) "
        "with a statistically significant 95.8% reduction in container-relocation database writes "
        "(Student's t-test: T = 3.107 > 2.306 at p < 0.05).\n",
        "## References\n",
    ])
    for ref in REFERENCES:
        lines.append(ref + "\n")
    out_md = DOC_DIR / "HomeStock_Publication_Paper.md"
    out_md.write_text("\n".join(lines), encoding="utf-8")
    print(f"Saved {out_md}")


if __name__ == "__main__":
    build_docx()
    build_pdf()
    build_markdown()
