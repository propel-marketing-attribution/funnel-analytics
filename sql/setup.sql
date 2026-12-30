-- Shared views for every level. run_queries.py runs this file first.
-- Source: the tracked table funnel_observed_events (one row per tracked event).
-- The data ends at the cutoff: the end of cohort week 26, 2025-07-06 23:59:59 UTC.

SET TimeZone = 'UTC';

CREATE OR REPLACE TEMP MACRO cutoff() AS TIMESTAMPTZ '2025-07-06 23:59:59.999999+00';

-- The identify map: a tracked account_created row carries both the anonymous
-- web ID and the new account ID.
CREATE OR REPLACE TEMP VIEW identify_map AS
SELECT anonymous_id, min(user_id) AS user_id
FROM funnel_observed_events
WHERE event_name = 'account_created' AND anonymous_id IS NOT NULL AND user_id IS NOT NULL
GROUP BY 1;

-- One public identity per row. Web rows go through the identify map; visitors
-- who never sign up stay under their anonymous ID; app rows continue only
-- through a tracked user_id (app rows without one have no identity here).
CREATE OR REPLACE TEMP VIEW public_events AS
SELECT o.*,
  CASE WHEN o.platform = 'web'
    THEN coalesce(i.user_id, o.user_id, o.anonymous_id)
    ELSE o.user_id END AS public_identity
FROM funnel_observed_events o LEFT JOIN identify_map i USING (anonymous_id);

-- One row per public identity: entry cohort, first landing channel and page,
-- app platform, and the first time each journey step happened.
CREATE OR REPLACE TEMP VIEW people AS
SELECT public_identity,
  min(cohort_week) AS cohort_week,
  coalesce(arg_min(channel, event_time) FILTER (WHERE event_name = 'landing_page_visit'),
           arg_min(channel, event_time)) AS channel,
  coalesce(arg_min(landing_page_version, event_time) FILTER (WHERE event_name = 'landing_page_visit'),
           arg_min(landing_page_version, event_time)) AS page,
  max(platform) FILTER (WHERE platform IN ('iOS', 'Android')) AS app_platform,
  min(event_time) FILTER (WHERE event_name = 'landing_page_visit') AS t_landing,
  min(event_time) FILTER (WHERE event_name = 'account_created') AS t_account,
  min(event_time) FILTER (WHERE event_name = 'app_first_open') AS t_open,
  min(event_time) FILTER (WHERE event_name = 'trial_started') AS t_trial,
  min(event_time) FILTER (WHERE event_name = 'paid_conversion' AND plan = 'monthly') AS t_paid_monthly,
  min(event_time) FILTER (WHERE event_name = 'paid_conversion') AS t_paid
FROM public_events
WHERE public_identity IS NOT NULL
GROUP BY 1;

-- One row per app device. Every app event carries device_id, so the in-app
-- checkout steps are complete per device even when the account link is lost.
CREATE OR REPLACE TEMP VIEW devices AS
SELECT device_id,
  any_value(platform) AS platform,
  min(cohort_week) AS cohort_week,
  min(event_time) FILTER (WHERE event_name = 'paywall_viewed') AS t_paywall,
  min(event_time) FILTER (WHERE event_name = 'plan_selected') AS t_plan,
  min(event_time) FILTER (WHERE event_name = 'payment_sheet_opened') AS t_sheet,
  min(event_time) FILTER (WHERE event_name = 'payment_submitted') AS t_submitted,
  min(event_time) FILTER (WHERE event_name = 'payment_succeeded') AS t_succeeded
FROM funnel_observed_events
WHERE device_id IS NOT NULL
GROUP BY 1;
