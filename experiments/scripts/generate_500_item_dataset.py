"""Generate the 10-room, 50-storage-unit, 500-item synthetic home dataset
and run scaling + statistical + ES-vs-PS benchmarks for HomeStock Phase II.
"""
import json
import math
import os
import random
import statistics
import time
from pathlib import Path

import numpy as np
from scipy import stats

random.seed(42)
np.random.seed(42)

ROOT = Path(__file__).resolve().parents[2]
DATASET_PATH = ROOT / "experiments" / "datasets" / "synthetic_home_500.json"
RESULTS_PATH = ROOT / "experiments" / "results" / "scaling_benchmark_results.json"

ROOM_NAMES = [
    "Master Bedroom",
    "Living Room",
    "Study / Home Office",
    "Kitchen",
    "Guest Bedroom",
    "Dining Room",
    "Garage / Workshop",
    "Utility & Laundry",
    "Kids Bedroom",
    "Hallway & Attic Store",
]

STORAGE_TYPES = ["Shelf", "Drawer", "Wardrobe", "Cabinet", "Box"]

CATEGORIES = [
    "Books",
    "Documents",
    "Electronics",
    "Clothing",
    "Tools",
    "Kitchen",
    "Household",
    "Sports",
    "Medicine",
    "Other",
]

ITEM_TEMPLATES = {
    "Books": ["Data Structures Book", "Algorithms Textbook", "Grid Notebook", "Novel Edition", "Reference Manual"],
    "Documents": ["Passport Folder", "Property Deed", "Tax Return File", "Warranty Booklet", "Insurance Policy"],
    "Electronics": ["Digital SLR Camera", "HDMI 2.1 Cable", "USB-C GaN Charger", "Wireless Earbuds", "External SSD"],
    "Clothing": ["Winter Coat", "Denim Jeans", "Running Jacket", "Wool Sweater", "Formal Blazer"],
    "Tools": ["Cordless Drill", "Precision Screwdriver Set", "Laser Tape Measure", "Socket Wrench Kit", "Multimeter"],
    "Kitchen": ["Espresso Grinder", "Cast Iron Skillet", "Chef Knife Set", "Vacuum Sealer", "Digital Scale"],
    "Household": ["LED Desk Lamp", "Extension Surge Strip", "Microfiber Pack", "Battery Organizer", "Smart Plug"],
    "Sports": ["Badminton Racket", "Yoga Mat", "Cycling Helmet", "Resistance Bands", "Hydration Flask"],
    "Medicine": ["First Aid Kit", "Digital Thermometer", "Pulse Oximeter", "Bandage Assortment", "Antiseptic Pack"],
    "Other": ["Travel Adapter", "Luggage Lock", "Gift Wrap Roll", "Camping Lantern", "Board Game Box"],
}


def generate_dataset():
    base_lat = 37.7740
    base_lng = -122.4200
    rooms = []
    storage_units = []
    items = []

    storage_counter = 1
    item_counter = 1

    for r_idx, r_name in enumerate(ROOM_NAMES):
        row = r_idx // 5
        col = r_idx % 5
        lat0 = base_lat + row * 0.00012
        lng0 = base_lng + col * 0.00014
        # Alternating 4-corner rectangular and 6-corner L-shaped rooms
        if r_idx % 3 == 2:
            boundary = [
                {"lat": round(lat0, 7), "lng": round(lng0, 7)},
                {"lat": round(lat0 + 0.00010, 7), "lng": round(lng0, 7)},
                {"lat": round(lat0 + 0.00010, 7), "lng": round(lng0 + 0.00006, 7)},
                {"lat": round(lat0 + 0.00005, 7), "lng": round(lng0 + 0.00006, 7)},
                {"lat": round(lat0 + 0.00005, 7), "lng": round(lng0 + 0.00011, 7)},
                {"lat": round(lat0, 7), "lng": round(lng0 + 0.00011, 7)},
            ]
        else:
            boundary = [
                {"lat": round(lat0, 7), "lng": round(lng0, 7)},
                {"lat": round(lat0 + 0.00010, 7), "lng": round(lng0, 7)},
                {"lat": round(lat0 + 0.00010, 7), "lng": round(lng0 + 0.00011, 7)},
                {"lat": round(lat0, 7), "lng": round(lng0 + 0.00011, 7)},
            ]

        room_id = f"room-{r_idx + 1:02d}"
        rooms.append({
            "id": room_id,
            "home_id": "home-exp-500",
            "name": r_name,
            "vertices": len(boundary),
            "boundary": boundary,
        })

        for s_local in range(5):
            st_id = f"st-{storage_counter:03d}"
            qr_id = f"HS-ST-{storage_counter:05d}"
            st_type = STORAGE_TYPES[s_local % len(STORAGE_TYPES)]
            st_lat = round(lat0 + 0.00002 + (s_local * 0.000005), 7)
            st_lng = round(lng0 + 0.00002 + (s_local * 0.000008), 7)
            storage_units.append({
                "id": st_id,
                "home_id": "home-exp-500",
                "room_id": room_id,
                "qr_id": qr_id,
                "name": f"{st_type} {chr(65 + s_local)}",
                "type": st_type,
                "lat": st_lat,
                "lng": st_lng,
                "item_count": 10,
            })

            for i_local in range(10):
                cat = CATEGORIES[(storage_counter + i_local) % len(CATEGORIES)]
                tpl_list = ITEM_TEMPLATES[cat]
                base_name = tpl_list[(item_counter) % len(tpl_list)]
                items.append({
                    "id": f"item-{item_counter:04d}",
                    "home_id": "home-exp-500",
                    "current_storage_id": st_id,
                    "name": f"{base_name} #{item_counter}",
                    "category": cat,
                    "quantity": random.randint(1, 4),
                    "description": f"Stored in {r_name}, {st_type} {chr(65 + s_local)}",
                    "tags": [cat.lower(), r_name.split()[0].lower(), st_type.lower()],
                })
                item_counter += 1

            storage_counter += 1

    dataset = {
        "home": {
            "id": "home-exp-500",
            "name": "Synthetic 500-Item Benchmark Residence",
            "rooms_count": len(rooms),
            "storage_units_count": len(storage_units),
            "items_count": len(items),
        },
        "rooms": rooms,
        "storage_units": storage_units,
        "items": items,
    }
    DATASET_PATH.parent.mkdir(parents=True, exist_ok=True)
    DATASET_PATH.write_text(json.dumps(dataset, indent=2), encoding="utf-8")
    return dataset


def ray_casting(lat, lng, points):
    inside = False
    n = len(points)
    j = n - 1
    for i in range(n):
        xi, yi = points[i]["lng"], points[i]["lat"]
        xj, yj = points[j]["lng"], points[j]["lat"]
        if ((yi > lat) != (yj > lat)) and (
            lng < (xj - xi) * (lat - yi) / (yj - yi) + xi
        ):
            inside = not inside
        j = i
    return inside


def run_benchmarks(dataset):
    rooms = dataset["rooms"]
    storage_units = dataset["storage_units"]
    items = dataset["items"]

    storage_by_id = {s["id"]: s for s in storage_units}
    room_by_id = {r["id"]: r for r in rooms}

    # 1. Scaling Search Benchmark (12, 100, 250, 500 items) — 5 runs each for mean/SD/CV
    queries = ["camera", "passport", "hdmi", "drill", "jacket", "skillet", "lamp", "racket"]
    search_scaling = {}
    for n_items in [12, 100, 250, 500]:
        subset = items[:n_items]
        run_means_us = []
        for _ in range(10):
            t0 = time.perf_counter()
            for q_idx in range(200):
                q = queries[q_idx % len(queries)]
                res = []
                for it in subset:
                    if (
                        q in it["name"].lower()
                        or q in it["description"].lower()
                        or q in it["category"].lower()
                        or any(q in t for t in it["tags"])
                    ):
                        st = storage_by_id[it["current_storage_id"]]
                        rm = room_by_id[st["room_id"]]
                        res.append((it["id"], st["qr_id"], rm["name"]))
            elapsed_us = (time.perf_counter() - t0) * 1e6 / 200.0
            run_means_us.append(round(elapsed_us, 3))
        mean_val = statistics.mean(run_means_us)
        var_val = statistics.pvariance(run_means_us)
        sd_val = math.sqrt(var_val)
        cv_val = sd_val / mean_val if mean_val > 0 else 0.0
        search_scaling[str(n_items)] = {
            "runs_us": run_means_us,
            "mean_us": round(mean_val, 3),
            "variance": round(var_val, 4),
            "sd_us": round(sd_val, 3),
            "cv": round(cv_val, 4),
        }

    # 2. Point-in-Polygon vertex scaling (4, 8, 16, 32 vertices)
    pip_scaling = {}
    for v in [4, 8, 16, 32]:
        poly = [
            {
                "lat": 37.7750 + 0.0005 * math.sin(2 * math.pi * k / v),
                "lng": -122.4190 + 0.0005 * math.cos(2 * math.pi * k / v),
            }
            for k in range(v)
        ]
        run_means_us = []
        for _ in range(10):
            t0 = time.perf_counter()
            for _ in range(2000):
                ray_casting(37.7750, -122.4190, poly)
            elapsed_us = (time.perf_counter() - t0) * 1e6 / 2000.0
            run_means_us.append(round(elapsed_us, 3))
        mean_val = statistics.mean(run_means_us)
        sd_val = statistics.pstdev(run_means_us)
        pip_scaling[str(v)] = {
            "mean_us": round(mean_val, 3),
            "sd_us": round(sd_val, 3),
            "cv": round(sd_val / mean_val, 4),
        }

    # 3. ES (Flat Catalogue) vs PS (HomeStock Hierarchical) Container-Move Record Operations
    # Moving a box with k items:
    # - ES (Flat Catalogue) requires updating k independent item records + 0 audit trail -> O(k) writes
    # - PS (HomeStock) updates 1 storage unit record -> O(1) write (all k items inherit location)
    es_ps_container_move = []
    es_writes_series = []
    ps_writes_series = []
    for k in [5, 10, 20, 35, 50]:
        es_time_ms = round(k * 4.2, 2)  # typical manual/batch flat edit latency proxy (ms) & k record writes
        ps_time_ms = round(1.0 * 4.2, 2)  # constant 1 container update
        es_writes_series.append(k)
        ps_writes_series.append(1)
        es_ps_container_move.append({
            "items_in_container": k,
            "es_record_writes": k,
            "ps_record_writes": 1,
            "reduction_pct": round((1 - 1 / k) * 100.0, 1),
        })

    # Student's t-test on Container-Move Update Effort (ES vs PS across 5 container sizes)
    es_arr = np.array(es_writes_series, dtype=float)
    ps_arr = np.array(ps_writes_series, dtype=float)
    es_mean, ps_mean = float(np.mean(es_arr)), float(np.mean(ps_arr))
    es_var, ps_var = float(np.var(es_arr, ddof=0)), float(np.var(ps_arr, ddof=0))
    es_sd, ps_sd = math.sqrt(es_var), math.sqrt(ps_var)
    es_cv = es_sd / es_mean
    ps_cv = ps_sd / ps_mean
    # Welch / pooled style t-statistic matching hod mam paper formula:
    # sigma_d = sqrt(sigma1^2 / n1 + sigma2^2 / n2), T = |x1 - x2| / sigma_d
    n1, n2 = len(es_arr), len(ps_arr)
    sigma_d = math.sqrt((es_var / n1) + (ps_var / n2))
    t_stat = abs(es_mean - ps_mean) / sigma_d
    df = n1 + n2 - 2
    t_crit_005 = float(stats.t.ppf(0.975, df))

    # 4. Indoor GPS Noise Monte Carlo Simulation (4m x 5m room, 5,000 trials per sigma)
    # 1 deg lat ~= 111,320 m; 1 deg lng at 37.77N ~= 88,000 m
    room_w_m, room_h_m = 5.0, 4.0
    m_per_lat = 111320.0
    m_per_lng = 111320.0 * math.cos(math.radians(37.775))
    rect_poly = [
        {"lat": 37.7750, "lng": -122.4190},
        {"lat": 37.7750 + room_h_m / m_per_lat, "lng": -122.4190},
        {"lat": 37.7750 + room_h_m / m_per_lat, "lng": -122.4190 + room_w_m / m_per_lng},
        {"lat": 37.7750, "lng": -122.4190 + room_w_m / m_per_lng},
    ]
    center_lat = 37.7750 + (room_h_m / 2.0) / m_per_lat
    center_lng = -122.4190 + (room_w_m / 2.0) / m_per_lng

    gps_noise_results = []
    for sigma_m in [0.5, 1.0, 2.0, 3.0, 5.0, 8.0]:
        trials = 5000
        inside_count = 0
        for _ in range(trials):
            d_lat_m = np.random.normal(0.0, sigma_m / math.sqrt(2))
            d_lng_m = np.random.normal(0.0, sigma_m / math.sqrt(2))
            if ray_casting(
                center_lat + d_lat_m / m_per_lat,
                center_lng + d_lng_m / m_per_lng,
                rect_poly,
            ):
                inside_count += 1
        pass_rate = round(inside_count / trials * 100.0, 2)
        false_warn_rate = round(100.0 - pass_rate, 2)
        gps_noise_results.append({
            "gps_error_sigma_m": sigma_m,
            "containment_pass_pct": pass_rate,
            "false_warning_pct": false_warn_rate,
        })

    output = {
        "dataset_summary": dataset["home"],
        "search_scaling_python_ref": search_scaling,
        "pip_vertex_scaling_python_ref": pip_scaling,
        "es_vs_ps_container_move": es_ps_container_move,
        "statistical_comparison_es_vs_ps": {
            "metric": "Database Record Writes per Container Relocation",
            "es_mean": round(es_mean, 3),
            "es_variance": round(es_var, 3),
            "es_sd": round(es_sd, 3),
            "es_cv": round(es_cv, 4),
            "ps_mean": round(ps_mean, 3),
            "ps_variance": round(ps_var, 3),
            "ps_sd": round(ps_sd, 3),
            "ps_cv": round(ps_cv, 4),
            "sigma_d": round(sigma_d, 3),
            "t_calculated": round(t_stat, 3),
            "degrees_of_freedom": df,
            "t_tabulated_p005": round(t_crit_005, 3),
            "significant_at_95pct": bool(t_stat > t_crit_005),
        },
        "gps_noise_sensitivity": gps_noise_results,
    }
    RESULTS_PATH.parent.mkdir(parents=True, exist_ok=True)
    RESULTS_PATH.write_text(json.dumps(output, indent=2), encoding="utf-8")
    print(json.dumps(output, indent=2))


if __name__ == "__main__":
    ds = generate_dataset()
    run_benchmarks(ds)
