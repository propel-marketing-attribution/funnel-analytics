"""Run the funnel video queries against the tracked data.

Usage, from this folder:
    uv run --with duckdb python run_queries.py sql/level_1.sql
    uv run --with duckdb python run_queries.py sql/level_*.sql

Each file runs after sql/setup.sql. Blocks that start with "-- name: <label>"
print one table each; a file without names runs as a single query.
"""

import re
import sys
from pathlib import Path

import duckdb

HERE = Path(__file__).resolve().parent


def connect() -> duckdb.DuckDBPyConnection:
    database = HERE / "visible.duckdb"
    if database.exists():
        return duckdb.connect(str(database), read_only=True)
    connection = duckdb.connect()
    parquet = (HERE / "visible/funnel_observed_events/**/*.parquet").as_posix()
    connection.execute(
        "CREATE VIEW funnel_observed_events AS "
        f"SELECT * EXCLUDE (month) FROM read_parquet('{parquet}', hive_partitioning=true)"
    )
    return connection


def blocks(sql: str) -> list[tuple[str, str]]:
    parts = re.split(r"^-- name: *(.+)$", sql, flags=re.MULTILINE)
    if len(parts) == 1:
        return [("query", sql)]
    return [(parts[i].strip(), parts[i + 1]) for i in range(1, len(parts), 2)]


def main(paths: list[str]) -> None:
    if not paths:
        sys.exit(__doc__)
    connection = connect()
    connection.execute((HERE / "sql/setup.sql").read_text())
    for path in paths:
        print(f"\n##### {path}")
        for name, query in blocks(Path(path).read_text()):
            print(f"\n-- {name}")
            connection.sql(query).show(max_rows=200, max_width=200)


if __name__ == "__main__":
    main(sys.argv[1:])
