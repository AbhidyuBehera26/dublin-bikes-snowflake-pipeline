-- 03 star schema: turn the raw readings into a fact table + dimensions

-- the csv headers are lowercase so snowflake made the column names
-- case sensitive, meaning i'd have to put "station_id" in quotes every time.
-- easier to just rename them all once in a view and use that instead
CREATE OR REPLACE VIEW dublin_bikes.raw.v_station_status AS
SELECT
  "system_id"           AS system_id,
  "last_reported"       AS last_reported,
  "station_id"          AS station_id,
  "num_bikes_available" AS num_bikes_available,
  "num_docks_available" AS num_docks_available,
  "is_installed"        AS is_installed,
  "is_renting"          AS is_renting,
  "is_returning"        AS is_returning,
  "name"                AS name,
  "short_name"          AS short_name,
  "address"             AS address,
  "lat"                 AS lat,
  "lon"                 AS lon,
  "region_id"           AS region_id,
  "capacity"            AS capacity
FROM dublin_bikes.raw.station_status_raw;

-- dim_station: group by station attributes so any change creates a new version
-- and give each version its own surrogate key with its first and last seen dates
CREATE OR REPLACE TABLE dublin_bikes.mart.dim_station AS
SELECT
  ROW_NUMBER() OVER (ORDER BY station_id, MIN(last_reported)) AS station_key,
  station_id,
  name,
  address,
  capacity,
  AVG(lat) AS lat,
  AVG(lon) AS lon,
  MIN(last_reported) AS first_seen,
  MAX(last_reported) AS last_seen
FROM dublin_bikes.raw.v_station_status
GROUP BY station_id, name, address, capacity;

-- dim_date: build a continuous calendar table for 181 days starting 2026-01-01
-- using generator + row_number + dateadd so every date has a row even if no readings exist
CREATE OR REPLACE TABLE dublin_bikes.mart.dim_date AS
SELECT
  TO_NUMBER(TO_CHAR(d, 'YYYYMMDD')) AS date_key,
  d AS full_date,
  MONTH(d) AS month_num,
  MONTHNAME(d) AS month_name,
  DAYOFWEEKISO(d) AS weekday_num,   -- 1 = monday, 7 = sunday
  DAYNAME(d) AS weekday_name,
  CASE WHEN DAYOFWEEKISO(d) >= 6 THEN TRUE ELSE FALSE END AS is_weekend
FROM (
  SELECT DATEADD(day, ROW_NUMBER() OVER (ORDER BY SEQ4()) - 1, '2026-01-01'::DATE) AS d
  FROM TABLE(GENERATOR(ROWCOUNT => 181))
);

-- dim_time: generate hours 0 to 23 once in a subquery with generator + row_number,
-- then bucket each hour into a time_band using a case statement
CREATE OR REPLACE TABLE dublin_bikes.mart.dim_time AS
SELECT
  h AS hour_key,
  h AS hour_of_day,
  CASE
    WHEN h BETWEEN 7 AND 9 THEN 'morning peak'
    WHEN h BETWEEN 10 AND 15 THEN 'daytime'
    WHEN h BETWEEN 16 AND 18 THEN 'evening peak'
    ELSE 'off peak'
  END AS time_band
FROM (
  SELECT ROW_NUMBER() OVER (ORDER BY SEQ4()) - 1 AS h
  FROM TABLE(GENERATOR(ROWCOUNT => 24))
);

-- quality rules (in priority order):
-- each row gets the first rule it breaks, or NULL if it's fine
CREATE OR REPLACE TEMPORARY TABLE dublin_bikes.mart.checked AS
SELECT *,
  CASE
    WHEN station_id IS NULL OR last_reported IS NULL THEN 'missing_key'
    WHEN num_bikes_available IS NULL OR num_docks_available IS NULL
      OR capacity IS NULL THEN 'missing_value'
    WHEN num_bikes_available < 0 OR num_docks_available < 0 THEN 'negative_count'
    WHEN capacity <= 0 THEN 'zero_capacity'
    WHEN num_bikes_available + num_docks_available > capacity THEN 'over_capacity'
  END AS failed_rule
FROM dublin_bikes.raw.v_station_status;

-- bad rows go to quarantine instead of being deleted
CREATE OR REPLACE TABLE dublin_bikes.mart.station_status_quarantine AS
SELECT * FROM dublin_bikes.mart.checked
WHERE failed_rule IS NOT NULL;

-- fact table: one row per clean reading, linked to the 3 dimensions
CREATE OR REPLACE TABLE dublin_bikes.mart.fact_station_status AS
SELECT
  ds.station_key,
  TO_NUMBER(TO_CHAR(c.last_reported, 'YYYYMMDD')) AS date_key,
  HOUR(c.last_reported) AS hour_key,
  c.last_reported AS reported_at,
  c.num_bikes_available AS bikes,
  c.num_docks_available AS docks,
  c.capacity,
  GREATEST(c.capacity - c.num_bikes_available - c.num_docks_available, 0)
    AS out_of_service_slots,
  c.is_installed
FROM dublin_bikes.mart.checked c
JOIN dublin_bikes.mart.dim_station ds
  ON c.station_id = ds.station_id
  AND c.name = ds.name
  AND c.capacity = ds.capacity
  AND EQUAL_NULL(c.address, ds.address)
WHERE c.failed_rule IS NULL;

-- sanity checks on the dimensions
-- check the total day count and date range in dim_date
SELECT COUNT(*) AS days, MIN(full_date) AS first_day, MAX(full_date) AS last_day
FROM dublin_bikes.mart.dim_date;

-- list all hours and their assigned time bands from dim_time
SELECT * FROM dublin_bikes.mart.dim_time ORDER BY hour_key;

-- compare row counts across raw, fact, and quarantine to verify no rows were dropped
SELECT
  (SELECT COUNT(*) FROM dublin_bikes.raw.v_station_status) AS raw_rows,
  (SELECT COUNT(*) FROM dublin_bikes.mart.fact_station_status) AS fact_rows,
  (SELECT COUNT(*) FROM dublin_bikes.mart.station_status_quarantine) AS quarantine_rows;