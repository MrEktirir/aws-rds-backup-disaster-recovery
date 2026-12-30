"""Compare two OMDRS reports, ignoring only capture time."""
import argparse
import json
import re
from decimal import Decimal
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("reference", type=Path)
parser.add_argument("restored", type=Path)
parser.add_argument("rows", type=int, choices=[300000, 300500])
args = parser.parse_args()


def read_report(path):
    report = json.loads(path.read_text(), parse_float=Decimal)
    report.pop("captured_at_utc")
    tables = report["tables"]
    violations = report["integrity_violations"]
    if not (
        report["dataset"] == "OMDRS"
        and len(tables) == 8
        and sum(t["row_count"] for t in tables.values()) == args.rows == report["total_rows"]
        and all(re.fullmatch("[0-9a-f]{64}", t["sha256"]) for t in tables.values())
        and len(report["business_metrics"]) == 7
        and len(violations) == 6
        and all(v == 0 for v in violations.values())
    ):
        raise SystemExit(f"Invalid integrity report: {path}")
    return report


if read_report(args.reference) != read_report(args.restored):
    raise SystemExit("Recovery mismatch. Preserve the target for investigation.")
print(f"{args.rows} rows, 8 matching hashes, 7 matching metrics, 6 checks clear")
