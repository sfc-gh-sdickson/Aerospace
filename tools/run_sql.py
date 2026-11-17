"""Run a .sql file against Snowflake, statement by statement, stopping on the first error.

Usage: python3 tools/run_sql.py sql/setup/02_create_tables.sql [--connection AWS161]
SELECT/SHOW/LIST results are printed (first 50 rows). Session state (USE, SET)
carries across statements because they share one connection. On error, the
failing statement's first line and the offending line are printed.
"""
import argparse
import io
import re
import sys

import snowflake.connector
from snowflake.connector.util_text import split_statements


def summarize(stmt: str) -> str:
    """First non-comment text of a statement, on one line."""
    body = "\n".join(l for l in stmt.splitlines() if not l.strip().startswith("--"))
    return " ".join(body.split())[:110]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="+")
    ap.add_argument("--connection", default="AWS161")
    args = ap.parse_args()

    conn = snowflake.connector.connect(connection_name=args.connection)
    cur = conn.cursor()
    try:
        for path in args.files:
            print(f"=== {path}", flush=True)
            with open(path, encoding="utf-8") as f:
                sql = f.read()
            # Comments are sent as-is: the connector's comment stripping can mangle
            # escaped quotes ('') inside string literals.
            for stmt, _ in split_statements(io.StringIO(sql), remove_comments=False):
                if not summarize(stmt):
                    continue
                try:
                    cur.execute(stmt)
                except snowflake.connector.errors.ProgrammingError as e:
                    print(f"\nERROR in: {summarize(stmt)}\n{e}", file=sys.stderr)
                    m = re.search(r"line (\d+) at position (\d+)", str(e))
                    lines = stmt.splitlines()
                    if m and int(m.group(1)) <= len(lines):
                        print(f">> {lines[int(m.group(1)) - 1].strip()}", file=sys.stderr)
                    return 1
                rows = cur.fetchall() if cur.description else []
                cols = [d[0] for d in cur.description] if cur.description else []
                if rows and cols != ["status"]:
                    print(f"-- {summarize(stmt)}")
                    print(" | ".join(cols))
                    for r in rows[:50]:
                        print(" | ".join("" if v is None else str(v) for v in r))
                    if len(rows) > 50:
                        print(f"... ({len(rows)} rows)")
                else:
                    print(f"ok  {summarize(stmt)}", flush=True)
    finally:
        conn.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
