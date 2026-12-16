-- 04 checks: sanity checks to make sure the star schema makes sense

-- look up all versions of station 34 ordered by when they first appeared
SELECT station_key, station_id, name, capacity, first_seen, last_seen
FROM dublin_bikes.mart.dim_station
WHERE station_id = 34
ORDER BY first_seen;

-- left join fact_station_status to dim_date and dim_time to count any unmatched keys
SELECT COUNT(*) AS missing_dims
FROM dublin_bikes.mart.fact_station_status f
LEFT JOIN dublin_bikes.mart.dim_date d ON f.date_key = d.date_key
LEFT JOIN dublin_bikes.mart.dim_time t ON f.hour_key = t.hour_key
WHERE d.date_key IS NULL OR t.hour_key IS NULL;

-- group quarantined rows by failed_rule to see which quality checks triggered
SELECT failed_rule, COUNT(*) AS row_count
FROM dublin_bikes.mart.station_status_quarantine
GROUP BY failed_rule;

-- first real insight: how full stations are by weekday and time band
SELECT d.weekday_name, t.time_band,
       ROUND(AVG(f.bikes / f.capacity * 100), 1) AS avg_pct_full
FROM dublin_bikes.mart.fact_station_status f
JOIN dublin_bikes.mart.dim_date d ON f.date_key = d.date_key
JOIN dublin_bikes.mart.dim_time t ON f.hour_key = t.hour_key
GROUP BY d.weekday_num, d.weekday_name, t.time_band
ORDER BY d.weekday_num, avg_pct_full;