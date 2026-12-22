"""
Generate the SYNTHETIC Lakeshore Audience Panel database (data/panel.db).

Nothing here is real company or panelist data. The simulation is built so
that realistic retention patterns exist in the data for the SQL to find:

* early-tenure churn is higher than later churn
* recruitment channel, device type and age band change dropout risk
* missed reporting weeks are a leading indicator of dropout
* a quarterly loyalty bonus only reduces dropout for panelists whose
  reporting has already slipped; for highly compliant panelists it is
  money spent without a retention effect

Standard library only (sqlite3 + random), fixed seed, so every run
produces the same database.

Usage:  python scripts/generate_data.py
"""

from __future__ import annotations

import random
import sqlite3
from datetime import date, timedelta
from pathlib import Path

SEED = 42
N_PANELISTS = 6000
FIRST_RECRUIT = date(2023, 1, 2)   # Monday
RECRUIT_WEEKS = 104                # recruitment runs through Dec 2024
CUTOFF = date(2025, 6, 30)         # data cut-off (first day NOT observed)

ROOT = Path(__file__).resolve().parents[1]
DB_PATH = ROOT / "data" / "panel.db"
SCHEMA = ROOT / "sql" / "00_schema.sql"

REGIONS = [
    (1, "Toronto", "ON", 0.30),
    (2, "Ottawa", "ON", 0.10),
    (3, "Montreal", "QC", 0.18),
    (4, "Vancouver", "BC", 0.15),
    (5, "Calgary", "AB", 0.11),
    (6, "Winnipeg", "MB", 0.08),
    (7, "Halifax", "NS", 0.08),
]
AGE_BANDS = {"18-24": 0.12, "25-34": 0.22, "35-44": 0.22, "45-54": 0.18, "55-64": 0.14, "65+": 0.12}
HH_SIZES = {1: 0.28, 2: 0.34, 3: 0.16, 4: 0.14, 5: 0.08}
CHANNELS = {"Phone": 0.30, "Mail": 0.20, "Online": 0.35, "Referral": 0.15}
DEVICES = {"Meter": 0.45, "App": 0.35, "Diary": 0.20}

# Weekly dropout hazard multipliers
BASE_HAZARD = 0.0085
M_CHANNEL = {"Phone": 1.0, "Mail": 0.9, "Online": 1.6, "Referral": 0.6}
M_DEVICE = {"Meter": 0.75, "App": 1.1, "Diary": 1.6}
M_AGE = {"18-24": 1.6, "25-34": 1.25, "35-44": 1.0, "45-54": 0.9, "55-64": 0.8, "65+": 0.75}
M_HH = {1: 1.2, 2: 1.0, 3: 0.95, 4: 0.9, 5: 0.9}

# Weekly probability of reporting
P_REPORT_DEVICE = {"Meter": 0.95, "App": 0.88, "Diary": 0.80}

EXIT_REASONS = ["Lost interest", "Too much effort", "Privacy concern",
                "Equipment problems", "Moved", "Incentive too low"]


def weighted(rng: random.Random, options: dict):
    keys = list(options)
    return rng.choices(keys, weights=[options[k] for k in keys], k=1)[0]


def tenure_multiplier(week: int) -> float:
    if week <= 8:
        return 1.8          # onboarding is the riskiest period
    if week <= 26:
        return 1.1
    return 0.85


def pick_exit_reason(rng: random.Random, device: str, streak: int) -> str:
    w = [1.0, 1.0, 0.5, 0.6, 0.6, 0.7]
    if device == "Diary":
        w[1] += 1.5
    if device == "Meter":
        w[3] += 0.9
    if streak >= 2:
        w[0] += 1.5
    return rng.choices(EXIT_REASONS, weights=w, k=1)[0]


def main() -> None:
    rng = random.Random(SEED)
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    if DB_PATH.exists():
        DB_PATH.unlink()

    con = sqlite3.connect(DB_PATH)
    con.executescript(SCHEMA.read_text())
    con.executemany("INSERT INTO regions VALUES (?,?,?)", [r[:3] for r in REGIONS])

    region_ids = {r[0]: r[3] for r in REGIONS}
    panelists, reports, payments, contacts = [], [], [], []
    pay_id = contact_id = 0

    # Recruitment ramps up slightly over time
    week_weights = [1.0 + 0.5 * i / RECRUIT_WEEKS for i in range(RECRUIT_WEEKS)]

    for pid in range(1, N_PANELISTS + 1):
        recruit = FIRST_RECRUIT + timedelta(weeks=rng.choices(range(RECRUIT_WEEKS), weights=week_weights)[0])
        region = weighted(rng, region_ids)
        age = weighted(rng, AGE_BANDS)
        hh = weighted(rng, HH_SIZES)
        channel = weighted(rng, CHANNELS)
        device = weighted(rng, DEVICES)
        in_bonus_program = rng.random() < 0.5          # hidden flag
        diligence = rng.gauss(0, 0.05)                 # hidden personal trait

        base_h = BASE_HAZARD * M_CHANNEL[channel] * M_DEVICE[device] * M_AGE[age] * M_HH[hh]
        base_p = P_REPORT_DEVICE[device] + diligence - (0.05 if age == "18-24" else 0.0)

        history: list[int] = []
        streak = 0
        last_reactivation = -99
        reactivation_boost = 0.0
        exit_date = exit_reason = None
        pending_contacts = 0
        week = 0

        while True:
            week += 1
            ws = recruit + timedelta(weeks=week - 1)
            if ws >= CUTOFF:
                break

            recent = history[-8:]
            compliance = sum(recent) / len(recent) if recent else 1.0

            # ---- dropout check at the start of the week -------------------
            h = base_h * tenure_multiplier(week) * (1 + 1.2 * min(streak, 4))
            if in_bonus_program and week > 27 and compliance < 0.75:
                h *= 0.40           # bonus only helps panelists who are slipping
            if rng.random() < h:
                exit_date = ws
                exit_reason = pick_exit_reason(rng, device, streak)
                # struggling panelists often call support before leaving
                for k in range(1, 5):
                    if rng.random() < 0.18:
                        contact_id += 1
                        cd = ws - timedelta(days=7 * k - rng.randint(0, 6))
                        if cd >= recruit:
                            reason = {"Equipment problems": "Equipment issue",
                                      "Privacy concern": "Privacy question",
                                      "Incentive too low": "Payment query",
                                      "Moved": "Change of address"}.get(exit_reason, "General enquiry")
                            contacts.append((contact_id, pid, cd.isoformat(), reason))
                break

            # ---- weekly report -------------------------------------------
            p = base_p - (0.15 if history and history[-1] == 0 else 0.0) + reactivation_boost
            p = max(0.2, min(0.99, p))
            reported = 1 if rng.random() < p else 0
            reactivation_boost = 0.0
            minutes = int(max(60, rng.gauss(1100, 300) * (0.8 + 0.1 * hh))) if reported else 0
            reports.append((pid, ws.isoformat(), week, reported, minutes))
            history.append(reported)
            streak = 0 if reported else streak + 1

            pay_day = (ws + timedelta(days=6)).isoformat()
            # Monthly incentive: every 4 weeks if 3 of last 4 weeks reported
            if week % 4 == 0 and sum(history[-4:]) >= 3:
                pay_id += 1
                payments.append((pay_id, pid, pay_day, "Monthly", 10.0))
            # Loyalty bonus: weeks 27, 40, 53, ... for everyone in the program,
            # whatever their reporting record (this is the inefficiency to find)
            if in_bonus_program and week >= 27 and (week - 27) % 13 == 0:
                pay_id += 1
                payments.append((pay_id, pid, pay_day, "Loyalty Bonus", 25.0))
            # Reactivation nudge after two missed weeks in a row
            if streak == 2 and week - last_reactivation >= 8:
                pay_id += 1
                payments.append((pay_id, pid, pay_day, "Reactivation", 15.0))
                last_reactivation = week
                reactivation_boost = 0.10
            # Background support contacts
            if rng.random() < 0.004:
                contact_id += 1
                contacts.append((contact_id, pid, (ws + timedelta(days=rng.randint(0, 6))).isoformat(),
                                 rng.choice(["General enquiry", "Payment query", "Equipment issue"])))

        panelists.append((pid, recruit.isoformat(), region, age, hh, channel, device,
                          exit_date.isoformat() if exit_date else None, exit_reason))

    con.executemany("INSERT INTO panelists VALUES (?,?,?,?,?,?,?,?,?)", panelists)
    con.executemany("INSERT INTO weekly_reports VALUES (?,?,?,?,?)", reports)
    con.executemany("INSERT INTO incentive_payments VALUES (?,?,?,?,?)", payments)
    con.executemany("INSERT INTO support_contacts VALUES (?,?,?,?)", contacts)
    con.commit()

    for t in ["regions", "panelists", "weekly_reports", "incentive_payments", "support_contacts"]:
        n = con.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0]
        print(f"{t:20s} {n:>8,d} rows")
    con.close()
    print(f"Wrote {DB_PATH.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
