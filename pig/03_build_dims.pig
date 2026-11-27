-- 03_build_dims.pig : reference files -> dimension tables
SET job.name 'raildw_03_build_dims';

rmf $OUT/dim_station;
rmf $OUT/dim_class;
rmf $OUT/dim_train;
rmf $OUT/dim_date;
rmf $OUT/dq_dims;

-- dim_station
stn = LOAD '$IN/stations.csv' USING PigStorage(',') AS (
    station_code:chararray, station_name:chararray, city:chararray, state:chararray,
    zone:chararray, latitude:double, longitude:double);
dim_station = DISTINCT stn;

-- dim_class
cls = LOAD '$IN/classes.csv' USING PigStorage(',') AS (
    class_code:chararray, class_name:chararray, fare_per_km:double);
dim_class = DISTINCT cls;

-- dim_train (adds a route column like NDLS-HWH)
trn = LOAD '$IN/trains.csv' USING PigStorage(',') AS (
    train_no:int, train_name:chararray, train_type:chararray, source:chararray,
    destination:chararray, zone:chararray, distance_km:int, dep_hour:int);
dim_train = FOREACH trn GENERATE train_no, train_name, train_type, source, destination,
    CONCAT(CONCAT(source, '-'), destination) AS route, zone, distance_km, dep_hour;

-- dim_date (derived step by step from the calendar file)
cal = LOAD '$IN/calendar.csv' USING PigStorage(',') AS (
    d:chararray, is_festival:int, festival_name:chararray);
dd1 = FOREACH cal GENERATE REPLACE(d, '-', '') AS dk, d AS full_date,
    ToDate(d, 'yyyy-MM-dd') AS dt, is_festival, festival_name;
dd2 = FOREACH dd1 GENERATE (int)dk AS date_key, full_date,
    GetYear(dt) AS year_no, GetMonth(dt) AS month_no, GetDay(dt) AS day_no,
    ToString(dt, 'e') AS dow_s, is_festival, festival_name;
dd3 = FOREACH dd2 GENERATE date_key, full_date, year_no, month_no, day_no,
    (((month_no - 1) / 3) + 1) AS quarter_no, (int)dow_s AS dow_no,
    is_festival, festival_name;
dim_date = FOREACH dd3 GENERATE date_key, full_date, year_no, month_no, day_no, quarter_no,
    dow_no,
    ((dow_no >= 6) ? 1 : 0) AS is_weekend,
    ((month_no == 12 OR month_no <= 2) ? 'Winter' :
        ((month_no <= 5) ? 'Summer' : ((month_no <= 9) ? 'Monsoon' : 'Post-Monsoon'))) AS season,
    is_festival,
    ((festival_name IS NULL) ? '' : festival_name) AS festival_name;

-- row-count check
g1 = GROUP dim_station ALL;
c1 = FOREACH g1 GENERATE 'dim_station' AS metric, COUNT_STAR(dim_station) AS value;
g2 = GROUP dim_class ALL;
c2 = FOREACH g2 GENERATE 'dim_class' AS metric, COUNT_STAR(dim_class) AS value;
g3 = GROUP dim_train ALL;
c3 = FOREACH g3 GENERATE 'dim_train' AS metric, COUNT_STAR(dim_train) AS value;
g4 = GROUP dim_date ALL;
c4 = FOREACH g4 GENERATE 'dim_date' AS metric, COUNT_STAR(dim_date) AS value;
stats = UNION c1, c2, c3, c4;

STORE dim_station INTO '$OUT/dim_station' USING PigStorage(',');
STORE dim_class INTO '$OUT/dim_class' USING PigStorage(',');
STORE dim_train INTO '$OUT/dim_train' USING PigStorage(',');
STORE dim_date INTO '$OUT/dim_date' USING PigStorage(',');
STORE stats INTO '$OUT/dq_dims' USING PigStorage(',');
