-- 01 setup: create the warehouse, database, schemas, file format and stage

-- xsmall is the cheapest size and auto-suspends after 60s idle
-- so we don't burn through trial credits
CREATE WAREHOUSE IF NOT EXISTS bikes_wh
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE;

USE WAREHOUSE bikes_wh;

-- raw = csv data as it comes in, mart = the star schema tables later
CREATE DATABASE IF NOT EXISTS dublin_bikes;
CREATE SCHEMA IF NOT EXISTS dublin_bikes.raw;
CREATE SCHEMA IF NOT EXISTS dublin_bikes.mart;

USE SCHEMA dublin_bikes.raw;

-- the csv files have a header row, and some fields are empty
-- so treat those as NULL instead of empty strings
CREATE OR REPLACE FILE FORMAT dublin_bikes.raw.csv_fmt
  TYPE = CSV
  PARSE_HEADER = TRUE
  FIELD_OPTIONALLY_ENCLOSED_BY = '"'
  EMPTY_FIELD_AS_NULL = TRUE;

-- stage is basically a folder in snowflake to upload the csvs into
CREATE OR REPLACE STAGE dublin_bikes.raw.bikes_stage
  FILE_FORMAT = dublin_bikes.raw.csv_fmt;