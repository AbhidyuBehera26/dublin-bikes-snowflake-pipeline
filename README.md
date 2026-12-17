# Dublin Bikes Data Pipeline (Snowflake + Power BI + QGIS)

A data engineering project I built in Snowflake to take 6 months of Dublin Bikes station status CSVs (Jan–Jun 2026), clean and validate the readings, model them into a star schema, and visualise station availability in Power BI and QGIS.

## Project Structure

- [`setup.sql`](setup.sql) — creates the `bikes_wh` warehouse, `dublin_bikes` database (`raw` and `mart` schemas), CSV file format, and internal stage
- [`load.sql`](load.sql) — infers the schema from the staged CSVs and loads the raw tables
- [`describe.sql`](describe.sql) — quick check of the inferred column names and data types in `station_status_raw`
- [`star_schema.sql`](star_schema.sql) — builds the cleaned view, dimension tables, quality-checked quarantine table, and fact table
- [`checks.sql`](checks.sql) — sanity checks and initial weekday/time-band analysis
- [`station_map.sql`](station_map.sql) — aggregates average % full per station with lat/lon for mapping in QGIS
- [`dublin_bikes_dashboard.pbix`](dublin_bikes_dashboard.pbix) — Power BI dashboard connected to the `mart` schema
- [`dublin_bikes_map.qgz`](dublin_bikes_map.qgz) — QGIS project mapping station availability across Dublin
- `screenshots/` — query outputs, Power BI dashboard, and QGIS map screenshots

---

## Step 1: Environment Setup (`setup.sql`)

I set up an `XSMALL` warehouse (`bikes_wh`) with `AUTO_SUSPEND = 60` and `AUTO_RESUME = TRUE` so I wouldn't burn through Snowflake trial credits when leaving tabs idle. The database is split into two schemas:

- `dublin_bikes.raw` for the CSV stage, file format, and raw landing tables
- `dublin_bikes.mart` for the star schema tables and quarantine table

The CSV file format (`csv_fmt`) uses `PARSE_HEADER = TRUE` and `EMPTY_FIELD_AS_NULL = TRUE` so empty values come in as `NULL` instead of blank strings.

---

## Step 2: Loading the Raw Data (`load.sql`)

After uploading the 6 monthly station status CSVs (`012026` to `062026`) and the static station list (`dublin.csv`) into `@dublin_bikes.raw.bikes_stage`, I used `INFER_SCHEMA` so I didn't have to manually type out every column definition, then loaded everything with `COPY INTO` and `MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE`.

- **3,412,090** raw readings loaded into `station_status_raw`
- **110** stations loaded into `station_static_raw`

![Raw readings row count](screenshots/02_raw_readings_count.png)

![Raw stations row count](screenshots/02_raw_stations_count.png)

---

## Step 3: Star Schema & Data Quality (`star_schema.sql`)

Because the CSV headers were lowercase, `INFER_SCHEMA` created case-sensitive quoted column names (like `"station_id"`). Instead of quoting every column in every query, I wrapped `station_status_raw` in a view (`v_station_status`) to rename them cleanly once.

From there, I built the star schema in `dublin_bikes.mart`:

- **`dim_station`** — groups by `(station_id, name, address, capacity)` so if a station changes name or capacity over time, it gets a new `station_key` with `first_seen` and `last_seen` timestamps.
- **`dim_date`** — continuous 181-day calendar from `2026-01-01` to `2026-06-30` generated with `GENERATOR`, `ROW_NUMBER()`, and `DATEADD` so days with missing data still show up in reports.
- **`dim_time`** — 24 rows (`0` to `23`) bucketed into `morning peak` (7–9), `daytime` (10–15), `evening peak` (16–18), and `off peak`.
- **`checked` & `station_status_quarantine`** — applies 5 ordered data quality rules (`missing_key`, `missing_value`, `negative_count`, `zero_capacity`, `over_capacity`). Any row that fails a rule goes to `station_status_quarantine` instead of being silently dropped.
- **`fact_station_status`** — clean readings joined to `dim_station`, `dim_date`, and `dim_time`, with an `out_of_service_slots` calculation (`GREATEST(capacity - bikes - docks, 0)`).

### Reconciliation Check

Every raw row is accounted for between the fact table and quarantine (`3,411,988 + 102 = 3,412,090`):

![Reconciliation check](screenshots/03_reconciliation.png)

---

## Step 4: Sanity Checks (`checks.sql`)

I ran a few checks on the `mart` tables to make sure the joins and quality rules worked as expected:

1. **Missing dimension keys (`0` missing)** — left-joining `fact_station_status` to `dim_date` and `dim_time` returned `0` unmatched rows.

![Missing dimension keys check](screenshots/04_missing_dims.png)

2. **Quarantine breakdown (`102` rows)** — all 102 quarantined rows failed the `over_capacity` rule (`num_bikes_available + num_docks_available > capacity`).

![Quarantine rule breakdown](screenshots/04_quarantine_rules.png)

3. **Station versioning (Station 34)** — checking `station_id = 34` confirms it was captured as two separate versions when it changed from **PORTOBELLO HARBOUR** (capacity `30`, Jan 1–13) to **LENNOX STREET** (capacity `40`, Feb 12–Jun 30).

![Station 34 versions](screenshots/04_station_34_versions.png)

4. **Average % full by weekday and time band** — quick SQL aggregation before moving into Power BI.

![Weekday and time band analysis](screenshots/04_weekday_time_band.png)

---

## Step 5: Power BI Dashboard (`dublin_bikes_dashboard.pbix`)

I connected Power BI to the `dublin_bikes.mart` star schema to explore usage patterns across the 6 months:

- **3.41M** clean readings analysed with an overall average station fullness of **37.43%**
- Clear weekday commuter pattern: availability drops sharply during the **morning peak** (around 7–9 AM) and **evening peak** (around 4–6 PM), while weekends follow a smoother midday curve
- Identified the **10 emptiest stations** on average, led by **Fitzwilliam Square East (8.7%)**, **Hardwicke Place (10.5%)**, and **Mountjoy Square East (11.1%)**

![Power BI Dublin Bikes Dashboard](screenshots/05_powerbi_dashboard.png)

---

## Step 6: Spatial Station Map in QGIS (`station_map.sql`, `dublin_bikes_map.qgz`)

To see how station fullness varies geographically across the city, I ran [`station_map.sql`](station_map.sql) to aggregate one row per station version with `lat`, `lon`, `capacity`, `readings`, and `avg_pct_full`, exported the result to CSV, and plotted it in QGIS over an OpenStreetMap basemap (`dublin_bikes_map.qgz`):

- Stations along the Liffey and central transit hubs (such as Heuston, Connolly, and Tara Street) stay fuller on average (**43–70%**)
- Outer northside and southside stations (around Phibsborough, Grangegorman, and Fitzwilliam/Portobello) tend to sit much emptier (**9–32%**)

![QGIS Dublin Bikes Station Map](screenshots/06_qgis_station_map.png)
