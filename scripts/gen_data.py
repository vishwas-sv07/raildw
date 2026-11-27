#!/usr/bin/env python3
"""RailDW synthetic railway data generator (standard library only).

Writes header-less CSV files (Pig-friendly) plus SCHEMA.txt and gen_stats.json.
"""
import argparse
import bisect
import json
import math
import os
import random
from datetime import date, timedelta

# code, name, city, state, zone, lat, lon (coordinates are approximate)
STATIONS = [
    ("NDLS", "New Delhi", "Delhi", "Delhi", "NR", 28.6429, 77.2191),
    ("HWH", "Howrah Jn", "Kolkata", "West Bengal", "ER", 22.5839, 88.3426),
    ("CSMT", "Mumbai CSMT", "Mumbai", "Maharashtra", "CR", 18.9400, 72.8355),
    ("MAS", "Chennai Central", "Chennai", "Tamil Nadu", "SR", 13.0827, 80.2707),
    ("SBC", "KSR Bengaluru", "Bengaluru", "Karnataka", "SWR", 12.9780, 77.5660),
    ("SC", "Secunderabad Jn", "Hyderabad", "Telangana", "SCR", 17.4339, 78.5016),
    ("PUNE", "Pune Jn", "Pune", "Maharashtra", "CR", 18.5286, 73.8743),
    ("ADI", "Ahmedabad Jn", "Ahmedabad", "Gujarat", "WR", 23.0258, 72.6011),
    ("JP", "Jaipur Jn", "Jaipur", "Rajasthan", "NWR", 26.9196, 75.7878),
    ("LKO", "Lucknow NR", "Lucknow", "Uttar Pradesh", "NR", 26.8310, 80.9230),
    ("CNB", "Kanpur Central", "Kanpur", "Uttar Pradesh", "NCR", 26.4538, 80.3510),
    ("PNBE", "Patna Jn", "Patna", "Bihar", "ECR", 25.6013, 85.1376),
    ("BPL", "Bhopal Jn", "Bhopal", "Madhya Pradesh", "WCR", 23.2668, 77.4125),
    ("NGP", "Nagpur Jn", "Nagpur", "Maharashtra", "CR", 21.1520, 79.0880),
    ("BZA", "Vijayawada Jn", "Vijayawada", "Andhra Pradesh", "SCR", 16.5180, 80.6200),
    ("VSKP", "Visakhapatnam Jn", "Visakhapatnam", "Andhra Pradesh", "ECoR", 17.7231, 83.2900),
    ("TVC", "Thiruvananthapuram Central", "Thiruvananthapuram", "Kerala", "SR", 8.4875, 76.9525),
    ("ERS", "Ernakulam Jn", "Kochi", "Kerala", "SR", 9.9692, 76.2895),
    ("GHY", "Guwahati", "Guwahati", "Assam", "NFR", 26.1810, 91.7510),
    ("BBS", "Bhubaneswar", "Bhubaneswar", "Odisha", "ECoR", 20.2500, 85.8400),
    ("CDG", "Chandigarh", "Chandigarh", "Chandigarh", "NR", 30.7050, 76.8010),
    ("ASR", "Amritsar Jn", "Amritsar", "Punjab", "NR", 31.6340, 74.8737),
    ("JAT", "Jammu Tawi", "Jammu", "Jammu and Kashmir", "NR", 32.7100, 74.8700),
    ("DDN", "Dehradun", "Dehradun", "Uttarakhand", "NR", 30.3165, 78.0322),
    ("BSB", "Varanasi Jn", "Varanasi", "Uttar Pradesh", "NER", 25.3270, 82.9870),
    ("PRYJ", "Prayagraj Jn", "Prayagraj", "Uttar Pradesh", "NCR", 25.4480, 81.8330),
    ("GKP", "Gorakhpur Jn", "Gorakhpur", "Uttar Pradesh", "NER", 26.7500, 83.3800),
    ("RNC", "Ranchi Jn", "Ranchi", "Jharkhand", "SER", 23.3440, 85.3090),
    ("R", "Raipur Jn", "Raipur", "Chhattisgarh", "SECR", 21.2500, 81.6290),
    ("JBP", "Jabalpur Jn", "Jabalpur", "Madhya Pradesh", "WCR", 23.1700, 79.9500),
    ("INDB", "Indore Jn", "Indore", "Madhya Pradesh", "WR", 22.7200, 75.8700),
    ("BRC", "Vadodara Jn", "Vadodara", "Gujarat", "WR", 22.3100, 73.1800),
    ("ST", "Surat", "Surat", "Gujarat", "WR", 21.2050, 72.8410),
    ("JU", "Jodhpur Jn", "Jodhpur", "Rajasthan", "NWR", 26.2840, 73.0200),
    ("AGC", "Agra Cantt", "Agra", "Uttar Pradesh", "NCR", 27.1570, 77.9900),
    ("GWL", "Gwalior Jn", "Gwalior", "Madhya Pradesh", "NCR", 26.2180, 78.1870),
    ("MYS", "Mysuru Jn", "Mysuru", "Karnataka", "SWR", 12.3130, 76.6420),
    ("CBE", "Coimbatore Jn", "Coimbatore", "Tamil Nadu", "SR", 11.0000, 76.9670),
    ("MDU", "Madurai Jn", "Madurai", "Tamil Nadu", "SR", 9.9190, 78.1130),
    ("MAQ", "Mangaluru Central", "Mangaluru", "Karnataka", "SR", 12.8730, 74.8450),
    ("NJP", "New Jalpaiguri", "Siliguri", "West Bengal", "NFR", 26.6800, 88.4400),
    ("DHN", "Dhanbad Jn", "Dhanbad", "Jharkhand", "ECR", 23.7900, 86.4300),
    ("GAYA", "Gaya Jn", "Gaya", "Bihar", "ECR", 24.7970, 85.0000),
]

CLASSES = [
    ("1A", "First AC", 3.90),
    ("2A", "Second AC", 2.30),
    ("3A", "Third AC", 1.60),
    ("SL", "Sleeper", 0.65),
    ("CC", "AC Chair Car", 1.40),
    ("2S", "Second Sitting", 0.45),
]
RATE = {c: r for c, _, r in CLASSES}

# share, mean delay (min), seats, fare multiplier, base occupancy, classes, class weights
TYPES = {
    "Rajdhani": (0.06, 12, 1000, 1.25, 0.85, ["1A", "2A", "3A"], [0.08, 0.32, 0.60]),
    "Shatabdi": (0.06, 8, 900, 1.15, 0.80, ["CC"], [1.0]),
    "Vande Bharat": (0.08, 5, 1000, 1.30, 0.88, ["CC"], [1.0]),
    "Duronto": (0.06, 15, 1100, 1.10, 0.80, ["1A", "2A", "3A", "SL"], [0.03, 0.14, 0.38, 0.45]),
    "Superfast": (0.24, 20, 1200, 1.05, 0.75, ["2A", "3A", "SL", "2S"], [0.07, 0.25, 0.53, 0.15]),
    "Express": (0.28, 28, 1250, 1.00, 0.70, ["2A", "3A", "SL", "2S"], [0.05, 0.20, 0.55, 0.20]),
    "Mail": (0.12, 32, 1300, 1.00, 0.68, ["2A", "3A", "SL", "2S"], [0.05, 0.20, 0.55, 0.20]),
    "Passenger": (0.10, 40, 1400, 0.80, 0.60, ["SL", "2S"], [0.25, 0.75]),
}

FOG_ZONES = {"NR", "NCR", "ER", "NER", "ECR"}
MONSOON_ZONES = {"CR", "WR", "SR", "SWR"}
ZONE_DELAY = {"NR": 1.30, "NCR": 1.35, "ER": 1.20, "NER": 1.25, "ECR": 1.25}
SEASON = {1: 1.05, 2: 0.90, 3: 0.95, 4: 1.05, 5: 1.25, 6: 1.20,
          7: 0.90, 8: 0.95, 9: 0.95, 10: 1.30, 11: 1.15, 12: 1.20}
FESTIVALS = {
    date(2025, 1, 14): "Makar Sankranti", date(2025, 1, 26): "Republic Day",
    date(2025, 3, 14): "Holi", date(2025, 3, 31): "Eid",
    date(2025, 8, 9): "Raksha Bandhan", date(2025, 8, 15): "Independence Day",
    date(2025, 8, 27): "Ganesh Chaturthi", date(2025, 10, 2): "Dussehra",
    date(2025, 10, 20): "Diwali", date(2025, 10, 28): "Chhath Puja",
    date(2025, 12, 25): "Christmas",
}
HOUR_W = {5: 2, 6: 4, 7: 4, 8: 3, 9: 2, 10: 2, 11: 1, 12: 1, 13: 1, 14: 1,
          15: 1, 16: 2, 17: 3, 18: 4, 19: 4, 20: 3, 21: 4, 22: 4, 23: 2}
AGE = [("0-17", 0.08), ("18-30", 0.34), ("31-45", 0.30), ("46-60", 0.18), ("60+", 0.10)]
BAD_DATES = ["2025-02-30", "31/13/2025", "N/A", "2025-13-01", "0000-00-00"]


def hav(a, b):
    p1, p2 = math.radians(a[5]), math.radians(b[5])
    dl = math.radians(b[6] - a[6])
    h = math.sin((p2 - p1) / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * 6371.0 * math.asin(math.sqrt(h))


def cum(ws):
    out, s = [], 0.0
    for w in ws:
        s += w
        out.append(s)
    return out


def pick(cw):
    return bisect.bisect_left(cw, random.random() * cw[-1])


def main():
    ap = argparse.ArgumentParser(description="RailDW synthetic data generator")
    ap.add_argument("--bookings", type=int, default=100000)
    ap.add_argument("--trains", type=int, default=100)
    ap.add_argument("--out", default="raw")
    ap.add_argument("--seed", type=int, default=42)
    a = ap.parse_args()

    random.seed(a.seed)
    out = os.path.expanduser(a.out)
    os.makedirs(out, exist_ok=True)
    st = {k: 0 for k in [
        "runs_total", "runs_null_delay", "runs_sentinel_delay", "runs_extreme_delay",
        "runs_duplicates", "runs_blank_train_no", "runs_cancel_flag_nonstandard",
        "bookings_total", "bookings_duplicates", "bookings_null_fare",
        "bookings_bad_fare", "bookings_bad_date", "bookings_messy_station",
        "bookings_bad_class", "bookings_blank_age", "bookings_blank_pnr"]}

    days = [date(2025, 1, 1) + timedelta(i) for i in range(365)]
    fest_window = set()
    for f in FESTIVALS:
        for k in range(3):
            fest_window.add(f - timedelta(k))
    dw = []
    for d in days:
        w = SEASON[d.month]
        if d.weekday() in (4, 6):
            w *= 1.15
        if d in fest_window:
            w *= 1.4
        dw.append(w)

    # stations, classes, calendar
    with open(os.path.join(out, "stations.csv"), "w") as f:
        for s in STATIONS:
            f.write(",".join(str(x) for x in s) + "\n")
    with open(os.path.join(out, "classes.csv"), "w") as f:
        for c in CLASSES:
            f.write(",".join(str(x) for x in c) + "\n")
    with open(os.path.join(out, "calendar.csv"), "w") as f:
        for d in days:
            name = FESTIVALS.get(d, "")
            f.write(f"{d.isoformat()},{1 if name else 0},{name}\n")

    # routes and trains
    pairs = [(i, j) for i in range(len(STATIONS)) for j in range(i + 1, len(STATIONS))]
    routes = random.sample(pairs, max(20, a.trains // 4))
    nos = random.sample(range(10001, 99999), a.trains)
    tnames = list(TYPES)
    tshare = [TYPES[n][0] for n in tnames]
    trains = []
    for no in nos:
        i, j = random.choice(routes)
        if random.random() < 0.5:
            i, j = j, i
        s, d = STATIONS[i], STATIONS[j]
        dist = max(150, int(hav(s, d) * 1.3))
        tt = random.choices(tnames, weights=tshare)[0]
        if dist < 400 and tt in ("Rajdhani", "Duronto"):
            tt = "Superfast"
        hour = random.choices(list(HOUR_W), weights=list(HOUR_W.values()))[0]
        trains.append(dict(no=no, name=f"{s[2]} {d[2]} {tt}", type=tt, src=s[0], dst=d[0],
                           zone=s[4], dist=dist, hour=hour,
                           rel=random.lognormvariate(0, 0.4), pop=random.paretovariate(1.6)))
    with open(os.path.join(out, "trains.csv"), "w") as f:
        for t in trains:
            f.write(f"{t['no']},{t['name']},{t['type']},{t['src']},{t['dst']},"
                    f"{t['zone']},{t['dist']},{t['hour']}\n")

    # train runs
    with open(os.path.join(out, "train_runs.csv"), "w") as f:
        buf = []
        for t in trains:
            tp = TYPES[t["type"]]
            mean0 = tp[1] * t["rel"] * ZONE_DELAY.get(t["zone"], 1.0)
            for d in days:
                m = d.month
                fog = m in (12, 1) and t["zone"] in FOG_ZONES
                mon = m in (7, 8) and t["zone"] in MONSOON_ZONES
                mean = mean0 * (1.9 if fog else 1.0) * (1.35 if mon else 1.0)
                pc = 0.012 * (2.5 if fog else 1.0) * (1.8 if mon else 1.0)
                if random.random() < pc:
                    canc, dep, arr = 1, 0, 0
                else:
                    canc = 0
                    dep = 0 if random.random() < 0.25 else int(min(random.expovariate(1 / mean), 480))
                    arr = max(0, int(dep * 0.85 + random.gauss(4, 12)))
                occ = tp[4] * SEASON[m] * (1.12 if d in fest_window else 1.0) + random.gauss(0, 0.07)
                occ = min(1.0, max(0.15, occ))
                booked = int(tp[2] * occ)
                dep_s, arr_s, tno, canc_s = str(dep), str(arr), str(t["no"]), str(canc)
                dup = False
                r = random.random()
                if r < 0.010:
                    dep_s = ""
                    st["runs_null_delay"] += 1
                elif r < 0.015:
                    dep_s = "-999"
                    st["runs_sentinel_delay"] += 1
                elif r < 0.017:
                    dep_s = str(random.randint(2000, 9999))
                    st["runs_extreme_delay"] += 1
                elif r < 0.027:
                    dup = True
                    st["runs_duplicates"] += 1
                elif r < 0.030:
                    tno = ""
                    st["runs_blank_train_no"] += 1
                if random.random() < 0.03:
                    canc_s = random.choice(["Y", "yes", "true"] if canc else ["N", "no", "false"])
                    st["runs_cancel_flag_nonstandard"] += 1
                line = f"{t['no']}-{d.strftime('%Y%m%d')},{d.isoformat()},{tno},{dep_s},{arr_s},{canc_s},{tp[2]},{booked}"
                buf.append(line)
                if dup:
                    buf.append(line)
                st["runs_total"] += 1
            f.write("\n".join(buf) + "\n")
            buf = []

    # bookings
    tw = cum([t["pop"] for t in trains])
    dwc = cum(dw)
    tcls = {n: (v[5], cum(v[6])) for n, v in TYPES.items()}
    agec = cum([w for _, w in AGE])
    with open(os.path.join(out, "bookings.csv"), "w") as f:
        done = 0
        while done < a.bookings:
            k = min(100000, a.bookings - done)
            ti = random.choices(range(len(trains)), cum_weights=tw, k=k)
            di = random.choices(range(len(days)), cum_weights=dwc, k=k)
            lines = []
            for n in range(k):
                i = done + n
                t = trains[ti[n]]
                d = days[di[n]]
                tp = TYPES[t["type"]]
                codes, cw = tcls[t["type"]]
                cls = codes[pick(cw)]
                fare = max(40, int(round(t["dist"] * RATE[cls] * tp[3] * random.uniform(0.92, 1.12))))
                age = AGE[pick(agec)][0]
                rs = random.random()
                status = "CNF" if rs < 0.80 else "WL" if rs < 0.90 else "RAC" if rs < 0.96 else "CAN"
                pnr = str(2000000000 + i * 7 + random.randint(0, 6))
                bdate = (d - timedelta(days=random.randint(1, 120))).isoformat()
                jd, frm, to, fare_s, cls_s, age_s = d.isoformat(), t["src"], t["dst"], str(fare), cls, age
                dup = False
                r = random.random()
                if r < 0.015:
                    dup = True
                    st["bookings_duplicates"] += 1
                elif r < 0.025:
                    fare_s = ""
                    st["bookings_null_fare"] += 1
                elif r < 0.030:
                    fare_s = str(-fare) if random.random() < 0.5 else "0"
                    st["bookings_bad_fare"] += 1
                elif r < 0.037:
                    jd = random.choice(BAD_DATES)
                    st["bookings_bad_date"] += 1
                elif r < 0.047:
                    frm = random.choice([frm.lower(), frm + " ", " " + frm])
                    st["bookings_messy_station"] += 1
                elif r < 0.050:
                    cls_s = "XX"
                    st["bookings_bad_class"] += 1
                elif r < 0.070:
                    age_s = ""
                    st["bookings_blank_age"] += 1
                elif r < 0.072:
                    pnr = ""
                    st["bookings_blank_pnr"] += 1
                line = f"{pnr},{bdate},{jd},{t['no']},{cls_s},{frm},{to},{fare_s},{age_s},{status}"
                lines.append(line)
                if dup:
                    lines.append(line)
            f.write("\n".join(lines) + "\n")
            done += k
            st["bookings_total"] = done
            print(f"  bookings written: {done:,}", flush=True)

    with open(os.path.join(out, "SCHEMA.txt"), "w") as f:
        f.write(
            "stations.csv   : station_code,station_name,city,state,zone,latitude,longitude\n"
            "classes.csv    : class_code,class_name,fare_per_km\n"
            "calendar.csv   : date,is_festival,festival_name\n"
            "trains.csv     : train_no,train_name,train_type,source,destination,zone,distance_km,dep_hour\n"
            "train_runs.csv : run_id,run_date,train_no,dep_delay_min,arr_delay_min,cancelled,seats_total,seats_booked\n"
            "bookings.csv   : pnr,booking_date,journey_date,train_no,class_code,from_station,to_station,fare,age_group,status\n"
            "All files are header-less, comma-separated. Dates are YYYY-MM-DD (some deliberately invalid).\n")
    with open(os.path.join(out, "gen_stats.json"), "w") as f:
        json.dump(st, f, indent=2)
    print("Done. Output folder:", out)
    print(json.dumps(st, indent=2))


if __name__ == "__main__":
    main()
