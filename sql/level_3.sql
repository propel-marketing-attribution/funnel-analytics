-- Level 3: Reading funnels
-- Run: uv run --with duckdb python run_queries.py sql/level_3.sql

-- name: recent_cohorts_not_finished
-- The latest cohorts look worse only because their trials have not had time
-- to finish before the cutoff.
SELECT cohort_week, count(*) AS trials,
  round(count(*) FILTER (WHERE t_paid_monthly >= t_trial) / count(*), 3) AS paid_share_so_far,
  round(min(epoch(cutoff() - t_trial) / 86400), 1) AS youngest_trial_age_days
FROM people WHERE t_trial IS NOT NULL AND cohort_week >= 17
GROUP BY 1 ORDER BY 1;

-- name: channel_mix_shift
-- Paid (any plan) per account by channel, weeks 1-12 against weeks 13-22.
-- Channel ALL is the total. Compare the per-channel rates with the total and
-- with each channel's share of new people.
WITH p AS (
  SELECT CASE WHEN cohort_week <= 12 THEN 'weeks 01-12' ELSE 'weeks 13-22' END AS period, channel,
    t_account IS NOT NULL AS has_account, t_paid IS NOT NULL AS has_paid
  FROM people WHERE cohort_week <= 22)
SELECT period, coalesce(channel, 'ALL') AS channel,
  count(*) AS people,
  round(count(*) / max(count(*)) OVER (PARTITION BY period), 3) AS share_of_people,
  count(*) FILTER (WHERE has_account) AS accounts,
  count(*) FILTER (WHERE has_paid) AS paid,
  round(count(*) FILTER (WHERE has_paid) / count(*) FILTER (WHERE has_account), 3) AS paid_per_account
FROM p GROUP BY GROUPING SETS ((period, channel), (period)) ORDER BY 1, 2;

-- name: landing_page_test
-- Page A against page B during the test, entry cohorts 16-20, people by
-- the page of their first landing.
SELECT page, count(*) FILTER (WHERE t_landing IS NOT NULL) AS visitors,
  round(count(*) FILTER (WHERE t_account >= t_landing) / count(*) FILTER (WHERE t_landing IS NOT NULL), 3) AS visit_to_account,
  round(count(*) FILTER (WHERE t_trial >= t_open AND t_open >= t_account AND t_account >= t_landing)
      / count(*) FILTER (WHERE t_account >= t_landing), 3) AS account_to_trial,
  round(count(*) FILTER (WHERE t_paid >= t_trial AND t_trial >= t_open AND t_open >= t_account AND t_account >= t_landing)
      / count(*) FILTER (WHERE t_landing IS NOT NULL), 4) AS paid_per_visit
FROM people WHERE cohort_week BETWEEN 16 AND 20
GROUP BY 1 ORDER BY 1;

-- name: small_segments_with_uncertainty
-- Trial to paid (any plan) by channel x app platform x page, entry cohorts
-- 1-20, smallest segments first. lo and hi are a 95% Wilson interval: the
-- smaller the segment, the wider the range the true rate could be in.
WITH s AS (
  SELECT channel, app_platform, page, count(*) AS n, count(*) FILTER (WHERE t_paid >= t_trial) AS k
  FROM people WHERE cohort_week BETWEEN 1 AND 20 AND t_trial IS NOT NULL AND app_platform IS NOT NULL
  GROUP BY ALL),
w AS (SELECT *, k / n AS p, 1.959963984540054 AS z FROM s)
SELECT channel, app_platform, page, n AS trials, k AS paid, round(p, 3) AS rate,
  round(greatest(0, (p + z * z / (2 * n) - z * sqrt(p * (1 - p) / n + z * z / (4 * n * n))) / (1 + z * z / n)), 3) AS lo,
  round((p + z * z / (2 * n) + z * sqrt(p * (1 - p) / n + z * z / (4 * n * n))) / (1 + z * z / n), 3) AS hi
FROM w ORDER BY n, channel, app_platform, page;
