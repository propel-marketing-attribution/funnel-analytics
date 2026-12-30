-- Level 5: the funnel as a DuckDB self-join (shown in the video).
-- Run: uv run --with duckdb python run_queries.py sql/level_5_duckdb_self_join.sql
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
      ),
base AS (SELECT DISTINCT public_identity FROM public_events WHERE cohort_week BETWEEN 1 AND 20 AND public_identity IS NOT NULL),
landing AS (SELECT public_identity,min(event_time) t FROM public_events WHERE cohort_week BETWEEN 1 AND 20 AND public_identity IS NOT NULL AND event_name='landing_page_visit' GROUP BY 1),
account AS (SELECT public_identity,min(event_time) t FROM public_events WHERE cohort_week BETWEEN 1 AND 20 AND public_identity IS NOT NULL AND event_name='account_created' GROUP BY 1),
app AS (SELECT public_identity,min(event_time) t FROM public_events WHERE cohort_week BETWEEN 1 AND 20 AND public_identity IS NOT NULL AND event_name='app_first_open' GROUP BY 1),
trial AS (SELECT public_identity,min(event_time) t FROM public_events WHERE cohort_week BETWEEN 1 AND 20 AND public_identity IS NOT NULL AND event_name='trial_started' GROUP BY 1),
paid AS (SELECT public_identity,min(event_time) t FROM public_events WHERE cohort_week BETWEEN 1 AND 20 AND public_identity IS NOT NULL AND event_name='paid_conversion' GROUP BY 1),
stages AS (SELECT b.public_identity,l.t s1,CASE WHEN a.t>=l.t THEN a.t END s2,
  CASE WHEN a.t>=l.t AND p.t>=a.t THEN p.t END s3,
  CASE WHEN a.t>=l.t AND p.t>=a.t AND tr.t>=p.t THEN tr.t END s4,
  CASE WHEN a.t>=l.t AND p.t>=a.t AND tr.t>=p.t AND pd.t>=tr.t THEN pd.t END s5
 FROM base b LEFT JOIN landing l USING(public_identity) LEFT JOIN account a USING(public_identity)
 LEFT JOIN app p USING(public_identity) LEFT JOIN trial tr USING(public_identity) LEFT JOIN paid pd USING(public_identity))
SELECT CASE step WHEN 's1' THEN 1 WHEN 's2' THEN 2 WHEN 's3' THEN 3 WHEN 's4' THEN 4 ELSE 5 END AS step_order,
CASE step WHEN 's1' THEN 'Landing' WHEN 's2' THEN 'Account' WHEN 's3' THEN 'App open' WHEN 's4' THEN 'Trial' ELSE 'Paid' END AS step_label,
people FROM (SELECT count(s1) s1,count(s2) s2,count(s3) s3,count(s4) s4,count(s5) s5 FROM stages)
UNPIVOT(people FOR step IN(s1,s2,s3,s4,s5)) ORDER BY step_order;
