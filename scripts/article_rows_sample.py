"""기사 행 삭제 표본 실행 (2026-11-09, 2주 관찰용 — 운영자 결정).

금고로 옮겨진 2026-08-a(8월 1~15일) 카드 3,444장의 구성원 기사 행만 지우고 묘비를
남긴다. 규칙·보호 조건은 cleanup.delete_article_rows의 ①과 같고 기간만 좁혔다.
관찰이 끝나 브랜치를 main에 합치면 일일 정리가 나머지를 지우므로 이 파일은 그때 지운다.

실행: scripts 폴더에서  .venv\\Scripts\\python.exe article_rows_sample.py
"""
from __future__ import annotations

import io
import os
import sys
import time

import psycopg
from psycopg.rows import dict_row

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kiro_batch import cleanup  # noqa: E402
from kiro_batch.vault import period_bounds  # noqa: E402

PERIOD = "2026-08-a"


def main() -> int:
    here = os.path.dirname(os.path.abspath(__file__))
    for line in io.open(os.path.join(here, ".env"), encoding="utf-8"):
        if line.strip() and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            os.environ.setdefault(k.strip(), v.strip())
    start, end = period_bounds(PERIOD)
    select = cleanup._ARTICLE_ROWS_VAULTED_SQL.replace(
        "WHERE p.vaulted_at IS NOT NULL",
        "WHERE p.vaulted_at IS NOT NULL AND p.published_at >= %s AND p.published_at < %s",
    )
    sql = cleanup._DELETE_ARTICLE_ROWS_SQL.format(select=select)
    with psycopg.connect(os.environ["SUPABASE_DB_URL"], row_factory=dict_row) as conn:
        size = lambda: conn.execute(  # noqa: E731
            "select pg_size_pretty(pg_database_size(current_database())) s"
        ).fetchone()["s"]
        print(f"[표본] 기간 {PERIOD}, 시작 전 DB {size()}")
        t = time.time()
        n = cleanup._run_batched(
            conn, sql, (start, end, list(cleanup.ACTIVE_JOB_STATUSES)), "기사 행(표본)"
        )
        print(f"[표본] 기사 행 {n}건 삭제, 묘비 기록 — {time.time() - t:.0f}초")
        conn.autocommit = True
        for tbl in ("raw_items", "cluster_members", "raw_item_tombstones"):
            t = time.time()
            conn.execute(f"VACUUM (FULL, ANALYZE) {tbl}")
            print(f"[표본] VACUUM FULL {tbl} — {time.time() - t:.0f}초")
        print(f"[표본] 끝. DB {size()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
