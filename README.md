# Funnel analytics: the SQL from the video

These are the SQL queries from the YouTube video "Funnel analytics: all you need to know" ([watch it]([VIDEO LINK])). Run them on the example data to rebuild each funnel from the video, then change them and try your own definitions. The queries are written for DuckDB, but the ideas carry over to any data warehouse.

The data is synthetic. It describes a made-up subscription app: people land on the website, create an account, open the app, start a 14-day trial and pay. It covers 26 weeks in 2025 and contains no real customer or company data.

## What's in here

| Path | What it is |
| --- | --- |
| `sql/setup.sql` | Shared views every level uses: the identify map, one identity per row, one row per person, one row per app device |
| `sql/level_1.sql` … `sql/level_6.sql` | The queries for each level of the video |
| `sql/level_5_duckdb_self_join.sql`, `sql/level_5_duckdb_window.sql`, `sql/clickhouse/level_5_window_funnel.sql` | The three ways to write the same funnel from Level 5 |
| `run_queries.py` | Runs `setup.sql` and then any level file, and prints each result as a table |

## Get the data

The dataset is free on the Propel website: [get the funnel dataset]([DATASET SIGNUP LINK]). Leave your email and you get the download, a funnel quiz by email and a cheat sheet.

The download has two copies of the same tracked events. Put either one into this folder:

- `visible.duckdb`: one DuckDB table, `funnel_observed_events`, with 145,075 rows
- `visible/funnel_observed_events/`: the same rows as Parquet files, one folder per month

## Run it

You need [uv](https://docs.astral.sh/uv/) or a Python with `duckdb` installed. From this folder:

```bash
uv run --with duckdb python run_queries.py sql/level_1.sql
uv run --with duckdb python run_queries.py sql/level_*.sql
```

The ClickHouse version of the Level 5 funnel runs through chDB:

```bash
uv run --with chdb python -c "import chdb; print(chdb.query(open('sql/clickhouse/level_5_window_funnel.sql').read(), 'CSV'), end='')"
```

To use the DuckDB command line instead, open the database and read the setup file first:

```bash
duckdb -readonly visible.duckdb -c ".read sql/setup.sql" -c ".read sql/level_1.sql"
```

`run_queries.py` uses `visible.duckdb` when it exists and the Parquet files otherwise. Both give the same results.

## The table

One row per tracked event.

| Column | Meaning |
| --- | --- |
| `event_id` | Unique ID of the tracked row |
| `anonymous_id` | Browser ID on web events |
| `user_id` | Account ID, set from account creation onwards when the tracking kept it |
| `device_id` | App device ID on app events |
| `event_name` | What happened, such as `landing_page_visit`, `account_created`, `app_first_open`, `trial_started`, `paid_conversion` |
| `event_time` | When it happened (UTC) |
| `channel` | Marketing channel: `google_search`, `meta`, `organic`, `referral`, `tiktok` |
| `platform` | `web`, `iOS` or `Android` |
| `landing_page_version` | Landing page `A` or `B` |
| `cohort_week` | The week the person entered, 1 to 26 |
| `plan`, `billing_period` | Subscription plan, `monthly` or `annual`, on rows where it is known |
| `referral_code` | Code on referral invites |

The checkout steps inside the app are `paywall_viewed`, `plan_selected`, `payment_sheet_opened`, `payment_submitted`, `payment_succeeded` and `payment_failed`. After the first payment come `subscription_renewed`, `subscription_churned` and `subscription_reactivated`.

## How identity works

The website and the app use different IDs, so you have to connect them yourself.

- Web events carry a browser `anonymous_id` and no `device_id`. App events carry a `device_id` and no `anonymous_id`.
- Before signup, web rows have no `user_id`. The `account_created` row carries both the `anonymous_id` and the new `user_id`. That row is the identify link.
- Later rows may carry the `user_id`. About three quarters of app first opens kept it; the rest lost the link from web to app.
- People who declined consent on the website left no rows at all.

`sql/setup.sql` builds the identify map from the `account_created` rows. Web rows go through that map, visitors who never sign up stay under their `anonymous_id` and still count as entrants, and app rows continue only through a tracked `user_id`. A funnel keyed on `device_id` alone finds nobody who went from landing to paid, because web rows never carry it (Level 2 shows this).

## Funnel rules used in the queries

- **Strict order** means each step happened after the one before: landing → account → app open → trial → paid.
- **Open funnel** counts anyone who ever reached a step, whatever step they joined at.
- People funnels count distinct identities. Event volumes count rows.
- Annual buyers skip the trial, not the payment.
- **The data ends at the end of cohort week 26 (6 July 2025, 23:59:59 UTC).** Recent cohorts have had less time to finish a 14-day trial or retry a payment, so most queries use entry cohorts 1 to 20, where every trial has 30 days of data.

## Numbers that differ from the video

We generated this data, so we also know what really happened to every person. Most example numbers in Levels 1, 3 and 6, and the "really" side of each comparison in Level 4, come from that full picture. **That full picture is not part of this download.** You only get the tracked data, as you would from your own tracking.

So your queries give the tracked numbers. Your Level 1 funnel, for example, shows 28,074 people at the start and 327 who pay: the numbers from Level 5, not from Level 1. That gap is the point of Level 4. The counts are lower and noisier, but the planted problems still show up: the Android payment bug, the campaign spike, the channel shift and the landing page test.

A few Level 4 numbers can't be rebuilt from tracked data at all: the people who left no trace, the rows lost to declined consent, and the "really 59%" app open rate. The Level 4 queries show what you can find from the tracking alone: lost web-to-app links, duplicates from retries, and bot-like traffic.
