-- Level 5: the funnel with DuckDB window functions (shown in the video).
-- Run: uv run --with duckdb python run_queries.py sql/level_5_duckdb_window.sql
WITH identify_map AS (
        SELECT anonymous_id, min(user_id) user_id
        FROM funnel_observed_events
        WHERE event_name='account_created' AND anonymous_id IS NOT NULL AND user_id IS NOT NULL
        GROUP BY 1
      ), public_events AS (
        SELECT o.*,
          CASE WHEN o.platform='web'
            THEN coalesce(i.user_id,o.user_id,o.anonymous_id)
            ELSE o.user_id END public_identity
        FROM funnel_observed_events o LEFT JOIN identify_map i USING(anonymous_id)
      ), event_times AS (
 SELECT DISTINCT public_identity,
  min(event_time) FILTER(WHERE event_name='landing_page_visit') OVER(PARTITION BY public_identity) s1,
  min(event_time) FILTER(WHERE event_name='account_created') OVER(PARTITION BY public_identity) s2raw,
  min(event_time) FILTER(WHERE event_name='app_first_open') OVER(PARTITION BY public_identity) s3raw,
  min(event_time) FILTER(WHERE event_name='trial_started') OVER(PARTITION BY public_identity) s4raw,
  min(event_time) FILTER(WHERE event_name='paid_conversion') OVER(PARTITION BY public_identity) s5raw
 FROM public_events WHERE cohort_week BETWEEN 1 AND 20 AND public_identity IS NOT NULL
), stages AS (SELECT *, s2raw>=s1 s2, s2raw>=s1 AND s3raw>=s2raw s3,
 s2raw>=s1 AND s3raw>=s2raw AND s4raw>=s3raw s4,
 s2raw>=s1 AND s3raw>=s2raw AND s4raw>=s3raw AND s5raw>=s4raw s5 FROM event_times)
SELECT * FROM (VALUES
 (1,'Landing',(SELECT count(*) FROM stages WHERE s1 IS NOT NULL)),
 (2,'Account',(SELECT count(*) FROM stages WHERE s2)),
 (3,'App open',(SELECT count(*) FROM stages WHERE s3)),
 (4,'Trial',(SELECT count(*) FROM stages WHERE s4)),
 (5,'Paid',(SELECT count(*) FROM stages WHERE s5))) v(step_order,step_label,people) ORDER BY step_order;
