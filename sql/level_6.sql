-- Level 6: Nerd level
-- Run: uv run --with duckdb python run_queries.py sql/level_6.sql

-- name: segment_payment_success_hidden_in_average
-- Submitted to succeeded per device: all platforms against Android, by
-- cohort-week group. In the average the Android bug looks like a small dip.
WITH d AS (
  SELECT platform, cohort_week,
    t_plan >= t_paywall AND t_sheet >= t_plan AND t_submitted >= t_sheet AS submitted,
    t_plan >= t_paywall AND t_sheet >= t_plan AND t_submitted >= t_sheet AND t_succeeded >= t_submitted AS succeeded
  FROM devices WHERE t_paywall IS NOT NULL AND cohort_week BETWEEN 4 AND 18)
SELECT CASE WHEN cohort_week <= 6 THEN 'weeks 04-06' WHEN cohort_week <= 9 THEN 'weeks 07-09'
            WHEN cohort_week <= 12 THEN 'weeks 10-12' WHEN cohort_week <= 15 THEN 'weeks 13-15'
            ELSE 'weeks 16-18' END AS weeks,
  round(count(*) FILTER (WHERE succeeded) / count(*) FILTER (WHERE submitted), 3) AS all_platforms,
  round(count(*) FILTER (WHERE succeeded AND platform = 'Android')
      / count(*) FILTER (WHERE submitted AND platform = 'Android'), 3) AS android,
  round(count(*) FILTER (WHERE succeeded AND platform = 'iOS')
      / count(*) FILTER (WHERE submitted AND platform = 'iOS'), 3) AS ios
FROM d GROUP BY 1 ORDER BY 1;

-- name: channel_x_landing_page
-- Campaign x landing page during the page test (entry cohorts 16-20): channel
-- and page of the first landing, strict funnel to monthly paid. Always read
-- the people count next to the rate.
SELECT channel, page, count(*) AS people,
  count(*) FILTER (WHERE t_account >= t_landing AND t_open >= t_account AND t_trial >= t_open AND t_paid_monthly >= t_trial) AS paid,
  round(count(*) FILTER (WHERE t_account >= t_landing AND t_open >= t_account AND t_trial >= t_open AND t_paid_monthly >= t_trial)
      / count(*), 4) AS paid_per_visitor
FROM people WHERE cohort_week BETWEEN 16 AND 20 AND t_landing IS NOT NULL
GROUP BY ALL ORDER BY 1, 2;

-- name: days_to_each_step_by_channel
-- Median days between steps per channel, ordered pairs only, entry cohorts
-- 1-20. The step people reach within 7 days is the one an ad platform can learn from.
SELECT channel, count(*) FILTER (WHERE t_account >= t_landing) AS accounts,
  round(median(epoch(t_account - t_landing) / 86400) FILTER (WHERE t_account >= t_landing), 2) AS landing_to_account,
  round(median(epoch(t_open - t_account) / 86400) FILTER (WHERE t_open >= t_account), 2) AS account_to_app_open,
  round(median(epoch(t_trial - t_open) / 86400) FILTER (WHERE t_trial >= t_open), 2) AS app_open_to_trial,
  round(median(epoch(t_paid_monthly - t_trial) / 86400) FILTER (WHERE t_paid_monthly >= t_trial), 2) AS trial_to_paid
FROM people WHERE cohort_week BETWEEN 1 AND 20
GROUP BY 1 ORDER BY 1;

-- name: time_to_paid_curve
-- The pace line: share of trials paid (monthly) before the end of day N,
-- entry cohorts 1-20 (all fully observed for 30 days).
WITH p AS (SELECT * FROM people WHERE cohort_week BETWEEN 1 AND 20 AND t_trial IS NOT NULL),
d AS (SELECT * FROM range(0, 31) r(day))
SELECT day, round(count(*) FILTER (WHERE t_paid_monthly >= t_trial
                                     AND t_paid_monthly < t_trial + (day + 1) * INTERVAL 1 DAY) / count(*), 3) AS paid_share
FROM p, d GROUP BY 1 ORDER BY 1;

-- name: fresh_cohort_against_the_curve
-- Trials that started 17 to 24 days before the cutoff: every one is observed
-- through day 16. Compare their share per day with the curve above.
WITH p AS (
  SELECT * FROM people
  WHERE t_trial >= cutoff() - INTERVAL 24 DAY AND t_trial < cutoff() - INTERVAL 17 DAY),
d AS (SELECT * FROM range(0, 17) r(day))
SELECT day, count(*) AS trials,
  round(count(*) FILTER (WHERE t_paid_monthly >= t_trial
                           AND t_paid_monthly < t_trial + (day + 1) * INTERVAL 1 DAY) / count(*), 3) AS paid_share
FROM p, d GROUP BY 1 ORDER BY 1;

-- name: kaplan_meier_all_cohorts
-- Survival analysis: uses every trial, including the ones the cutoff cuts
-- short, instead of only the mature cohorts. Cumulative paid (monthly) share.
WITH d AS (
  SELECT CASE WHEN t_paid_monthly >= t_trial THEN epoch(t_paid_monthly - t_trial) / 86400
              ELSE epoch(cutoff() - t_trial) / 86400 END AS days,
    coalesce(t_paid_monthly >= t_trial, false) AS paid
  FROM people WHERE t_trial IS NOT NULL),
g AS (SELECT days, count(*) FILTER (WHERE paid) AS events, count(*) AS n FROM d GROUP BY 1),
r AS (SELECT days, events, sum(n) OVER (ORDER BY days DESC) AS at_risk FROM g),
s AS (SELECT days, exp(sum(CASE WHEN events > 0 THEN ln(1 - events / at_risk) ELSE 0 END) OVER (ORDER BY days)) AS surv FROM r)
SELECT (SELECT count(*) FROM d) AS trials,
  round((SELECT 1 - min(surv) FROM s WHERE days < 15), 3) AS paid_by_end_of_day_14,
  round((SELECT 1 - min(surv) FROM s WHERE days < 31), 3) AS paid_by_end_of_day_30;

-- name: subscription_loop
-- The loop after the first payment, per app device (every subscription event
-- carries device_id): moves between subscribed, cancelled and returned.
-- Same-event moves such as paid_conversion -> paid_conversion are duplicates (Level 4).
WITH l AS (
  SELECT device_id, event_name,
    lag(event_name) OVER (PARTITION BY device_id ORDER BY event_time, event_id) AS previous
  FROM funnel_observed_events
  WHERE event_name IN ('paid_conversion', 'subscription_renewed', 'subscription_churned', 'subscription_reactivated'))
SELECT coalesce(previous, '(start)') AS from_event, event_name AS to_event,
  count(*) AS moves, count(DISTINCT device_id) AS devices
FROM l GROUP BY 1, 2 ORDER BY 1, 2;
