"""Modify the Phase I Final Review PPTX into the Phase II First Review PPTX,
preserving original theme, fonts, colors, logos, and layout while reflecting
Phase II Review I progress on Future Work.
"""
from pathlib import Path
from pptx import Presentation
from pptx.util import Inches

ROOT = Path(__file__).resolve().parents[1]
IN_PPT = ROOT / "documentation" / "HomeStock_Phase1_Final_Review.pptx"
OUT_PPT = ROOT / "documentation" / "HomeStock_Phase2_First_Review.pptx"
FIG_DIR = ROOT / "documentation" / "figures"


def set_text_preserving_style(shape, new_paragraphs):
    """Replace text in shape's text_frame while preserving the first run's font styling
    for each paragraph (cloning style from existing paragraphs when available).
    """
    tf = shape.text_frame
    existing_paras = list(tf.paragraphs)
    # Capture style templates from existing paragraphs
    templates = []
    for p in existing_paras:
        t = {"align": p.alignment, "space_after": p.space_after, "space_before": p.space_before, "runs": []}
        if p.runs:
            r0 = p.runs[0]
            t["font_name"] = r0.font.name
            t["font_size"] = r0.font.size
            t["bold"] = r0.font.bold
            t["italic"] = r0.font.italic
            t["color_rgb"] = r0.font.color.rgb if r0.font.color and r0.font.color.type == 1 else None
        templates.append(t)

    # Clear extra paragraphs
    for i in range(len(existing_paras) - 1, 0, -1):
        p_el = existing_paras[i]._p
        p_el.getparent().remove(p_el)

    for idx, text in enumerate(new_paragraphs):
        p = tf.paragraphs[0] if idx == 0 else tf.add_paragraph()
        p.clear()
        tpl = templates[min(idx, len(templates) - 1)] if templates else {}
        if tpl.get("align") is not None:
            p.alignment = tpl["align"]
        if tpl.get("space_after") is not None:
            p.space_after = tpl["space_after"]
        if tpl.get("space_before") is not None:
            p.space_before = tpl["space_before"]
        run = p.add_run()
        run.text = text
        if tpl.get("font_name"):
            run.font.name = tpl["font_name"]
        if tpl.get("font_size"):
            run.font.size = tpl["font_size"]
        if tpl.get("bold") is not None:
            run.font.bold = tpl["bold"]
        if tpl.get("italic") is not None:
            run.font.italic = tpl["italic"]
        if tpl.get("color_rgb"):
            run.font.color.rgb = tpl["color_rgb"]


def set_cell_text_preserving_style(cell, text):
    tf = cell.text_frame
    p0 = tf.paragraphs[0]
    r0 = p0.runs[0] if p0.runs else None
    fname = r0.font.name if r0 else None
    fsize = r0.font.size if r0 else None
    fbold = r0.font.bold if r0 else None
    frgb = r0.font.color.rgb if (r0 and r0.font.color and r0.font.color.type == 1) else None
    align = p0.alignment

    for i in range(len(tf.paragraphs) - 1, 0, -1):
        p_el = tf.paragraphs[i]._p
        p_el.getparent().remove(p_el)

    lines = text.split("\n")
    for idx, line in enumerate(lines):
        p = tf.paragraphs[0] if idx == 0 else tf.add_paragraph()
        p.clear()
        p.alignment = align
        run = p.add_run()
        run.text = line
        if fname:
            run.font.name = fname
        if fsize:
            run.font.size = fsize
        if fbold is not None:
            run.font.bold = fbold if idx == 0 else False
        if frgb:
            run.font.color.rgb = frgb


def replace_in_runs(shape, old, new):
    if not shape.has_text_frame:
        return
    for p in shape.text_frame.paragraphs:
        for r in p.runs:
            if old in r.text:
                r.text = r.text.replace(old, new)


def main():
    prs = Presentation(str(IN_PPT))
    total_slides = len(prs.slides)

    # 0. Update footers across all slides (Slides 4..18)
    for idx, slide in enumerate(prs.slides, 1):
        for sh in slide.shapes:
            if sh.has_text_frame and "FINAL REVIEW" in sh.text_frame.text and "CSEBS" in sh.text_frame.text:
                set_text_preserving_style(
                    sh,
                    [f"FIRST REVIEW  |  PHASE II     •     CSEBS                                      {idx} / {total_slides}"]
                )

    # 1. Slide 1 — Title Slide
    s1 = prs.slides[0]
    set_text_preserving_style(s1.shapes[1], ["FIRST REVIEW – PHASE II"])
    replace_in_runs(s1.shapes[4], "Phase I • Semester VII", "Phase II • Semester VIII")

    # 2. Slide 2 — Abstract & KPI Cards
    s2 = prs.slides[1]
    set_text_preserving_style(s2.shapes[5], [
        "Household inventory tools record an item’s location as free text, which silently goes stale when a box is moved, while automatic item finders need a radio tag on every item and continuous sensing.",
        "HomeStock is a Flutter mobile app that models a home as rooms, storage units and items. Rooms are GPS-captured corner polygons, each storage unit carries a permanent QR identity (HS-ST-NNNNN), and items inherit their location from their unit, so one move updates everything inside. Scanning a unit’s QR validates containment by ray casting and logs every transfer as an immutable movement record.",
        "In Phase II – Review I, we progressed key Phase I future works: wiring real GPS (geolocator), live camera QR scanning (mobile_scanner), FirestoreSearchRepository, Auth/backend switching, QR label printing, multi-home support, and 500-item scaling benchmarks (289.3 µs search; 95.8% write reduction, T = 3.107 > 2.306). Live multi-user Firestore stress tests and physical indoor GPS field trials follow in Review II.",
    ])
    set_text_preserving_style(s2.shapes[16], ["289.3 µs"])
    set_text_preserving_style(s2.shapes[17], ["500-item search (95.8% write reduction)"])

    # 3. Slide 6 — Objectives & Phase-II Review I Scope
    s6 = prs.slides[5]
    set_text_preserving_style(s6.shapes[1], ["Objectives & Phase-II Review I Scope"])
    set_text_preserving_style(s6.shapes[9], ["Achieved • geolocator wired"])
    set_text_preserving_style(s6.shapes[13], ["Achieved • mobile_scanner wired"])
    set_text_preserving_style(s6.shapes[17], ["Achieved • GPS noise tested"])
    set_text_preserving_style(s6.shapes[21], ["Achieved • Mock + Firestore search"])
    set_text_preserving_style(s6.shapes[25], ["Achieved • 0 background tracking"])

    set_text_preserving_style(s6.shapes[27], ["Progressed in Phase II – Review I"])
    set_text_preserving_style(s6.shapes[28], [
        "Real GPS (geolocator) & live QR camera (mobile_scanner)",
        "FirestoreSearchRepository, Auth, backend switch, multi-home, QR print",
        "500-item synthetic home (10 rooms, 50 units) & ES vs PS t-test",
    ])
    set_text_preserving_style(s6.shapes[30], ["Planned for Review II & Final"])
    set_text_preserving_style(s6.shapes[31], [
        "Live Cloud Firestore multi-user latency & stress tests",
        "Multi-phone physical indoor GPS field accuracy trials",
        "Barometer-assisted floor disambiguation & APK release",
    ])

    # 4. Slide 9 — System Architecture / Design (Updated for Phase II Review I)
    s9 = prs.slides[8]
    set_text_preserving_style(s9.shapes[1], ["Updated System Architecture (Phase II – Review I)"])
    set_text_preserving_style(s9.shapes[6], [
        "Presentation layer: Flutter screens with go_router & Riverpod, now wired with Login/Register auth, QrPrintCard label preview, multi-home switcher, and Mock/Firestore toggle.",
        "Pure-Dart services: SpatialService (validation, PNPOLY ray casting, Haversine distance, area) and QrIdentity (HS-ST-NNNNN, versioned JSON payload).",
        "Repository contracts: every operation returns a typed Result<T> (success or failure); live updates exposed as reactive streams.",
        "Two backends, one contract: in-memory MockDatabase and Cloud Firestore (now including FirestoreSearchRepository) switched globally via useFirebaseBackendProvider.",
        "Device adapters (wired in Review I): NativeLocationService uses geolocator for single-shot GPS; QrScannerScreen uses mobile_scanner for live camera scanning with demo fallback.",
    ])
    # Replace architecture diagram with updated Phase II diagram
    old_pic = s9.shapes[8]
    left, top, width, height = old_pic.left, old_pic.top, old_pic.width, old_pic.height
    sp = old_pic._element
    sp.getparent().remove(sp)
    # Fit landscape architecture nicely inside right card (pos ~8.5..12.4)
    s9.shapes.add_picture(
        str(FIG_DIR / "fig_architecture_phase2.png"),
        Inches(8.55), Inches(2.05), width=Inches(4.05)
    )
    set_text_preserving_style(s9.shapes[8], ["Fig. 3.1  Phase II wired system architecture"])

    # 5. Slide 10 — Technology Stack
    s10 = prs.slides[9]
    for sh in s10.shapes:
        if sh.has_table:
            tbl = sh.table
            set_cell_text_preserving_style(
                tbl.cell(2, 1),
                "Flutter 3.22+, flutter_riverpod, go_router, qr_flutter; geolocator & mobile_scanner (wired in Phase II Review I)"
            )
            set_cell_text_preserving_style(
                tbl.cell(3, 1),
                "In-memory MockDatabase & Cloud Firestore (+ FirestoreSearchRepository) + Firebase Auth (global switch wired)"
            )

    # 6. Slide 11 — Module-Wise Implementation
    s11 = prs.slides[10]
    tbl11 = s11.shapes[6].table
    set_cell_text_preserving_style(tbl11.cell(1, 4), "Progressed (Review I)\ngeolocator wired; GPS noise study; 25 unit tests")
    set_cell_text_preserving_style(tbl11.cell(2, 4), "Completed (Review I)\nmobile_scanner + QrPrintCard wired; 12 unit tests")
    set_cell_text_preserving_style(tbl11.cell(3, 4), "Completed (Review I)\nFirestoreSearchRepository + 500-item scaling")
    set_cell_text_preserving_style(tbl11.cell(4, 4), "Progressed (Review I)\nAuth, backend switch & multi-home wired; live stress test in Review II")

    # 7. Slide 12 — Working Model / Implementation Evidence
    s12 = prs.slides[11]
    set_text_preserving_style(
        s12.shapes[6],
        ["Phase II – Review I build (geolocator GPS & mobile_scanner QR wired, Firestore search, multi-home & QrPrintCard ready)"]
    )

    # 8. Slide 14 — Results & Performance Analysis
    s14 = prs.slides[13]
    tbl14 = s14.shapes[7].table
    set_cell_text_preserving_style(tbl14.cell(1, 1), "Met (geolocator wired)")
    set_cell_text_preserving_style(tbl14.cell(4, 1), "Met (Mock + Firestore search)")
    set_text_preserving_style(s14.shapes[9], [
        "Phase II – Review I Scaling & Statistical Results: 59/59 tests pass; core ops run in 0.8–12 µs. On the 500-item synthetic home (10 rooms, 50 units), search averages 289.3 µs (<1.8% of a 16.6 ms frame), PNPOLY scales linearly (0.64–3.21 µs for 4–32 vertices), and ES vs. PS Student's t-test confirms a 95.8% write reduction per container move (T = 3.107 > 2.306, p < 0.05). Physical indoor GPS field trials follow in Review II."
    ])

    # 9. Slide 15 — Comparison, Novelty & Contribution
    s15 = prs.slides[14]
    set_text_preserving_style(s15.shapes[10], [
        "Statistical proof (Review I): 95.8% fewer DB writes on container relocation (O(1) vs O(k), T = 3.107 > 2.306 at 95% confidence); Monte Carlo GPS noise study validates non-blocking warnings."
    ])

    # 10. Slide 16 — Phase-II Review I Progress & Remaining Plan
    s16 = prs.slides[15]
    set_text_preserving_style(s16.shapes[1], ["Phase-II Review I Progress & Remaining Plan"])
    set_text_preserving_style(s16.shapes[7], ["Completed in Review I"])
    set_text_preserving_style(s16.shapes[8], [
        "Wired real GPS (geolocator) & live QR camera (mobile_scanner)",
        "Added FirestoreSearchRepository; wired Auth, backend switch, multi-home & QR print",
        "Generated 500-item synthetic home (10 rooms, 50 units) & ES vs PS t-test",
    ])
    set_text_preserving_style(s16.shapes[10], ["Pending for Review II"])
    set_text_preserving_style(s16.shapes[11], [
        "Live Cloud Firestore testing under network delay & concurrent users",
        "Physical multi-phone indoor GPS accuracy field measurements",
        "Android APK device validation & household usability feedback",
    ])
    set_text_preserving_style(s16.shapes[13], ["Review II & Final Plan"])
    set_text_preserving_style(s16.shapes[14], [
        "Run live Firebase stress & concurrency validation",
        "Measure real indoor GPS error across concrete & drywall rooms",
        "Evaluate barometer-assisted floor disambiguation",
        "Finalize camera-ready publication & final Phase-II report",
    ])
    set_text_preserving_style(s16.shapes[16], [
        "Publication: Revised research manuscript completed with formal pseudocode, statistical t-test, scaling & ES vs PS graphs (ICAIN-2026 / ICITIIT’27)."
    ])

    # 11. Slide 17 — Conclusion
    s17 = prs.slides[16]
    set_text_preserving_style(s17.shapes[8], [
        "HomeStock models residential inventory as a verifiable Room › Storage Unit › Item hierarchy. In Phase II – Review I, real GPS (geolocator), live camera QR scanning (mobile_scanner), FirestoreSearchRepository, Auth, multi-home, and QR label printing have been wired, alongside 500-item scaling (289.3 µs) and a statistically significant 95.8% write reduction (T = 3.107 > 2.306)."
    ])
    set_text_preserving_style(s17.shapes[11], [
        "Modules 2 and 3 are complete with hardware/cloud adapters; Modules 1 and 4 have core Review I wiring complete. The application and publication manuscript are on track for Phase II – Review II."
    ])
    set_text_preserving_style(s17.shapes[14], [
        "Remaining: live multi-user Firestore stress testing and physical multi-phone indoor GPS accuracy trials. Next (Review II): deploy to Android test devices and log real-room GPS error."
    ])

    prs.save(str(OUT_PPT))
    print(f"Saved {OUT_PPT}")


if __name__ == "__main__":
    main()
