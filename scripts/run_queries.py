"""
Run every analysis query in sql/ against data/panel.db and save the results.

For each sql/NN_name.sql (except 00_schema.sql) this writes
  results/NN_name.csv   - full result set
  results/NN_name.md    - the same result as a Markdown table
and, with --update-readme, pastes each Markdown table into README.md
between the markers <!-- result:NN_name --> and <!-- /result -->.

Standard library only.

Usage:
  python scripts/generate_data.py          # build the database first
  python scripts/run_queries.py --update-readme
"""

from __future__ import annotations

import csv
import re
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DB = ROOT / "data" / "panel.db"
SQL_DIR = ROOT / "sql"
OUT = ROOT / "results"


def fmt(v) -> str:
    if v is None:
        return "–"
    if isinstance(v, float):
        return f"{v:,.2f}".rstrip("0").rstrip(".") if abs(v) < 1e6 else f"{v:,.0f}"
    if isinstance(v, int):
        return f"{v:,d}"
    return str(v)


def to_markdown(cols, rows) -> str:
    lines = ["| " + " | ".join(cols) + " |",
             "|" + "|".join("---" for _ in cols) + "|"]
    lines += ["| " + " | ".join(fmt(v) for v in r) + " |" for r in rows]
    return "\n".join(lines)


def main() -> None:
    if not DB.exists():
        sys.exit("data/panel.db not found - run scripts/generate_data.py first")
    OUT.mkdir(exist_ok=True)
    con = sqlite3.connect(DB)
    tables = {}
    for path in sorted(SQL_DIR.glob("[0-9][0-9]_*.sql")):
        if path.name.startswith("00_"):
            continue
        cur = con.execute(path.read_text())
        cols = [d[0] for d in cur.description]
        rows = cur.fetchall()
        with open(OUT / f"{path.stem}.csv", "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(cols)
            w.writerows(rows)
        md = to_markdown(cols, rows)
        (OUT / f"{path.stem}.md").write_text(md + "\n")
        tables[path.stem] = md
        print(f"\n## {path.stem}  ({len(rows)} rows)\n{md}")
    con.close()

    if "--update-readme" in sys.argv:
        readme = ROOT / "README.md"
        text = readme.read_text()
        for stem, md in tables.items():
            pattern = re.compile(rf"(<!-- result:{stem} -->\n)(.*?)(<!-- /result -->)", re.S)
            text = pattern.sub(lambda m: m.group(1) + md + "\n" + m.group(3), text)
        readme.write_text(text)
        print("\nREADME.md result tables updated")


if __name__ == "__main__":
    main()
