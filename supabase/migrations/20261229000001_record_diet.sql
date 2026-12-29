-- 기록 다이어트 (2026-12-29, 운영자 결정 "기록 다이어트만") — DB 465 MB, Supabase 화면 500 MB 초과.
-- 사이트에 보이는 것과 검색은 그대로 두고 부속 기록만 줄인다. 규칙은 cleanup.py:
--   gemini_calls 120일→35일 · operation_events 30일 · feed_summary 7일 ·
--   카드 없는 클러스터 행 30일(article_row_retention_days) · 미게시 부속 30일→8일(설정값)
-- 이 파일은 묘비 표(raw_item_tombstones)를 정규화 URL 원문에서 md5 지문(16바이트)으로 바꾼다.
-- 13만 행 기준 표+색인 29 MB → 약 14 MB. 수집은 지문으로 조회한다(collect.drop_tombstoned).
--
-- 운영 DB에는 두 단계로 나눠 적용했다: ① 지문 열 추가·채움·유일 색인 → 새 코드 배포 →
-- ② 옛 열·옛 기본키 제거. 그 사이 옛 코드의 수집(읽기)이 깨지지 않게 하려는 순서다.
-- 새로 설치할 때는 통째로 한 번에 돌려도 된다 (모든 문장이 멱등).

-- ① 지문 열
ALTER TABLE public.raw_item_tombstones
  ADD COLUMN IF NOT EXISTS url_hash bytea,
  ADD COLUMN IF NOT EXISTS guid_hash bytea;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'raw_item_tombstones'
      AND column_name = 'canonical_url'
  ) THEN
    EXECUTE $q$
      UPDATE public.raw_item_tombstones
      SET url_hash = decode(md5(canonical_url), 'hex'),
          guid_hash = CASE WHEN aggregator_guid IS NULL THEN NULL
                           ELSE decode(md5(aggregator_guid), 'hex') END
      WHERE url_hash IS NULL
    $q$;
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_indexes
    WHERE schemaname = 'public' AND tablename = 'raw_item_tombstones'
      AND indexdef ILIKE '%UNIQUE%(url_hash)%'
  ) THEN
    CREATE UNIQUE INDEX raw_item_tombstones_url_hash_key
      ON public.raw_item_tombstones (url_hash);
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS raw_item_tombstones_guid_hash_idx
  ON public.raw_item_tombstones (guid_hash) WHERE guid_hash IS NOT NULL;

-- ② 옛 열 제거 — 기본키를 지문으로 옮긴다
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'raw_item_tombstones'
      AND column_name = 'canonical_url'
  ) THEN
    ALTER TABLE public.raw_item_tombstones DROP CONSTRAINT IF EXISTS raw_item_tombstones_pkey;
    DROP INDEX IF EXISTS public.raw_item_tombstones_guid_idx;
    ALTER TABLE public.raw_item_tombstones
      DROP COLUMN canonical_url,
      DROP COLUMN aggregator_guid;
    ALTER TABLE public.raw_item_tombstones ALTER COLUMN url_hash SET NOT NULL;
    ALTER TABLE public.raw_item_tombstones
      ADD CONSTRAINT raw_item_tombstones_pkey
      PRIMARY KEY USING INDEX raw_item_tombstones_url_hash_key;
  END IF;
END $$;

COMMENT ON TABLE public.raw_item_tombstones IS
  '정리로 지운 기사 행의 재수집 방지 표식 — 정규화 URL·애그리게이터 guid의 md5 지문. collect.drop_tombstoned가 건너뛴다';

-- 클러스터 행 삭제(cleanup.delete_unpublished_clusters)와 금고 정리의 job 삭제가 행마다 묻는 FK 조회.
-- 색인이 없으면 지우는 행마다 표를 처음부터 훑는다 (금고 정리 3,000건에 300초가 걸리던 원인).
CREATE INDEX IF NOT EXISTS content_clusters_merged_into_idx
  ON public.content_clusters (merged_into_cluster_id) WHERE merged_into_cluster_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS gemini_calls_job_idx
  ON public.gemini_calls (job_id) WHERE job_id IS NOT NULL;
