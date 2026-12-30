-- Level 5: the funnel with ClickHouse windowFunnel, run through chDB (shown in the video).
-- Run from the repo root:
--   uv run --with chdb python -c "import chdb; print(chdb.query(open('sql/clickhouse/level_5_window_funnel.sql').read(), 'CSV'), end='')"
-- windowFunnel needs whole-second DateTime, so event_time is cast to UTC seconds.
WITH identify_map AS (
 SELECT anonymous_id,min(user_id) AS mapped_user_id FROM file('visible/funnel_observed_events/**/*.parquet', Parquet)
 WHERE event_name='account_created' AND anonymous_id IS NOT NULL AND user_id IS NOT NULL GROUP BY anonymous_id
), public_events AS (
 SELECT o.*,
   if(o.platform='web',coalesce(i.mapped_user_id,o.user_id,o.anonymous_id),o.user_id) AS public_identity
 FROM file('visible/funnel_observed_events/**/*.parquet', Parquet) o LEFT JOIN identify_map i USING(anonymous_id)
), reached AS (
 SELECT public_identity, windowFunnel(31536000)(toDateTime(event_time, 'UTC'),
   event_name='landing_page_visit', event_name='account_created', event_name='app_first_open',
   event_name='trial_started', event_name='paid_conversion') AS stage
 FROM public_events
 WHERE cohort_week BETWEEN 1 AND 20 AND public_identity IS NOT NULL GROUP BY public_identity
)
SELECT number+1 AS step_order,
 ['Landing','Account','App open','Trial','Paid'][number+1] AS label,
 countIf(stage>=number+1) AS people
FROM reached CROSS JOIN numbers(5) AS n GROUP BY number ORDER BY step_order FORMAT CSVWithNames
