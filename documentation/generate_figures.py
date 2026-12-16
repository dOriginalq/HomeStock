"""Extract clean figures from Phase 1 PDF and generate 300-DPI publication graphs
for the HomeStock research paper.
"""
import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.patches as patches
import numpy as np
import pymupdf

ROOT = Path(__file__).resolve().parents[1]
PDF_PATH = ROOT / "documentation" / "HomeStock_Phase_1_Report.pdf"
FIG_DIR = ROOT / "documentation" / "figures"
FIG_DIR.mkdir(parents=True, exist_ok=True)
SCALING_JSON = ROOT / "experiments" / "results" / "scaling_benchmark_results.json"


def extract_pdf_figures():
    doc = pymupdf.open(str(PDF_PATH))
    # Page indices are 0-based:
    # Page 14 (idx 13): Fig 1.1 Hierarchical Spatial Data Model
    # Page 26 (idx 25): Fig 3.2 Spatial Containment Validation
    # Page 36 (idx 35): Fig 5.1 Room Map Screen
    # Page 52 (idx 51): Search Inventory & Movement History screenshots
    targets = [
        (13, "fig_hierarchy.png", pymupdf.Rect(45, 50, 550, 745)),
        (25, "fig_containment.png", pymupdf.Rect(35, 45, 560, 745)),
        (35, "fig_screen_home.png", pymupdf.Rect(130, 45, 465, 735)),
        (51, "fig_screen_search_history.png", pymupdf.Rect(35, 50, 560, 625)),
    ]
    mat = pymupdf.Matrix(2.5, 2.5)
    for page_idx, fname, clip in targets:
        page = doc[page_idx]
        pix = page.get_pixmap(matrix=mat, clip=clip)
        pix.save(str(FIG_DIR / fname))
    doc.close()
    print("Extracted PDF figures.")


def draw_architecture_diagram():
    fig, ax = plt.subplots(figsize=(10, 6.8), dpi=300)
    ax.set_xlim(0, 10)
    ax.set_ylim(0, 6.8)
    ax.axis("off")

    navy = "#1A2352"
    light_blue = "#EEF2FA"
    green = "#2E7D32"
    light_green = "#E8F5E9"
    border_c = "#2C3E7A"

    def box(x, y, w, h, title, body, fc=light_blue, ec=border_c, tc=navy, title_size=9.5, body_size=7.5):
        rect = patches.FancyBboxPatch(
            (x, y), w, h,
            boxstyle="round,pad=0.06,rounding_size=0.12",
            facecolor=fc, edgecolor=ec, linewidth=1.4
        )
        ax.add_patch(rect)
        ax.text(x + w / 2, y + h - 0.24, title, ha="center", va="top",
                fontsize=title_size, fontweight="bold", color=tc)
        if body:
            ax.text(x + w / 2, y + h / 2 - 0.14, body, ha="center", va="center",
                    fontsize=body_size, color=tc, linespacing=1.3)

    # Top: Household User
    box(3.3, 6.0, 3.4, 0.65, "Household User", "Rooms • Storage Units • Items • Multi-Home",
        fc=light_green, ec=green, tc="#1B5E20")

    # Outer app container
    outer = patches.FancyBboxPatch(
        (0.25, 1.35), 9.5, 4.3,
        boxstyle="round,pad=0.06,rounding_size=0.15",
        facecolor="#FAFAFC", edgecolor=border_c, linewidth=1.2, linestyle="--"
    )
    ax.add_patch(outer)
    ax.text(0.45, 5.52, "HomeStock Flutter Application (Dart • Phase II Wired Architecture)",
            fontsize=8.5, fontweight="bold", color=navy)

    # Presentation Layer
    box(0.5, 4.45, 9.0, 0.9, "Presentation Layer (Flutter + go_router + Riverpod)",
        "Home Room Map • Boundary Capture • QR Scanner (Live Camera) • Storage Detail + QrPrintCard\n"
        "Item Detail & Move • Search • Movement History • Login/Register • Multi-Home & Backend Switch",
        fc=navy, ec=navy, tc="white", title_size=9.5, body_size=7.5)

    # Domain Layer (Pure Dart)
    ax.text(0.5, 4.24, "DOMAIN LAYER (Pure Dart — Zero Device/DB Coupling)",
            fontsize=7.5, fontweight="bold", color=navy,
            bbox=dict(facecolor="#FAFAFC", edgecolor="none", pad=1.2), zorder=5)
    box(0.5, 3.05, 2.85, 1.05, "SpatialService",
        "validateBoundary()\nPNPOLY Ray Casting O(n)\nHaversine • Area • Canvas",
        fc=navy, ec=navy, tc="white")
    box(3.58, 3.05, 2.85, 1.05, "QrIdentity",
        "HS-ST-NNNNN Generator\nJSON Payload {\"id\",\"v\"}\nTyped Validation",
        fc=navy, ec=navy, tc="white")
    box(6.65, 3.05, 2.85, 1.05, "Repository Contracts",
        "Room • Storage • Item\nMovement • Search • Auth\nSealed Result<T>",
        fc=navy, ec=navy, tc="white")

    # Data & Device Layer
    ax.text(0.5, 2.84, "DATA & HARDWARE ADAPTER LAYER (Switched via useFirebaseBackendProvider)",
            fontsize=7.5, fontweight="bold", color=navy,
            bbox=dict(facecolor="#FAFAFC", edgecolor="none", pad=1.2), zorder=5)
    box(0.5, 1.55, 2.85, 1.15, "MockDatabase (Offline)",
        "In-memory reactive streams\nMulti-home seeded\n500-item benchmark runner",
        fc=light_blue, ec=border_c, tc=navy)
    box(3.58, 1.55, 2.85, 1.15, "Device Adapters (Wired)",
        "NativeLocationService (geolocator)\nQrScannerScreen (mobile_scanner)\nQrPrintCard Label Exporter",
        fc=light_green, ec=green, tc="#1B5E20")
    box(6.65, 1.55, 2.85, 1.15, "Cloud Firestore + Auth",
        "Room • Storage • Item • Movement\nFirestoreSearchRepository\nAtomic Transactions • FirebaseAuth",
        fc=light_blue, ec=border_c, tc=navy)

    # Bottom External Systems
    box(0.5, 0.15, 2.85, 0.95, "Verification & Tooling",
        "59 Automated Tests\nScaling & Statistical Suite\nGeoJSON (RFC 7946) Export",
        fc="#F3F4F6", ec="#4B5563", tc="#1F2937")
    box(3.58, 0.15, 2.85, 0.95, "Smartphone Sensors",
        "On-Demand Single-Shot GPS\nRear Camera (QR Symbology)\nZero Background Tracking",
        fc=light_green, ec=green, tc="#1B5E20")
    box(6.65, 0.15, 2.85, 0.95, "Firebase Cloud Backend",
        "homes/rooms/storage_units\nitems & immutable movements\nOwner-only Security Rules",
        fc="#F3F4F6", ec="#4B5563", tc="#1F2937")

    # Arrows
    arrow_kw = dict(arrowstyle="-|>", color=navy, lw=1.3, mutation_scale=12)
    ax.annotate("", xy=(5.0, 5.38), xytext=(5.0, 5.98), arrowprops=arrow_kw)
    ax.annotate("", xy=(1.92, 4.12), xytext=(1.92, 4.44), arrowprops=arrow_kw)
    ax.annotate("", xy=(5.0, 4.12), xytext=(5.0, 4.44), arrowprops=arrow_kw)
    ax.annotate("", xy=(8.07, 4.12), xytext=(8.07, 4.44), arrowprops=arrow_kw)

    ax.annotate("", xy=(1.92, 2.72), xytext=(1.92, 3.04), arrowprops=arrow_kw)
    ax.annotate("", xy=(5.0, 2.72), xytext=(5.0, 3.04), arrowprops=arrow_kw)
    ax.annotate("", xy=(8.07, 2.72), xytext=(8.07, 3.04), arrowprops=arrow_kw)

    ax.annotate("", xy=(1.92, 1.12), xytext=(1.92, 1.54), arrowprops=arrow_kw)
    ax.annotate("", xy=(5.0, 1.12), xytext=(5.0, 1.54), arrowprops=dict(arrowstyle="<->", color=green, lw=1.4, mutation_scale=12))
    ax.annotate("", xy=(8.07, 1.12), xytext=(8.07, 1.54), arrowprops=dict(arrowstyle="<->", color=navy, lw=1.3, mutation_scale=12))

    plt.tight_layout(pad=0.2)
    fig.savefig(str(FIG_DIR / "fig_architecture_phase2.png"), dpi=300, bbox_inches="tight")
    plt.close(fig)
    print("Generated fig_architecture_phase2.png")


def generate_graphs():
    data = json.loads(SCALING_JSON.read_text(encoding="utf-8"))
    plt.rcParams.update({
        "font.family": "serif",
        "font.size": 10,
        "axes.titlesize": 11,
        "axes.labelsize": 10,
        "legend.fontsize": 9,
    })

    # --- Graph 1: Scaling Performance (Search vs Item Count & PNPOLY vs Vertices) ---
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(10.5, 4.0), dpi=300)

    item_counts = [12, 100, 250, 500]
    search_means = [data["search_scaling_python_ref"][str(n)]["mean_us"] for n in item_counts]
    search_sds = [data["search_scaling_python_ref"][str(n)]["sd_us"] for n in item_counts]

    ax1.errorbar(item_counts, search_means, yerr=search_sds, marker="o", color="#1A2352",
                 linewidth=2.0, capsize=4, label="HomeStock Search (Mean ± SD)")
    ax1.fill_between(item_counts,
                     [m - s for m, s in zip(search_means, search_sds)],
                     [m + s for m, s in zip(search_means, search_sds)],
                     color="#1A2352", alpha=0.12)
    ax1.set_title("(a) Hierarchical Search Latency Scaling (12–500 Items)")
    ax1.set_xlabel("Inventory Size (Number of Items)")
    ax1.set_ylabel("Mean Query Latency (µs)")
    ax1.grid(True, linestyle="--", alpha=0.4)
    ax1.legend(loc="upper left")
    for x, y in zip(item_counts, search_means):
        ax1.annotate(f"{y:.1f} µs", (x, y), textcoords="offset points", xytext=(0, 8),
                     ha="center", fontsize=8.5, fontweight="bold", color="#1A2352")

    verts = [4, 8, 16, 32]
    pip_means = [data["pip_vertex_scaling_python_ref"][str(v)]["mean_us"] for v in verts]
    pip_sds = [data["pip_vertex_scaling_python_ref"][str(v)]["sd_us"] for v in verts]

    ax2.errorbar(verts, pip_means, yerr=pip_sds, marker="s", color="#2E7D32",
                 linewidth=2.0, capsize=4, label="PNPOLY Ray Casting (Mean ± SD)")
    ax2.fill_between(verts,
                     [m - s for m, s in zip(pip_means, pip_sds)],
                     [m + s for m, s in zip(pip_means, pip_sds)],
                     color="#2E7D32", alpha=0.12)
    ax2.set_title("(b) Point-in-Polygon Latency vs. Room Polygon Vertices")
    ax2.set_xlabel("Polygon Vertices (n)")
    ax2.set_ylabel("Mean Containment Check (µs)")
    ax2.grid(True, linestyle="--", alpha=0.4)
    ax2.legend(loc="upper left")
    for x, y in zip(verts, pip_means):
        ax2.annotate(f"{y:.2f} µs", (x, y), textcoords="offset points", xytext=(0, 8),
                     ha="center", fontsize=8.5, fontweight="bold", color="#1B5E20")

    plt.tight_layout()
    fig.savefig(str(FIG_DIR / "fig_scaling.png"), dpi=300, bbox_inches="tight")
    plt.close(fig)

    # --- Graph 2: Existing System (ES) vs Proposed System (PS) Comparison ---
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(10.5, 4.0), dpi=300)

    k_vals = [row["items_in_container"] for row in data["es_vs_ps_container_move"]]
    es_writes = [row["es_record_writes"] for row in data["es_vs_ps_container_move"]]
    ps_writes = [row["ps_record_writes"] for row in data["es_vs_ps_container_move"]]

    x = np.arange(len(k_vals))
    w = 0.36
    b1 = ax1.bar(x - w / 2, es_writes, width=w, color="#C62828", alpha=0.88, label="Existing System (Flat Catalogue) — O(k)")
    b2 = ax1.bar(x + w / 2, ps_writes, width=w, color="#2E7D32", alpha=0.92, label="Proposed System (HomeStock) — O(1)")
    ax1.set_xticks(x)
    ax1.set_xticklabels([f"{k} items" for k in k_vals])
    ax1.set_title("(a) Record Writes per Container Relocation (ES vs. PS)")
    ax1.set_xlabel("Items Inside Relocated Storage Container (k)")
    ax1.set_ylabel("Required Database Record Updates")
    ax1.grid(True, axis="y", linestyle="--", alpha=0.4)
    ax1.legend(loc="upper left", fontsize=8.5)
    for bar in b1:
        ax1.text(bar.get_x() + bar.get_width() / 2, bar.get_height() + 0.8,
                 f"{int(bar.get_height())}", ha="center", va="bottom", fontsize=8.5, color="#8E0000", fontweight="bold")
    for bar in b2:
        ax1.text(bar.get_x() + bar.get_width() / 2, bar.get_height() + 0.8,
                 "1", ha="center", va="bottom", fontsize=8.5, color="#1B5E20", fontweight="bold")

    # Hardware / Tagging Cost Scaling (ES: BLE/RFID per item vs PS: Printed QR per storage unit, 10 items/unit)
    inv_sizes = [50, 100, 250, 500]
    es_ble_cost = [n * 25.0 for n in inv_sizes]      # ~$25 per BLE tracker (e.g., AirTag/Tile)
    es_rfid_cost = [300.0 + n * 2.5 for n in inv_sizes]  # Fixed reader + $2.50/active tag
    ps_qr_cost = [(n / 10.0) * 0.05 for n in inv_sizes]  # $0.05 printed paper label per storage unit

    ax2.plot(inv_sizes, es_ble_cost, marker="^", color="#C62828", linewidth=2.0, label="ES: Commercial BLE Trackers ($25/item)")
    ax2.plot(inv_sizes, es_rfid_cost, marker="s", color="#EF6C00", linewidth=2.0, label="ES: Active RFID + Reader ($300 + $2.5/item)")
    ax2.plot(inv_sizes, ps_qr_cost, marker="o", color="#2E7D32", linewidth=2.4, label="PS: HomeStock QR Labels ($0.05/unit)")
    ax2.set_yscale("log")
    ax2.set_title("(b) Estimated Deployment Hardware Cost (Log Scale)")
    ax2.set_xlabel("Total Household Items")
    ax2.set_ylabel("Estimated Hardware Cost (USD, log scale)")
    ax2.grid(True, which="both", linestyle="--", alpha=0.35)
    ax2.legend(loc="center right", fontsize=8.0, framealpha=0.95)

    plt.tight_layout()
    fig.savefig(str(FIG_DIR / "fig_es_vs_ps.png"), dpi=300, bbox_inches="tight")
    plt.close(fig)

    # --- Graph 3: Indoor GPS Noise Sensitivity Curve ---
    fig, ax = plt.subplots(figsize=(7.5, 3.8), dpi=300)
    sigmas = [r["gps_error_sigma_m"] for r in data["gps_noise_sensitivity"]]
    pass_rates = [r["containment_pass_pct"] for r in data["gps_noise_sensitivity"]]
    warn_rates = [r["false_warning_pct"] for r in data["gps_noise_sensitivity"]]

    ax.plot(sigmas, pass_rates, marker="o", color="#2E7D32", linewidth=2.2, label="Inside-Polygon Pass Rate (%)")
    ax.plot(sigmas, warn_rates, marker="D", color="#D84315", linewidth=2.2, linestyle="--", label="Soft Warning Trigger Rate (%)")
    ax.axvline(3.0, color="#6B7280", linestyle=":", linewidth=1.3)
    ax.text(3.15, 68, "Typical Indoor\nSmartphone GPS\n(3–8 m error)", fontsize=8.5, color="#374151")
    ax.set_title("Indoor GPS Error Sensitivity on a 4 m × 5 m Room (5,000 Monte Carlo Trials/Point)")
    ax.set_xlabel("Smartphone GPS Positioning Error σ (metres)")
    ax.set_ylabel("Percentage of Scans (%)")
    ax.set_ylim(-5, 108)
    ax.grid(True, linestyle="--", alpha=0.4)
    ax.legend(loc="center right")

    plt.tight_layout()
    fig.savefig(str(FIG_DIR / "fig_gps_sensitivity.png"), dpi=300, bbox_inches="tight")
    plt.close(fig)
    print("Generated all publication graphs.")


if __name__ == "__main__":
    extract_pdf_figures()
    draw_architecture_diagram()
    generate_graphs()
