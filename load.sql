-- 02 load: upload check and loading the csv files into raw tables

-- list the staged csv files to verify the upload
LIST @dublin_bikes.raw.bikes_stage;

-- infer_schema reads the header of one file and works out the column types,
-- so i don't have to type out every column by hand
CREATE OR REPLACE TABLE dublin_bikes.raw.station_status_raw
  USING TEMPLATE (
    SELECT ARRAY_AGG(OBJECT_CONSTRUCT(*))
    FROM TABLE(INFER_SCHEMA(
      LOCATION => '@dublin_bikes.raw.bikes_stage',
      FILE_FORMAT => 'dublin_bikes.raw.csv_fmt',
      FILES => ('dublin-bikes_station_status_012026.csv')))
  );

-- load the monthly station status files using a pattern that skips dublin.csv
COPY INTO dublin_bikes.raw.station_status_raw
  FROM @dublin_bikes.raw.bikes_stage
  PATTERN = '.*station_status_.*[.]csv'
  FILE_FORMAT = (FORMAT_NAME = 'dublin_bikes.raw.csv_fmt')
  MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE;

-- same thing for the static station list
CREATE OR REPLACE TABLE dublin_bikes.raw.station_static_raw
  USING TEMPLATE (
    SELECT ARRAY_AGG(OBJECT_CONSTRUCT(*))
    FROM TABLE(INFER_SCHEMA(
      LOCATION => '@dublin_bikes.raw.bikes_stage',
      FILE_FORMAT => 'dublin_bikes.raw.csv_fmt',
      FILES => ('dublin.csv')))
  );

COPY INTO dublin_bikes.raw.station_static_raw
  FROM @dublin_bikes.raw.bikes_stage
  FILES = ('dublin.csv')
  FILE_FORMAT = (FORMAT_NAME = 'dublin_bikes.raw.csv_fmt')
  MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE;

-- quick row count check after loading
SELECT COUNT(*) AS readings FROM dublin_bikes.raw.station_status_raw;
SELECT COUNT(*) AS stations FROM dublin_bikes.raw.station_static_raw;