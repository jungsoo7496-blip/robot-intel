-- 기사 행 정리 (2026-11-09, 운영자 결정 "근본적으로 — 기사 행도 금고로")
--
-- 금고(vault)는 카드의 본문·분석만 빼고 기사 행(raw_items)과 구성원 목록(cluster_members)은
-- 남겼다 (계약 C4 — 재수집 방지). 그 결과 기사 행 9.7만 건 ≈ 100 MB가 영구히 쌓였다
-- (2026-11-09 실측: 금고 카드 소속 46,478 · 미게시 클러스터 소속 30일 초과 5,195 ·
-- 클러스터 미소속 30일 초과 22,126 — 전체의 76%).
--
-- 사이트는 금고 카드의 관련 기사 목록을 이미 금고 파일(related_sources)에서 읽고, 기사 행은
-- 클러스터 하나에만 속한다(cluster_members_raw_item_unique). 그래서 다음 행은 지워도 보이는
-- 것이 바뀌지 않는다 — cleanup.delete_article_rows:
--   ① 금고로 옮겨진(vaulted_at) 카드의 구성원 기사 행
--   ② 카드 없는 클러스터의 구성원 기사 행 — 생성 N일 초과
--   ③ 어느 클러스터에도 안 속한 기사 행 — 수집 N일 초과
-- 공통 제외: 수동 등록, 살아 있는 분석 job, 미금고 카드의 대표 기사.
-- 지운 기사의 정규화 URL·애그리게이터 guid는 묘비(tombstone)에 남겨 재수집·재분석을 막는다.
-- 행당 100 B 안팎 — 기사 행(1 KB)의 1/10.

CREATE TABLE IF NOT EXISTS public.raw_item_tombstones (
  canonical_url   text PRIMARY KEY,
  aggregator_guid text,
  deleted_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS raw_item_tombstones_guid_idx
  ON public.raw_item_tombstones (aggregator_guid) WHERE aggregator_guid IS NOT NULL;
ALTER TABLE public.raw_item_tombstones ENABLE ROW LEVEL SECURITY;
COMMENT ON TABLE public.raw_item_tombstones IS
  '정리로 지운 기사 행의 재수집 방지 표식 — collect.bulk_insert_raw_items가 건너뛴다';

INSERT INTO public.app_settings (key, value, description)
VALUES (
  'article_row_retention_days',
  '30',
  '카드가 없거나 클러스터에 안 속한 기사 행(제목·링크)을 며칠 뒤 지울지 (0=안 함). 금고로 옮겨진 카드의 기사 행은 일수와 무관하게 지운다'
)
ON CONFLICT (key) DO NOTHING;
