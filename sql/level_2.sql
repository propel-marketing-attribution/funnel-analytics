-- Level 2: Defining a funnel
-- Run: uv run --with duckdb python run_queries.py sql/level_2.sql

-- name: period_ratio_by_calendar_week
-- The tempting shortcut: paid users this week divided by trial users this week.
-- Distinct user_id per calendar week (weeks start Monday 2025-01-06).
SELECT 1 + date_diff('week', DATE '2025-01-06', CAST(date_trunc('week', event_time) AS DATE)) AS calendar_week,
  count(DISTINCT user_id) FILTER (WHERE event_name = 'trial_started') AS trial_users,
  count(DISTINCT user_id) FILTER (WHERE event_name = 'paid_conversion' AND plan = 'monthly') AS paid_users,
  round(count(DISTINCT user_id) FILTER (WHERE event_name = 'paid_conversion' AND plan = 'monthly')
      / count(DISTINCT user_id) FILTER (WHERE event_name = 'trial_started'), 3) AS ratio
FROM funnel_observed_events WHERE user_id IS NOT NULL
GROUP BY 1 ORDER BY 1;

-- name: cohort_ratio_by_entry_week
-- The cohort version: of the people who entered in a week and started a trial,
-- how many paid (monthly) after their trial.
SELECT cohort_week,
  count(*) FILTER (WHERE t_trial IS NOT NULL) AS trials,
  count(*) FILTER (WHERE t_paid_monthly >= t_trial) AS paid,
  round(count(*) FILTER (WHERE t_paid_monthly >= t_trial) / count(*) FILTER (WHERE t_trial IS NOT NULL), 3) AS ratio
FROM people GROUP BY 1 ORDER BY 1;

-- name: cohort_triangle
-- Cumulative paid share by weeks since trial, per entry cohort. A cell is empty
-- until every trial in that cohort has had the full interval before the cutoff.
WITH t AS (SELECT cohort_week, t_trial, t_paid_monthly FROM people WHERE t_trial IS NOT NULL),
ages AS (SELECT * FROM range(0, 6) a(k))
SELECT cohort_week, k AS weeks_since_trial, count(*) AS trials,
  CASE WHEN min(cutoff() - t_trial) >= (k + 1) * INTERVAL 7 DAY
    THEN round(count(*) FILTER (WHERE t_paid_monthly >= t_trial
                                  AND t_paid_monthly < t_trial + (k + 1) * INTERVAL 7 DAY) / count(*), 3) END AS cumulative_paid_share
FROM t, ages GROUP BY 1, 2 ORDER BY 1, 2;

-- name: cohort_grid_pooled
-- The triangle pooled over all complete cells: new and cumulative paid share
-- per week since trial.
WITH t AS (SELECT cohort_week, t_trial, t_paid_monthly FROM people WHERE t_trial IS NOT NULL),
ages AS (SELECT * FROM range(0, 6) a(k)),
cells AS (
  SELECT cohort_week, k, count(*) AS n,
    count(*) FILTER (WHERE t_paid_monthly >= t_trial AND t_paid_monthly < t_trial + (k + 1) * INTERVAL 7 DAY) AS paid_cum,
    count(*) FILTER (WHERE t_paid_monthly >= t_trial + k * INTERVAL 7 DAY
                       AND t_paid_monthly < t_trial + (k + 1) * INTERVAL 7 DAY) AS paid_in_week
  FROM t, ages GROUP BY 1, 2
  HAVING min(cutoff() - t_trial) >= (k + 1) * INTERVAL 7 DAY)
SELECT k AS weeks_since_trial, count(*) AS cohorts,
  round(sum(paid_in_week) / sum(n), 3) AS new_paid_share,
  round(sum(paid_cum) / sum(n), 3) AS cumulative_paid_share
FROM cells GROUP BY 1 ORDER BY 1;

-- name: conversion_windows
-- Same people, three windows. Entry cohorts 1-20 (every trial has 30+ days of data).
-- "N days" means before the end of day N after the trial started.
WITH p AS (SELECT * FROM people WHERE cohort_week BETWEEN 1 AND 20 AND t_trial IS NOT NULL)
SELECT count(*) AS trials,
  round(count(*) FILTER (WHERE t_paid_monthly >= t_trial AND t_paid_monthly < t_trial + INTERVAL 8 DAY) / count(*), 3) AS paid_within_7_days,
  round(count(*) FILTER (WHERE t_paid_monthly >= t_trial AND t_paid_monthly < t_trial + INTERVAL 15 DAY) / count(*), 3) AS paid_within_14_days,
  round(count(*) FILTER (WHERE t_paid_monthly >= t_trial AND t_paid_monthly < t_trial + INTERVAL 31 DAY) / count(*), 3) AS paid_within_30_days
FROM p;

-- name: people_vs_rows
-- Counting people or counting rows gives different funnels. Entry cohorts 1-20.
SELECT
  (SELECT count(*) FROM people WHERE cohort_week BETWEEN 1 AND 20 AND t_trial IS NOT NULL) AS trial_people,
  (SELECT count(*) FROM funnel_observed_events
    WHERE cohort_week BETWEEN 1 AND 20 AND event_name = 'trial_started' AND user_id IS NOT NULL) AS trial_rows,
  (SELECT count(*) FROM people WHERE cohort_week BETWEEN 1 AND 20 AND t_paid_monthly >= t_trial) AS paid_people,
  (SELECT count(*) FROM funnel_observed_events
    WHERE cohort_week BETWEEN 1 AND 20 AND event_name = 'paid_conversion' AND plan = 'monthly' AND user_id IS NOT NULL) AS paid_rows;

-- name: wrong_id_device_only
-- Choosing the wrong ID: a strict funnel keyed on device_id alone. Web rows
-- have no device_id, so nobody makes it from landing to paid.
WITH d AS (
  SELECT device_id,
    min(event_time) FILTER (WHERE event_name = 'landing_page_visit') AS s1,
    min(event_time) FILTER (WHERE event_name = 'account_created') AS s2,
    min(event_time) FILTER (WHERE event_name = 'app_first_open') AS s3,
    min(event_time) FILTER (WHERE event_name = 'trial_started') AS s4,
    min(event_time) FILTER (WHERE event_name = 'paid_conversion') AS s5
  FROM funnel_observed_events WHERE device_id IS NOT NULL AND cohort_week BETWEEN 1 AND 20 GROUP BY 1)
SELECT count(*) AS devices,
  count(*) FILTER (WHERE s1 IS NOT NULL) AS landed,
  count(*) FILTER (WHERE s1 <= s2 AND s2 <= s3 AND s3 <= s4 AND s4 <= s5) AS landed_and_paid
FROM d;
