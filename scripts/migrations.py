#!/usr/bin/env python3
"""Refuse a migration that would break the release before it (OEW-122).

A rolled-back image runs against the schema the newer release migrated to
(docs/deployment.md#migrations), so every migration must be expand-only:

- a statement that removes or reshapes something the previous release may
  still use (DROP COLUMN, DROP TABLE, RENAME, ALTER COLUMN ... TYPE or
  SET NOT NULL) is a contract step. It is allowed only in a migration that
  says, on a line `-- contract: <why>`, which release stopped using it;
- ADD COLUMN ... NOT NULL without a DEFAULT fails the previous release's
  inserts, and is refused outright.

Migrations up to BASELINE shipped before this check and are never edited
(sqlx refuses a changed checksum), so they are not read.

    python3 scripts/migrations.py      # exit 1 on a finding

Run by scripts/ci-local.sh and ci.yml. Line-based and statement-split on
`;`, so a `;` inside a string or a function body can confuse it; it is a
guard rail for review, not a SQL parser.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

BASELINE = 30
MIGRATIONS = Path(__file__).resolve().parent.parent / "apps/api/migrations"

CONTRACT = re.compile(
    r"\bDROP\s+(COLUMN|TABLE)\b"
    r"|\bRENAME\s+(COLUMN\b|TO\b)"
    r"|\bALTER\s+COLUMN\s+\S+\s+(SET\s+DATA\s+)?TYPE\b"
    r"|\bALTER\s+COLUMN\s+\S+\s+SET\s+NOT\s+NULL\b",
    re.IGNORECASE,
)
ADD_NOT_NULL = re.compile(r"\bADD\s+(COLUMN\s+)?.*\bNOT\s+NULL\b", re.IGNORECASE)
MARKER = re.compile(r"^\s*--\s*contract:\s*\S", re.IGNORECASE | re.MULTILINE)


def findings(name: str, sql: str) -> list[str]:
    code = re.sub(r"--[^\n]*", "", sql)
    out = []
    for statement in code.split(";"):
        flat = " ".join(statement.split())
        if not flat:
            continue
        if CONTRACT.search(flat) and not MARKER.search(sql):
            out.append(
                f"{name}: contract step without a `-- contract: <why>` line: {flat[:100]}"
            )
        if (
            flat.upper().startswith("ALTER TABLE")
            and ADD_NOT_NULL.search(flat)
            and not re.search(r"\bDEFAULT\b", flat, re.IGNORECASE)
        ):
            out.append(
                f"{name}: NOT NULL column added without a DEFAULT; "
                f"the previous release cannot insert: {flat[:100]}"
            )
    return out


def self_check() -> None:
    assert findings("x", "ALTER TABLE t DROP COLUMN c;")
    assert not findings("x", "-- contract: 2026.12.1 stopped reading c\nALTER TABLE t DROP COLUMN c;")
    assert findings("x", "ALTER TABLE t ADD COLUMN c text NOT NULL;")
    assert not findings("x", "ALTER TABLE t ADD COLUMN c text NOT NULL DEFAULT '';")
    assert not findings("x", "ALTER TABLE t ADD COLUMN c text;\nCREATE TABLE u (id text NOT NULL);")
    assert findings("x", "ALTER TABLE t ALTER COLUMN c SET NOT NULL;")
    assert findings("x", "ALTER TABLE t RENAME COLUMN a TO b;")
    assert not findings("x", "-- we no longer DROP COLUMN here\nSELECT 1;")


def main() -> int:
    self_check()
    problems = []
    for path in sorted(MIGRATIONS.glob("*.sql")):
        number = int(path.name.split("_", 1)[0])
        if number > BASELINE:
            problems += findings(path.name, path.read_text())
    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        print("\nSee docs/deployment.md#migrations (expand, then contract).", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
