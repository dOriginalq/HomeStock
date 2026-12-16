"""Generate HomeStock Literature Survey Paper matching the exact IEEE two-column
template provided by the user (PDF + DOCX), with no formulas, graphs, or code dumps.
"""
from pathlib import Path

from docx import Document
from docx.enum.section import WD_SECTION
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Inches, Pt

from reportlab.lib.enums import TA_CENTER, TA_JUSTIFY, TA_LEFT
from reportlab.lib.pagesizes import letter
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import inch
from reportlab.platypus import (
    BaseDocTemplate,
    Frame,
    FrameBreak,
    NextPageTemplate,
    PageTemplate,
    Paragraph,
    Spacer,
    Table,
    TableStyle,
)

ROOT = Path(__file__).resolve().parents[1]
DOC_DIR = ROOT / "documentation"
DOC_DIR.mkdir(parents=True, exist_ok=True)

PAPER_TITLE = (
    "Literature Survey on Spatial Residential Inventory\n"
    "Management and Micro-Location Systems"
)

AUTHORS = [
    (
        "Dr. M. Auxilia",
        [
            "Professor and Head",
            "Department of Computer Science and Business Systems",
            "Sri Manakula Vinayagar Engineering College",
            "Puducherry, India",
        ],
    ),
    (
        "Harish S",
        [
            "Department of Computer Science and Business Systems",
            "Sri Manakula Vinayagar Engineering College",
            "Puducherry, India",
        ],
    ),
    (
        "Laljith V",
        [
            "Department of Computer Science and Business Systems",
            "Sri Manakula Vinayagar Engineering College",
            "Puducherry, India",
        ],
    ),
    (
        "Vaagishwar M",
        [
            "Department of Computer Science and Business Systems",
            "Sri Manakula Vinayagar Engineering College",
            "Puducherry, India",
        ],
    ),
]

ABSTRACT_PARAGRAPHS = [
    (
        "Keeping track of everyday belongings in a household is an ongoing challenge because "
        "items are distributed across multiple rooms, shelves, drawers and storage boxes that "
        "are frequently reorganised. Conventional home inventory tools record item locations as "
        "free-text labels, which silently become inaccurate whenever a container is moved. "
        "Automatic item-finding systems avoid manual editing, but they require attaching a "
        "powered radio tag to every object and rely on continuous background sensing."
    ),
    (
        "Recent developments in mobile computing, smartphone positioning, Quick Response (QR) "
        "symbology and computational geometry have created opportunities for lightweight, "
        "verifiable household inventory systems. This literature survey reviews existing "
        "research related to catalogue-based inventory tools, radio frequency identification "
        "(RFID) tracking, Bluetooth Low Energy (BLE) indoor localisation, consumer smartphone "
        "GPS accuracy, point-in-polygon geometric containment, mobile QR inventory systems, "
        "structured warehouse storage and computational location privacy."
    ),
    (
        "The reviewed studies are compared based on their research focus, underlying techniques "
        "and limitations relevant to residential micro-location management. The survey "
        "identifies the need for a privacy-preserving mobile framework that models a home as a "
        "hierarchy of rooms, QR-identified storage units and items, verifies physical "
        "containment against user-captured room boundaries on demand and maintains an immutable "
        "movement history without per-item hardware."
    ),
]

INDEX_TERMS = (
    "Household inventory, spatial data model, micro-location, point-in-polygon, QR code "
    "identity, indoor localisation, RFID, Bluetooth Low Energy, location privacy, Flutter."
)

SECTIONS = [
    (
        "I. INTRODUCTION",
        [
            "Ordinary households accumulate hundreds of personal documents, tools, electronics, "
            "seasonal garments and kitchen items distributed across rooms, cupboards, shelves, "
            "drawers and boxes. Locating a specific item quickly depends on knowing not only "
            "which room holds it, but also which storage container inside that room currently "
            "contains it. Because household storage layouts change regularly, relying on human "
            "memory alone frequently leads to wasted search time and unnecessary duplicate "
            "purchases.",
            "In conventional residential practice, families either rely on informal notes and "
            "spreadsheets or use catalogue-style mobile applications. In these tools, each item "
            "is stored alongside a typed text description such as a folder name or shelf label. "
            "However, free-text locations have no physical verification and no structural "
            "inheritance. When a storage box is carried from one room to another, every item "
            "inside that box must be edited manually, and any overlooked record silently becomes "
            "stale.",
            "At the other extreme, commercial Bluetooth item trackers and research prototypes "
            "built on RFID readers or wireless beacons attempt to automate object localisation. "
            "While effective for a small number of high-value personal possessions such as keys "
            "and wallets, tagging every household item introduces substantial hardware cost, "
            "battery maintenance and room-level infrastructure. Furthermore, continuous indoor "
            "sensing raises significant privacy concerns for families.",
            "Enterprise warehouse management systems demonstrate that assigning every item to a "
            "structured parent storage location and logging every transfer is the most dependable "
            "foundation for accurate retrieval. Adapting this structured principle to an ordinary "
            "home requires replacing engineered warehouse aisles and dedicated scanners with "
            "lightweight smartphone capabilities.",
            "This literature survey reviews research related to household inventory tools, RFID "
            "tracking, BLE indoor positioning, smartphone location accuracy, point-in-polygon "
            "geometry, QR-based mobile inventory systems, warehouse storage organisation and "
            "computational location privacy. It also discusses the relevance of combining these "
            "approaches into a unified residential spatial inventory framework.",
        ],
    ),
    (
        "II. HOUSEHOLD INVENTORY APPLICATIONS AND SPREADSHEETS",
        [
            "Catalogue-based tools represent the most widely adopted approach to personal and "
            "household inventory management. These range from general-purpose spreadsheets and "
            "note-taking applications such as Microsoft Excel, Google Sheets and Notion to "
            "dedicated home inventory applications such as Sortly. Users create a record for each "
            "item containing its name, quantity, category, photographs, tags and a location field "
            "or folder.",
            "Dedicated inventory applications improve usability by offering custom attributes, "
            "low-stock alerts, insurance export reports and optional barcode or QR label printing. "
            "Because they require no specialised hardware and have a low learning curve, they "
            "remain practical for everyday household adoption.",
            "Despite their accessibility, catalogue applications suffer from a fundamental "
            "representation weakness: location is stored purely as user-typed text. The software "
            "has no geometric awareness of where a room is located, whether a storage unit "
            "physically lies within its assigned room or whether a container has been relocated "
            "since the record was created.",
            "Moreover, flat inventory lists store location independently on each item record. "
            "Moving a single box containing dozens of belongings requires manually updating every "
            "individual item entry. When location fields are overwritten, previous locations are "
            "discarded, leaving the household without any movement audit trail to trace when or "
            "where an item was transferred.",
            "Photo and video inventories created for home insurance claims document ownership at "
            "a single point in time, but they are not searchable by individual item and quickly "
            "become outdated as household belongings move.",
        ],
    ),
    (
        "III. RADIO FREQUENCY IDENTIFICATION AND OBJECT TRACKING",
        [
            "Radio Frequency Identification (RFID) has been widely studied as a mechanism for "
            "giving physical objects a machine-readable identity that can be sensed without line "
            "of sight. Want presented a foundational overview of RFID technology, contrasting "
            "passive tags that draw power from a reader field against active tags that carry "
            "their own onboard battery [1]. The study outlines the core engineering trade-offs "
            "between read range, unit tag cost and fixed reader infrastructure.",
            "RFID is attractive in industrial and retail environments because tagged items can be "
            "detected automatically whenever they pass a portal or reader, reducing manual data "
            "entry. However, translating this model to an ordinary residence requires buying and "
            "attaching hundreds of individual tags and installing readers across every room.",
            "Tanbo et al. applied active RFID tags communicating over Bluetooth to the specific "
            "problem of finding lost everyday objects [2]. They proposed a clustering approach "
            "evaluated using the Number of Nearest Neighbour Candidates (NNNC) criterion to "
            "narrow down the likely vicinity of a missing item across different distance metrics "
            "and clustering algorithms.",
            "Although clustering improves relative search efficiency, the approach still depends "
            "on attaching a powered tag to every tracked object. In addition, proximity "
            "clustering indicates which other tagged objects an item is near rather than which "
            "room, shelf or drawer holds it. Radio signal strength is also sensitive to walls, "
            "furniture and human movement, causing readings to fluctuate.",
            "Commercial Bluetooth item trackers such as Apple AirTag, Tile and Samsung SmartTag "
            "bring similar tag-based finding to consumers using smartphone Bluetooth and "
            "crowd-sourced relay networks. While well suited to keys, bags and wallets, each tag "
            "incurs recurring hardware and battery replacement costs and cannot document the "
            "contents of a cupboard, drawer or storage box.",
        ],
    ),
    (
        "IV. BLUETOOTH LOW ENERGY BEACONS AND INDOOR LOCALISATION",
        [
            "Indoor Positioning Systems (IPS) estimate the physical coordinates of a device or "
            "tagged object inside buildings where satellite signals are attenuated. Technologies "
            "explored in the literature include Wi-Fi fingerprinting, Bluetooth Low Energy (BLE) "
            "beacons, Ultra-Wideband (UWB) ranging and hybrid radio techniques.",
            "Faragher and Harle investigated indoor positioning using BLE beacons across a test "
            "environment of approximately 600 square metres equipped with 19 beacons [3]. Their "
            "study examined how beacon density, transmission power, advertising rate and fast "
            "signal fading influence localisation accuracy. Under a dense deployment of one "
            "beacon per 30 square metres, positioning errors remained below 2.6 metres for 95 per "
            "cent of measurements, degrading to below 4.8 metres at one beacon per 100 square "
            "metres and below 8.5 metres for Wi-Fi in the same space.",
            "Zafari et al. conducted a comprehensive survey of indoor localisation systems and "
            "technologies, evaluating Wi-Fi, RFID, UWB and Bluetooth alongside estimation methods "
            "such as Angle of Arrival, Time of Flight, Return Time of Flight and Received Signal "
            "Strength Indicator [4]. Rather than assessing algorithms in isolation, they compared "
            "complete systems against practical criteria including energy efficiency, cost, "
            "availability, latency, scalability and tracking accuracy.",
            "Collectively, these studies demonstrate a consistent constraint: every high-accuracy "
            "indoor localisation system pays for its precision through installed room "
            "infrastructure, careful site calibration, ongoing power consumption or specialised "
            "hardware. Even two to three metres of residual positioning error is large relative to "
            "the width of a household shelf or cabinet, meaning raw radio estimates alone can "
            "assign a storage container to an adjacent room.",
        ],
    ),
    (
        "V. SMARTPHONE POSITIONING AND INDOOR GPS ACCURACY",
        [
            "Because almost every household already owns a smartphone equipped with a built-in "
            "GPS receiver, leveraging the phone itself avoids purchasing external beacons or "
            "readers. However, understanding the practical accuracy limits of consumer smartphone "
            "positioning is essential before relying on it for room-level spatial checks.",
            "Zandbergen measured the positioning accuracy of a consumer smartphone across its "
            "three primary location sources: assisted GPS, Wi-Fi positioning and cellular network "
            "positioning [5]. Across field trials, assisted GPS achieved a median outdoor error "
            "of 8 metres, whereas Wi-Fi positioning produced a median error of 74 metres and "
            "cellular positioning produced a median error of 600 metres.",
            "Indoors, signal attenuation and multipath reflections from walls, ceilings and "
            "furniture degrade smartphone GPS accuracy even further. Because an error of several "
            "metres is comparable to the dimensions of an average bedroom or study, a raw "
            "smartphone coordinate cannot independently prove which shelf or room holds an item.",
            "This limitation has direct architectural consequences for residential inventory "
            "systems. Rather than attempting to infer item locations purely from noisy GPS "
            "readings, a practical system should combine a user-stated hierarchical storage "
            "relationship with a coarse geometric plausibility check, storing reported accuracy "
            "alongside each captured coordinate and treating an outside-boundary reading as a "
            "reviewable warning rather than an automatic hard rejection.",
        ],
    ),
    (
        "VI. POINT-IN-POLYGON COMPUTATIONAL GEOMETRY",
        [
            "Verifying whether a registered storage unit lies physically inside its assigned room "
            "requires solving the classical point-in-polygon inclusion problem from computational "
            "geometry. Given an ordered sequence of room corner coordinates forming a closed "
            "polygon and a test coordinate captured at a storage unit, the system must determine "
            "whether the test point lies inside or outside the room boundary.",
            "Hormann and Agathos examined the point-in-polygon problem for arbitrary polygons, "
            "including concave and self-intersecting outlines [6]. They established the close "
            "theoretical relationship between the even-odd ray-crossing rule and the winding-number "
            "method, and derived an efficient quadrant-classification winding-number algorithm "
            "with explicit handling for points falling directly on polygon edges or vertices.",
            "Franklin popularised the concise PNPOLY even-odd ray-casting routine, which casts a "
            "horizontal ray from the test point and toggles an inclusion state each time the ray "
            "crosses a polygon edge [11]. For simple residential room shapes such as rectangles "
            "and L-shaped rooms, ray casting executes in linear time relative to the number of "
            "room corners with constant auxiliary memory.",
            "However, geometric literature addresses the mathematical primitive under exact "
            "coordinates rather than noisy mobile sensor inputs. An applied residential system "
            "must wrap the geometric test with polygon degeneracy validation—rejecting boundaries "
            "with fewer than three corners, duplicate points or collinear points—and a graceful "
            "warning workflow when indoor GPS drift places a valid scan slightly outside the "
            "captured room outline.",
        ],
    ),
    (
        "VII. QR CODE-BASED MOBILE INVENTORY SYSTEMS",
        [
            "Quick Response (QR) codes standardised under ISO/IEC 18004 provide a low-cost, "
            "printed machine-readable identity that any smartphone camera can decode rapidly "
            "without dedicated optical scanners [13]. Several mobile inventory studies have "
            "adopted QR codes to replace error-prone manual entry.",
            "Kar et al. presented a mobile inventory management application using QR codes to "
            "track stock movements across organisational entities [7]. Their system replaces "
            "manual shipment logs with camera-scanned QR labels storing item metadata, adds "
            "two-step user authentication and logs employee activity to reduce clerical errors.",
            "Noguerra similarly designed and evaluated a QR code-based mobile inventory "
            "monitoring system in which each stock item receives a unique QR label encoding its "
            "name, stock keeping unit and details [8]. Staff scan labels with a phone camera to "
            "record stock-in and stock-out events and generate inventory reports behind user "
            "authentication. A subjective evaluation across accuracy, efficiency, usability, "
            "effectiveness, security and maintainability reported an average score of 4.5 out of "
            "5.",
            "While both studies validate the practicality of smartphone-scanned QR labels, they "
            "exhibit two limitations when applied to residential homes. First, both systems are "
            "designed for commercial stock quantities and staff accountability rather than "
            "physical containment inside rooms. Second, assigning a separate QR label to every "
            "individual item is feasible for boxed warehouse stock, but impractical for hundreds "
            "of small, varied household items. Labelling storage containers instead of individual "
            "items keeps household labelling effort proportional to the number of shelves, drawers "
            "and boxes.",
        ],
    ),
    (
        "VIII. STRUCTURED STORAGE IN WAREHOUSE MANAGEMENT SYSTEMS",
        [
            "Warehouse management research offers mature principles for maintaining accurate "
            "location records over large collections of physical goods. Gu et al. presented a "
            "comprehensive review of warehouse operations covering receiving, storage, order "
            "picking and shipping [9]. A substantial portion of their review focuses on storage "
            "location assignment and the dependence of retrieval efficiency on exact, consistently "
            "maintained bin records.",
            "Enterprise platforms such as SAP Extended Warehouse Management enforce a strict "
            "parent-child hierarchy in which stock is always recorded against numbered storage "
            "bins and every stock transfer is logged as an auditable transaction. Moving a pallet "
            "or bin automatically updates the recorded position of all items assigned to it.",
            "However, industrial warehouse methodologies assume engineered buildings with fixed "
            "aisles, standardised bin numbering, dedicated handheld scanning hardware and trained "
            "operators. None of these conditions exist in a private home. Borrowing the core "
            "warehouse concept of structured parent locations and immutable transfer logs—while "
            "replacing engineered aisles with user-captured room boundaries and printed container "
            "QR labels—provides the structural reliability needed for residential use without "
            "enterprise complexity.",
        ],
    ),
    (
        "IX. COMPUTATIONAL LOCATION PRIVACY IN RESIDENTIAL ENVIRONMENTS",
        [
            "Any system that records physical coordinates inside a private residence must address "
            "location privacy from the outset. Krumm surveyed the field of computational location "
            "privacy, examining user attitudes toward location disclosure, inference attacks on "
            "stored location histories and technical countermeasures [10].",
            "A central finding of Krumm’s survey is that stored GPS traces are highly sensitive "
            "even when user names are removed, because repeated coordinate histories can readily "
            "reveal a person’s home address, daily routines and personal habits. Countermeasures "
            "such as pseudonyms, spatial cloaking and precision degradation help mitigate "
            "exposure, yet minimising collection remains the strongest safeguard.",
            "Automatic radio-based tracking systems operate through continuous background "
            "scanning, accumulating detailed longitudinal records of household movements. By "
            "contrast, an on-demand residential inventory system that queries device location "
            "strictly during explicit user actions—namely capturing a room corner or scanning a "
            "storage unit’s QR label—eliminates background surveillance while treating room "
            "polygons as private, owner-restricted household data.",
        ],
    ),
    (
        "X. INTEGRATION OF HIERARCHICAL STORAGE, QR IDENTITY AND SPATIAL VALIDATION",
        [
            "The reviewed literature shows that catalogue apps, RFID/BLE tracking, indoor "
            "positioning, computational geometry, QR inventory tools and warehouse systems each "
            "address a distinct aspect of physical asset tracking. Combining selected elements "
            "from these domains offers a balanced middle path tailored specifically to homes.",
            "A structured three-level hierarchy—Room, Storage Unit and Item—resolves the "
            "stale-record problem of flat text lists. When each item belongs to exactly one "
            "storage unit and inherits its physical position from that unit, relocating a box or "
            "reorganising a drawer updates every contained item in a single operation.",
            "Assigning a permanent, versioned QR identity to each storage unit bridges the "
            "physical container and its digital record using ordinary printed paper labels. "
            "Scanning the label with the smartphone camera triggers a single-shot GPS reading and "
            "runs a point-in-polygon containment check against the room’s captured boundary.",
            "Recording every item transfer as an immutable, timestamped movement event preserves "
            "complete auditability while atomically keeping source and destination item counts "
            "consistent. Separating spatial geometry and QR identity validation into "
            "platform-independent domain services further allows the core logic to be verified "
            "independently of device sensors and cloud databases, while supporting open spatial "
            "interchange through the GeoJSON format [12].",
        ],
    ),
    (
        "XI. DATASET AND EVALUATION CONSIDERATIONS",
        [
            "Evaluating a spatial residential inventory system requires testing both functional "
            "correctness and operational scalability across realistic household layouts. Small "
            "seed datasets with only a few rooms and items are sufficient to verify core "
            "workflows, but they do not reveal how hierarchical search, containment checks and "
            "atomic item transfers behave as a household catalogue grows.",
            "A representative evaluation dataset should include diverse room geometries—such as "
            "standard four-corner rectangular rooms and concave L-shaped rooms—together with "
            "multiple storage unit types and hundreds of categorised household items. Edge cases "
            "must explicitly test degenerate room polygons with fewer than three vertices or "
            "collinear points, malformed QR payloads and storage coordinates falling outside room "
            "boundaries.",
            "Beyond deterministic unit, widget and end-to-end integration testing, performance "
            "evaluation should measure computational latency for containment checks, QR payload "
            "encoding and decoding, hierarchical search across scaling inventory sizes and atomic "
            "movement transactions. Because consumer smartphone GPS exhibits significant indoor "
            "drift, evaluation must also examine containment warning behaviour across realistic "
            "indoor positioning error levels and verify live cloud persistence under real network "
            "conditions.",
        ],
    ),
    (
        "XII. SUMMARY OF LITERATURE SURVEY",
        [
            "The reviewed literature spans seven interrelated research areas relevant to "
            "residential micro-location inventory management. Catalogue applications and "
            "spreadsheets provide accessible personal record-keeping but rely on unverified free "
            "text and lose movement history.",
            "RFID and active-tag clustering studies demonstrate automated object identification "
            "without line of sight, yet impose per-item hardware cost, battery upkeep and reader "
            "installation [1], [2]. BLE beacon fingerprinting and broader indoor localisation "
            "surveys confirm that sub-room indoor precision demands dense infrastructure and "
            "continuous scanning [3], [4], while smartphone accuracy measurements show that raw "
            "assisted GPS alone cannot identify a shelf or room indoors [5].",
            "Point-in-polygon geometry provides fast linear-time containment testing [6], [11], "
            "and mobile QR inventory systems prove that smartphone cameras and printed labels "
            "suffice for reliable asset identification [7], [8], [13]. Warehouse management "
            "reviews establish the value of structured parent storage locations and movement "
            "logging [9], while location privacy research underscores the risks of continuous "
            "background coordinate collection [10].",
            "Taken together, these studies provide the technical foundation for a lightweight "
            "residential system that pairs user-stated container hierarchies with on-demand "
            "spatial containment verification and immutable audit records.",
        ],
    ),
    (
        "XIII. RESEARCH GAP",
        [
            "Although existing commercial tools and academic studies address individual facets of "
            "inventory recording and object localisation, none combines structured household "
            "containment, low-cost labelling, geometric verification and privacy preservation in "
            "a single lightweight system. The following research gaps are identified:",
            "LIST_ITEMS",
            "These gaps motivate the design of a spatial residential inventory framework that "
            "closes all five limitations using only an ordinary smartphone and printed container "
            "labels.",
        ],
    ),
    (
        "XIV. PROPOSED RESEARCH DIRECTION",
        [
            "Based on the reviewed studies and identified gaps, the proposed research develops "
            "HomeStock, a cross-platform Flutter mobile application built in Dart with a "
            "switchable in-memory and Cloud Firestore persistence layer [14], [15]. The residence "
            "is modelled as a strict hierarchy of Rooms, Storage Units and Items.",
            "Each room boundary is captured on demand by walking to its corners and recording "
            "single-shot GPS coordinates, which are validated against degenerate geometry before "
            "saving. Each storage unit receives a permanent, versioned QR identifier in the "
            "HS-ST-NNNNN format that can be printed and attached to a physical shelf, drawer, "
            "wardrobe or box. Items are registered inside storage units and inherit their spatial "
            "location automatically.",
            "When a user scans a storage unit’s QR label with the smartphone camera, the "
            "application parses and validates the payload, captures a single-shot GPS fix via "
            "device location services and runs a ray-casting point-in-polygon check against the "
            "assigned room polygon. If indoor GPS drift places the reading outside the polygon, "
            "HomeStock issues a non-blocking warning while preserving the position for user "
            "review. Every item transfer between storage units executes atomically, updating both "
            "container item counts and appending an immutable movement record enforced by "
            "owner-only cloud security rules.",
            "The framework keeps spatial geometry and QR validation in pure-Dart services with "
            "zero dependency on hardware or database SDKs, ensuring repeatable automated testing "
            "and straightforward integration of real GPS, live camera scanning, multi-home "
            "management and cloud search. The system intentionally trades automatic detection of "
            "unrecorded physical moves for zero per-item hardware cost and zero background "
            "location tracking.",
        ],
    ),
    (
        "XV. CONCLUSION",
        [
            "This literature survey reviewed existing research and commercial approaches spanning "
            "household inventory applications, RFID object tracking, BLE indoor localisation, "
            "smartphone GPS accuracy, point-in-polygon computational geometry, QR-based mobile "
            "inventory systems, warehouse storage operations and computational location privacy.",
            "The comparative review demonstrates that flat inventory catalogues suffer from "
            "unverified free-text drift and missing movement history, whereas automatic radio "
            "tracking and indoor positioning systems impose prohibitive per-item hardware costs, "
            "room infrastructure and continuous location surveillance unsuitable for ordinary "
            "homes.",
            "The identified research gaps motivate HomeStock, a spatial residential inventory "
            "management and micro-location framework combining user-captured room polygons, "
            "permanent container-level QR identities, linear-time ray-casting containment checks "
            "with non-blocking indoor GPS warnings, immutable movement audit logs and strictly "
            "on-demand location capture. Ongoing and future work focuses on real-device indoor "
            "GPS field trials across diverse residential building materials, live multi-user "
            "cloud synchronisation under network latency and multi-floor residential support.",
        ],
    ),
]

GAP_ITEMS = [
    (
        "1) Unstructured Free-Text Locations and Stale Records: ",
        "Existing household inventory apps store locations as unverified text strings on each "
        "item, causing silent record drift whenever a container is relocated and requiring "
        "manual per-item editing.",
    ),
    (
        "2) Absence of Spatial Containment Verification: ",
        "Current mobile inventory and QR systems record item quantities or user activity "
        "without checking whether a storage unit physically lies inside its assigned room "
        "boundary.",
    ),
    (
        "3) Prohibitive Per-Item Hardware and Infrastructure Cost: ",
        "RFID tags, BLE trackers and indoor beacon networks require attaching powered "
        "hardware to every object or installing room-level readers, making full-home coverage "
        "impractical.",
    ),
    (
        "4) Indoor Smartphone GPS Uncertainty: ",
        "Consumer smartphone GPS exhibits errors of several metres indoors; existing "
        "geometric algorithms do not account for noisy coordinates or provide non-blocking "
        "warning mechanisms.",
    ),
    (
        "5) Continuous Location Surveillance and Missing Audit History: ",
        "Automatic tracking systems collect continuous background location traces that "
        "compromise household privacy, while flat catalogues overwrite prior locations and "
        "discard immutable movement history.",
    ),
]

REFERENCES = [
    "[1] R. Want, “An introduction to RFID technology,” IEEE Pervasive Computing, vol. 5, no. 1, pp. 25–33, 2006, doi: 10.1109/MPRV.2006.2.",
    "[2] M. Tanbo, R. Nojiri, Y. Kawakita, and H. Ichikawa, “Active RFID attached object clustering method with new evaluation criterion for finding lost objects,” Mobile Information Systems, vol. 2017, 3637814, 2017, doi: 10.1155/2017/3637814.",
    "[3] R. Faragher and R. Harle, “Location fingerprinting with Bluetooth Low Energy beacons,” IEEE Journal on Selected Areas in Communications, vol. 33, no. 11, pp. 2418–2428, 2015, doi: 10.1109/JSAC.2015.2430281.",
    "[4] F. Zafari, A. Gkelias, and K. K. Leung, “A survey of indoor localization systems and technologies,” IEEE Communications Surveys & Tutorials, vol. 21, no. 3, pp. 2568–2599, 2019, doi: 10.1109/COMST.2019.2911558.",
    "[5] P. A. Zandbergen, “Accuracy of iPhone locations: A comparison of assisted GPS, WiFi and cellular positioning,” Transactions in GIS, vol. 13, no. s1, pp. 5–25, 2009, doi: 10.1111/j.1467-9671.2009.01152.x.",
    "[6] K. Hormann and A. Agathos, “The point in polygon problem for arbitrary polygons,” Computational Geometry, vol. 20, no. 3, pp. 131–144, 2001, doi: 10.1016/S0925-7721(01)00012-8.",
    "[7] S. Kar, S. Bhimrajka, A. Kumar, and S. Mukherjee, “Mobile based inventory management system with QR code,” in Proceedings of the IEEE International Conference on Electronics, Computing and Communication Technologies (CONECCT), 2022, pp. 1–6, doi: 10.1109/CONECCT55679.2022.9865739.",
    "[8] C. P. Noguerra Jr., “Design and evaluation of an innovative mobile solution: QR code-based inventory monitoring system,” International Journal of Advanced Engineering and Management Research, vol. 8, no. 3, pp. 231–242, 2023, doi: 10.51505/ijaemr.2023.8317.",
    "[9] J. Gu, M. Goetschalckx, and L. F. McGinnis, “Research on warehouse operation: A comprehensive review,” European Journal of Operational Research, vol. 177, no. 1, pp. 1–21, 2007, doi: 10.1016/j.ejor.2006.02.025.",
    "[10] J. Krumm, “A survey of computational location privacy,” Personal and Ubiquitous Computing, vol. 13, no. 6, pp. 391–399, 2009, doi: 10.1007/s00779-008-0212-5.",
    "[11] W. R. Franklin, “PNPOLY – Point inclusion in polygon test.” [Online]. Available: https://wrfranklin.org/Research/Short_Notes/pnpoly.html",
    "[12] H. Butler, M. Daly, A. Doyle, S. Gillies, S. Hagen, and T. Schaub, “The GeoJSON format,” IETF RFC 7946, Aug. 2016, doi: 10.17487/RFC7946.",
    "[13] ISO/IEC 18004:2024, Information technology — Automatic identification and data capture techniques — QR code bar code symbology specification, International Organization for Standardization, 2024.",
    "[14] Google, “Flutter documentation.” [Online]. Available: https://docs.flutter.dev",
    "[15] Google, “Cloud Firestore documentation.” [Online]. Available: https://firebase.google.com/docs/firestore",
]


def small_caps_html(heading: str) -> str:
    """Format 'II. TITLE WORDS' as IEEE centered small-caps style in ReportLab XML."""
    parts = heading.split(" ", 1)
    roman = parts[0]
    rest = parts[1] if len(parts) > 1 else ""
    words = rest.title().split(" ")
    out_words = []
    minor = {"Of", "And", "In", "On", "For", "To", "The", "A", "An", "With"}
    for idx, w in enumerate(words):
        if idx > 0 and w in minor:
            out_words.append(f'<font size="8">{w.upper()}</font>')
        elif len(w) > 1 and not w.isupper():
            out_words.append(f'{w[0]}<font size="8">{w[1:].upper()}</font>')
        else:
            out_words.append(w)
    return f"{roman} " + " ".join(out_words)


def build_pdf():
    out_pdf = DOC_DIR / "HomeStock_Literature_Survey_IEEE.pdf"
    page_w, page_h = letter  # 8.5 x 11 inches (classic IEEE)
    margin_x = 0.68 * inch
    margin_top = 0.72 * inch
    margin_bot = 0.72 * inch
    gutter = 0.24 * inch
    col_w = (page_w - 2 * margin_x - gutter) / 2.0

    # Page 1: Full-width header frame (title + 2x2 authors) + 2 columns below
    header_h = 3.10 * inch
    body_h_p1 = page_h - margin_top - margin_bot - header_h
    body_h_p2 = page_h - margin_top - margin_bot

    p1_header = Frame(
        margin_x, page_h - margin_top - header_h,
        page_w - 2 * margin_x, header_h,
        leftPadding=0, rightPadding=0, topPadding=0, bottomPadding=0, id="header"
    )
    p1_left = Frame(
        margin_x, margin_bot, col_w, body_h_p1,
        leftPadding=0, rightPadding=0, topPadding=0, bottomPadding=0, id="p1_left"
    )
    p1_right = Frame(
        margin_x + col_w + gutter, margin_bot, col_w, body_h_p1,
        leftPadding=0, rightPadding=0, topPadding=0, bottomPadding=0, id="p1_right"
    )

    p2_left = Frame(
        margin_x, margin_bot, col_w, body_h_p2,
        leftPadding=0, rightPadding=0, topPadding=0, bottomPadding=0, id="p2_left"
    )
    p2_right = Frame(
        margin_x + col_w + gutter, margin_bot, col_w, body_h_p2,
        leftPadding=0, rightPadding=0, topPadding=0, bottomPadding=0, id="p2_right"
    )

    doc = BaseDocTemplate(
        str(out_pdf),
        pagesize=letter,
        title=PAPER_TITLE.replace("\n", " "),
        author="Dr. M. Auxilia, Harish S, Laljith V, Vaagishwar M",
    )
    doc.addPageTemplates([
        PageTemplate(id="FirstPage", frames=[p1_header, p1_left, p1_right]),
        PageTemplate(id="TwoCol", frames=[p2_left, p2_right]),
    ])

    s_title = ParagraphStyle(
        "Title", fontName="Times-Roman", fontSize=22, leading=26,
        alignment=TA_CENTER, spaceAfter=14
    )
    s_auth = ParagraphStyle(
        "Author", fontName="Times-Roman", fontSize=9.5, leading=11.5,
        alignment=TA_CENTER
    )
    s_abs = ParagraphStyle(
        "Abstract", fontName="Times-Bold", fontSize=8.8, leading=10.8,
        alignment=TA_JUSTIFY, firstLineIndent=11, spaceAfter=2
    )
    s_idx = ParagraphStyle(
        "IndexTerms", fontName="Times-Bold", fontSize=8.8, leading=10.8,
        alignment=TA_JUSTIFY, firstLineIndent=11, spaceAfter=8
    )
    s_sec = ParagraphStyle(
        "Section", fontName="Times-Roman", fontSize=10, leading=12.5,
        alignment=TA_CENTER, spaceBefore=9, spaceAfter=4, keepWithNext=True
    )
    s_body = ParagraphStyle(
        "Body", fontName="Times-Roman", fontSize=9.6, leading=11.8,
        alignment=TA_JUSTIFY, firstLineIndent=12, spaceAfter=2
    )
    s_gap = ParagraphStyle(
        "GapItem", fontName="Times-Roman", fontSize=9.6, leading=11.8,
        alignment=TA_JUSTIFY, leftIndent=14, firstLineIndent=-10, spaceAfter=2.5
    )
    s_ref = ParagraphStyle(
        "Ref", fontName="Times-Roman", fontSize=8.0, leading=9.8,
        alignment=TA_JUSTIFY, leftIndent=18, firstLineIndent=-18, spaceAfter=2
    )

    story = []
    story.append(Paragraph(PAPER_TITLE.replace("\n", "<br/>"), s_title))

    def fmt_author(name, lines):
        return Paragraph(f"{name}<br/>" + "<br/>".join(lines), s_auth)

    auth_tbl = Table(
        [
            [fmt_author(*AUTHORS[0]), fmt_author(*AUTHORS[1])],
            [fmt_author(*AUTHORS[2]), fmt_author(*AUTHORS[3])],
        ],
        colWidths=[(page_w - 2 * margin_x) / 2.0] * 2,
    )
    auth_tbl.setStyle(TableStyle([
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("TOPPADDING", (0, 0), (-1, -1), 3),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 8),
        ("LEFTPADDING", (0, 0), (-1, -1), 6),
        ("RIGHTPADDING", (0, 0), (-1, -1), 6),
    ]))
    story.append(auth_tbl)

    # Switch to 2-column frames for Page 1 body and subsequent pages
    story.append(NextPageTemplate("TwoCol"))
    story.append(FrameBreak())

    # Abstract (bold, with bold-italic Abstract— prefix)
    story.append(Paragraph(f"<i><b>Abstract—</b></i>{ABSTRACT_PARAGRAPHS[0]}", s_abs))
    for p in ABSTRACT_PARAGRAPHS[1:]:
        story.append(Paragraph(p, s_abs))

    # Index Terms
    story.append(Paragraph(f"<i><b>Index Terms—</b></i>{INDEX_TERMS}", s_idx))

    # Sections I through XV
    for heading, paras in SECTIONS:
        story.append(Paragraph(small_caps_html(heading), s_sec))
        for p in paras:
            if p == "LIST_ITEMS":
                for lead, body in GAP_ITEMS:
                    story.append(Paragraph(f"<b>{lead}</b>{body}", s_gap))
            else:
                story.append(Paragraph(p, s_body))

    # References
    story.append(Paragraph(small_caps_html("REFERENCES"), s_sec))
    for ref in REFERENCES:
        story.append(Paragraph(ref, s_ref))

    doc.build(story)
    print(f"Saved {out_pdf}")


def set_section_columns(section, num_cols=2, space_twips=340):
    sectPr = section._sectPr
    cols = sectPr.xpath("./w:cols")
    if cols:
        cols_el = cols[0]
    else:
        cols_el = OxmlElement("w:cols")
        sectPr.append(cols_el)
    cols_el.set(qn("w:num"), str(num_cols))
    cols_el.set(qn("w:space"), str(space_twips))


def remove_table_borders(table):
    tblPr = table._tbl.tblPr
    borders = OxmlElement("w:tblBorders")
    for b in ("top", "left", "bottom", "right", "insideH", "insideV"):
        el = OxmlElement(f"w:{b}")
        el.set(qn("w:val"), "none")
        borders.append(el)
    tblPr.append(borders)


def build_docx():
    doc = Document()
    s0 = doc.sections[0]
    s0.page_width = Inches(8.5)
    s0.page_height = Inches(11.0)
    s0.top_margin = Inches(0.72)
    s0.bottom_margin = Inches(0.72)
    s0.left_margin = Inches(0.68)
    s0.right_margin = Inches(0.68)

    normal = doc.styles["Normal"]
    normal.font.name = "Times New Roman"
    normal.font.size = Pt(9.5)

    # Full-width Title
    pt = doc.add_paragraph()
    pt.alignment = WD_ALIGN_PARAGRAPH.CENTER
    pt.paragraph_format.space_after = Pt(12)
    rt = pt.add_run(PAPER_TITLE)
    rt.font.name = "Times New Roman"
    rt.font.size = Pt(22)

    # 2x2 Author Grid (borderless table)
    tbl = doc.add_table(rows=2, cols=2)
    tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
    remove_table_borders(tbl)
    grid = [(0, 0, AUTHORS[0]), (0, 1, AUTHORS[1]), (1, 0, AUTHORS[2]), (1, 1, AUTHORS[3])]
    for r_i, c_i, (name, lines) in grid:
        cell = tbl.rows[r_i].cells[c_i]
        p = cell.paragraphs[0]
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p.paragraph_format.space_after = Pt(8)
        r = p.add_run(name + "\n" + "\n".join(lines))
        r.font.name = "Times New Roman"
        r.font.size = Pt(9.5)

    # Continuous section break into 2 columns
    s1 = doc.add_section(WD_SECTION.CONTINUOUS)
    s1.top_margin = Inches(0.72)
    s1.bottom_margin = Inches(0.72)
    s1.left_margin = Inches(0.68)
    s1.right_margin = Inches(0.68)
    set_section_columns(s1, num_cols=2, space_twips=340)

    # Abstract
    for i, para in enumerate(ABSTRACT_PARAGRAPHS):
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
        p.paragraph_format.first_line_indent = Inches(0.15)
        p.paragraph_format.space_after = Pt(2)
        if i == 0:
            r0 = p.add_run("Abstract—")
            r0.bold = True
            r0.italic = True
            r0.font.name = "Times New Roman"
            r0.font.size = Pt(9)
        r = p.add_run(para)
        r.bold = True
        r.font.name = "Times New Roman"
        r.font.size = Pt(9)

    # Index Terms
    p_idx = doc.add_paragraph()
    p_idx.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
    p_idx.paragraph_format.first_line_indent = Inches(0.15)
    p_idx.paragraph_format.space_after = Pt(8)
    r_it = p_idx.add_run("Index Terms—")
    r_it.bold = True
    r_it.italic = True
    r_it.font.name = "Times New Roman"
    r_it.font.size = Pt(9)
    r_iv = p_idx.add_run(INDEX_TERMS)
    r_iv.bold = True
    r_iv.font.name = "Times New Roman"
    r_iv.font.size = Pt(9)

    def add_sec_heading(text):
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        p.paragraph_format.space_before = Pt(9)
        p.paragraph_format.space_after = Pt(4)
        p.paragraph_format.keep_with_next = True
        r = p.add_run(text.title() if not text.startswith("I.") else text)
        r.font.name = "Times New Roman"
        r.font.size = Pt(10)
        r.font.small_caps = True

    for heading, paras in SECTIONS:
        add_sec_heading(heading)
        for para in paras:
            if para == "LIST_ITEMS":
                for lead, body in GAP_ITEMS:
                    p = doc.add_paragraph()
                    p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
                    p.paragraph_format.left_indent = Inches(0.20)
                    p.paragraph_format.first_line_indent = Inches(-0.14)
                    p.paragraph_format.space_after = Pt(2.5)
                    rl = p.add_run(lead)
                    rl.bold = True
                    rl.font.name = "Times New Roman"
                    rl.font.size = Pt(9.5)
                    rb = p.add_run(body)
                    rb.font.name = "Times New Roman"
                    rb.font.size = Pt(9.5)
            else:
                p = doc.add_paragraph()
                p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
                p.paragraph_format.first_line_indent = Inches(0.16)
                p.paragraph_format.space_after = Pt(2)
                r = p.add_run(para)
                r.font.name = "Times New Roman"
                r.font.size = Pt(9.5)

    add_sec_heading("REFERENCES")
    for ref in REFERENCES:
        p = doc.add_paragraph()
        p.alignment = WD_ALIGN_PARAGRAPH.JUSTIFY
        p.paragraph_format.left_indent = Inches(0.24)
        p.paragraph_format.first_line_indent = Inches(-0.24)
        p.paragraph_format.space_after = Pt(2)
        r = p.add_run(ref)
        r.font.name = "Times New Roman"
        r.font.size = Pt(8)

    out_docx = DOC_DIR / "HomeStock_Literature_Survey_IEEE.docx"
    doc.save(str(out_docx))
    print(f"Saved {out_docx}")


if __name__ == "__main__":
    build_pdf()
    build_docx()
