-- 05 station map: one row per station with its location and how full it usually is,
-- exported to csv so i can map it in qgis
SELECT
  ds.station_key,
  ds.station_id,
  ds.name,
  ds.lat,
  ds.lon,
  ds.capacity,
  COUNT(*) AS readings,
  -- same calc as the power bi measure: total bikes / total capacity
  ROUND(SUM(f.bikes) / SUM(f.capacity) * 100, 1) AS avg_pct_full
FROM dublin_bikes.mart.fact_station_status f
JOIN dublin_bikes.mart.dim_station ds
  ON f.station_key = ds.station_key
GROUP BY ds.station_key, ds.station_id, ds.name, ds.lat, ds.lon, ds.capacity
ORDER BY avg_pct_full;