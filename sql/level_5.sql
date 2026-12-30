-- Level 5: Building it yourself
-- Run: uv run --with duckdb python run_queries.py sql/level_5.sql
-- The three ways to write the funnel are in their own files:
--   level_5_duckdb_self_join.sql, level_5_duckdb_window.sql,
--   clickhouse/level_5_window_funnel.sql. All three give the same counts.

-- name: identify_map
-- How many anonymous visitors the identify map links to an account, and how
-- many people start the funnel (entry cohorts 1-20) once the map is applied.
SELECT (SELECT count(*) FROM identify_map) AS linked_visitors,
  (SELECT count(*) FROM people WHERE cohort_week BETWEEN 1 AND 20 AND t_landing IS NOT NULL) AS people_at_start,
  (SELECT count(*) FROM funnel_observed_events) AS tracked_rows;

-- name: closed_vs_open_funnel
-- Closed: start at landing and keep the order. Open: anyone who ever paid,
-- out of everyone, whatever step they joined at. Entry cohorts 1-20, any plan.
WITH e AS (
  SELECT public_identity,
    min(event_time) FILTER (WHERE event_name = 'landing_page_visit') AS s1,
    min(event_time) FILTER (WHERE event_name = 'account_created') AS s2,
    min(event_time) FILTER (WHERE event_name = 'app_first_open') AS s3,
    min(event_time) FILTER (WHERE event_name = 'trial_started') AS s4,
    min(event_time) FILTER (WHERE event_name = 'paid_conversion') AS s5
  FROM public_events WHERE cohort_week BETWEEN 1 AND 20 AND public_identity IS NOT NULL GROUP BY 1)
SELECT count(*) FILTER (WHERE s1 IS NOT NULL) AS closed_start,
  count(*) FILTER (WHERE s2 >= s1 AND s3 >= s2 AND s4 >= s3 AND s5 >= s4) AS closed_paid,
  round(100 * count(*) FILTER (WHERE s2 >= s1 AND s3 >= s2 AND s4 >= s3 AND s5 >= s4)
            / count(*) FILTER (WHERE s1 IS NOT NULL), 1) AS closed_pct,
  count(*) AS open_start,
  count(*) FILTER (WHERE s5 IS NOT NULL) AS open_paid,
  round(100 * count(*) FILTER (WHERE s5 IS NOT NULL) / count(*), 1) AS open_pct
FROM e;
