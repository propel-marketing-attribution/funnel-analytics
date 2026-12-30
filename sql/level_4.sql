-- Level 4: Where the data breaks
-- Run: uv run --with duckdb python run_queries.py sql/level_4.sql
--
-- The video compares the tracked data with what really happened. This repo
-- only has the tracked data, so these queries show the breaks you can find
-- from the tracking alone. People who declined consent leave no rows at all:
-- no query on tracked data can count them.

-- name: tracked_closed_funnel_rate
-- Strict order landing -> account -> app open -> trial -> paid (any plan),
-- entry cohorts 1-20. This is the "tracking says" number.
SELECT count(*) FILTER (WHERE t_landing IS NOT NULL) AS landing_people,
  count(*) FILTER (WHERE t_account >= t_landing AND t_open >= t_account AND t_trial >= t_open AND t_paid >= t_trial) AS paid_people,
  round(100 * count(*) FILTER (WHERE t_account >= t_landing AND t_open >= t_account AND t_trial >= t_open AND t_paid >= t_trial)
            / count(*) FILTER (WHERE t_landing IS NOT NULL), 2) AS paid_pct_of_landing
FROM people WHERE cohort_week BETWEEN 1 AND 20;

-- name: web_to_app_link
-- App opens that carry the account ID, and the share of tracked accounts that
-- show an app open. App opens without user_id cannot be joined to their web visit.
SELECT count(*) AS app_first_open_rows,
  count(*) FILTER (WHERE user_id IS NULL) AS without_user_id,
  round(count(*) FILTER (WHERE user_id IS NULL) / count(*), 3) AS share_without_user_id,
  (SELECT count(DISTINCT user_id) FROM funnel_observed_events WHERE event_name = 'account_created') AS tracked_accounts,
  count(DISTINCT user_id) AS accounts_with_app_open,
  round(count(DISTINCT user_id)
      / (SELECT count(DISTINCT user_id) FROM funnel_observed_events WHERE event_name = 'account_created'), 3) AS account_to_app_open_rate
FROM funnel_observed_events WHERE event_name = 'app_first_open';

-- name: likely_duplicates
-- One-time events that repeat for the same identity within 10 seconds:
-- retries that sent the event twice.
WITH r AS (
  SELECT event_name,
    event_time - lag(event_time) OVER (
      PARTITION BY event_name, coalesce(user_id, device_id, anonymous_id) ORDER BY event_time) AS gap
  FROM funnel_observed_events
  WHERE event_name IN ('landing_page_visit', 'account_created', 'app_first_open', 'trial_started', 'paid_conversion'))
SELECT event_name, count(*) FILTER (WHERE gap < INTERVAL 10 SECOND) AS repeats_within_10s,
  count(*) FILTER (WHERE gap >= INTERVAL 10 SECOND) AS later_repeats
FROM r GROUP BY 1 ORDER BY 2 DESC;

-- name: likely_bots_by_visits
-- Anonymous visitors by number of landing visits. Visitors with three or more
-- visits almost never sign up.
WITH v AS (
  SELECT anonymous_id,
    count(*) FILTER (WHERE event_name = 'landing_page_visit') AS visits,
    bool_or(event_name = 'account_created') AS signed_up
  FROM funnel_observed_events WHERE anonymous_id IS NOT NULL GROUP BY 1)
SELECT visits, count(*) AS visitors, count(*) FILTER (WHERE signed_up) AS signed_up,
  round(count(*) FILTER (WHERE signed_up) / count(*), 3) AS signup_rate
FROM v GROUP BY 1 ORDER BY 1;

-- name: likely_bots_by_hour
-- Landing visits by hour of day (UTC). Real visitors arrive 08:00-21:59;
-- the steady night traffic is the bot signature.
SELECT hour(event_time) AS hour_utc, count(*) AS landing_visits,
  count(*) FILTER (WHERE anonymous_id IN (SELECT anonymous_id FROM identify_map)) AS from_visitors_who_signed_up
FROM funnel_observed_events WHERE event_name = 'landing_page_visit'
GROUP BY 1 ORDER BY 1;
