-- Level 1: What a funnel is
-- Run: uv run --with duckdb python run_queries.py sql/level_1.sql

-- name: journey_funnel
-- Strict order (each step after the one before), people, entry cohorts 1-20,
-- monthly paid. Share of landing and step-to-step rate.
WITH s AS (
  SELECT count(*) FILTER (WHERE t_landing IS NOT NULL) AS landing,
    count(*) FILTER (WHERE t_account >= t_landing) AS account,
    count(*) FILTER (WHERE t_account >= t_landing AND t_open >= t_account) AS app_open,
    count(*) FILTER (WHERE t_account >= t_landing AND t_open >= t_account AND t_trial >= t_open) AS trial,
    count(*) FILTER (WHERE t_account >= t_landing AND t_open >= t_account AND t_trial >= t_open
                       AND t_paid_monthly >= t_trial) AS paid
  FROM people WHERE cohort_week BETWEEN 1 AND 20)
SELECT step, people, round(100 * people / first_value(people) OVER (ORDER BY n), 1) AS pct_of_landing,
  round(100 * people / lag(people) OVER (ORDER BY n), 1) AS pct_of_previous_step
FROM s UNPIVOT (people FOR step IN (landing, account, app_open, trial, paid))
  JOIN (VALUES ('landing', 1), ('account', 2), ('app_open', 3), ('trial', 4), ('paid', 5)) o(step, n) USING (step)
ORDER BY n;

-- name: checkout_funnel
-- The in-app checkout flow, strict order, per app device, all cohorts.
-- Median minutes between steps.
WITH s AS (
  SELECT count(*) FILTER (WHERE t_paywall IS NOT NULL) AS paywall,
    count(*) FILTER (WHERE t_plan >= t_paywall) AS plan_selected,
    count(*) FILTER (WHERE t_plan >= t_paywall AND t_sheet >= t_plan) AS sheet_opened,
    count(*) FILTER (WHERE t_plan >= t_paywall AND t_sheet >= t_plan AND t_submitted >= t_sheet) AS submitted,
    count(*) FILTER (WHERE t_plan >= t_paywall AND t_sheet >= t_plan AND t_submitted >= t_sheet
                       AND t_succeeded >= t_submitted) AS succeeded,
    median(epoch(t_plan - t_paywall) / 60) FILTER (WHERE t_plan >= t_paywall) AS min_paywall_to_plan,
    median(epoch(t_sheet - t_plan) / 60) FILTER (WHERE t_sheet >= t_plan) AS min_plan_to_sheet,
    median(epoch(t_submitted - t_sheet) / 60) FILTER (WHERE t_submitted >= t_sheet) AS min_sheet_to_submit,
    median(epoch(t_succeeded - t_submitted) / 60) FILTER (WHERE t_succeeded >= t_submitted) AS min_submit_to_success
  FROM devices)
SELECT * FROM s;

-- name: payment_success_by_platform_and_week
-- Submitted to succeeded, strict checkout order, per device, by platform and
-- cohort week. Look for the weeks where one platform drops.
WITH d AS (
  SELECT platform, cohort_week,
    t_plan >= t_paywall AND t_sheet >= t_plan AND t_submitted >= t_sheet AS submitted,
    t_plan >= t_paywall AND t_sheet >= t_plan AND t_submitted >= t_sheet AND t_succeeded >= t_submitted AS succeeded
  FROM devices WHERE t_paywall IS NOT NULL)
SELECT cohort_week,
  count(*) FILTER (WHERE submitted AND platform = 'Android') AS android_submitted,
  round(100 * count(*) FILTER (WHERE succeeded AND platform = 'Android')
            / count(*) FILTER (WHERE submitted AND platform = 'Android'), 1) AS android_success_pct,
  count(*) FILTER (WHERE submitted AND platform = 'iOS') AS ios_submitted,
  round(100 * count(*) FILTER (WHERE succeeded AND platform = 'iOS')
            / count(*) FILTER (WHERE submitted AND platform = 'iOS'), 1) AS ios_success_pct
FROM d GROUP BY 1 ORDER BY 1;

-- name: days_between_steps
-- Median days between first occurrences, ordered pairs only, entry cohorts 1-20.
SELECT
  round(median(epoch(t_account - t_landing) / 86400) FILTER (WHERE t_account >= t_landing), 2) AS landing_to_account,
  round(median(epoch(t_open - t_account) / 86400) FILTER (WHERE t_open >= t_account), 2) AS account_to_app_open,
  round(median(epoch(t_trial - t_open) / 86400) FILTER (WHERE t_trial >= t_open), 2) AS app_open_to_trial,
  round(median(epoch(t_paid_monthly - t_trial) / 86400) FILTER (WHERE t_paid_monthly >= t_trial), 2) AS trial_to_paid
FROM people WHERE cohort_week BETWEEN 1 AND 20;
