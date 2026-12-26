"""Load the exports into DuckDB and run the analysis step by step."""
from pathlib import Path
import duckdb
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
PARAMS = dict(margin=0.45, z_limit=2.58, step_size=1000.0, min_change=0.6, max_change=1.5)


def load() -> dict:
    return {p.stem: pd.read_csv(p) for p in sorted((ROOT / "data" / "raw").glob("*.csv"))}


def run(tables: dict, params: dict | None = None) -> duckdb.DuckDBPyConnection:
    con = duckdb.connect()
    for name, frame in {**tables, "params": pd.DataFrame([{**PARAMS, **(params or {})}])}.items():
        con.register(f"{name}_src", frame)
        con.execute(f"CREATE TABLE {name} AS SELECT * FROM {name}_src")
    for path in sorted((ROOT / "sql").glob("*.sql")):
        con.execute(path.read_text())
    return con


if __name__ == "__main__":
    con = run(load())
    out = ROOT / "dashboard" / "data"
    out.mkdir(parents=True, exist_ok=True)
    for (name,) in con.sql("SELECT table_name FROM duckdb_tables() WHERE table_name LIKE 'dash_%' ORDER BY 1").fetchall():
        con.table(name).df().to_csv(out / f"{name.removeprefix('dash_')}.csv", index=False, float_format="%.8g")
    print(con.sql("SELECT tab, title, value, note FROM dash_kpi ORDER BY tab, slot").df().to_string(index=False))
