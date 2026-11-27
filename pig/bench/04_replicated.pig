-- 04_build_facts.pig : cleaned data + dimensions -> fact tables
SET job.name 'raildw_04_build_facts';

rmf $OUT/bench_fact_train_run;
rmf $OUT/bench_fact_booking;
rmf $OUT/bench_dq_facts;

-- dimension keys used for integrity checks
dt = LOAD '$OUT/dim_train' USING PigStorage(',') AS (
    train_no:int, train_name:chararray, train_type:chararray, source:chararray,
    destination:chararray, route:chararray, zone:chararray, distance_km:int, dep_hour:int);
d_train = FOREACH dt GENERATE train_no;

ds = LOAD '$OUT/dim_station' USING PigStorage(',') AS (
    station_code:chararray, station_name:chararray, city:chararray, state:chararray,
    zone:chararray, latitude:double, longitude:double);
st_from = FOREACH ds GENERATE station_code AS code;
st_to = FOREACH ds GENERATE station_code AS code;

-- ===== fact_train_run =====
runs = LOAD '$OUT/runs_clean' USING PigStorage(',') AS (
    run_id:chararray, run_date:chararray, date_key:int, train_no:int,
    dep_delay_min:int, arr_delay_min:int, is_cancelled:int, seats_total:int, seats_booked:int);

jr = JOIN runs BY train_no, d_train BY train_no USING 'replicated';
fact_train_run = FOREACH jr GENERATE
    runs::run_id AS run_id,
    runs::date_key AS date_key,
    runs::train_no AS train_no,
    runs::dep_delay_min AS dep_delay_min,
    runs::arr_delay_min AS arr_delay_min,
    runs::is_cancelled AS is_cancelled,
    runs::seats_total AS seats_total,
    runs::seats_booked AS seats_booked,
    (double)runs::seats_booked * 100.0 / (double)runs::seats_total AS occupancy_pct,
    (((runs::arr_delay_min >= 15) AND (runs::is_cancelled == 0)) ? 1 : 0) AS is_late15;

-- ===== fact_booking =====
bk = LOAD '$OUT/bookings_clean' USING PigStorage(',') AS (
    pnr:chararray, booking_date:chararray, journey_date:chararray, date_key:int,
    train_no:int, class_code:chararray, from_station:chararray, to_station:chararray,
    fare:int, age_group:chararray, status:chararray);

j1 = JOIN bk BY train_no, d_train BY train_no USING 'replicated';
b1 = FOREACH j1 GENERATE bk::pnr AS pnr, bk::date_key AS date_key, bk::train_no AS train_no,
    bk::class_code AS class_code, bk::from_station AS from_station,
    bk::to_station AS to_station, bk::fare AS fare, bk::age_group AS age_group,
    bk::status AS status;

j2 = JOIN b1 BY from_station, st_from BY code USING 'replicated';
b2 = FOREACH j2 GENERATE b1::pnr AS pnr, b1::date_key AS date_key, b1::train_no AS train_no,
    b1::class_code AS class_code, b1::from_station AS from_station,
    b1::to_station AS to_station, b1::fare AS fare, b1::age_group AS age_group,
    b1::status AS status;

j3 = JOIN b2 BY to_station, st_to BY code USING 'replicated';
fact_booking = FOREACH j3 GENERATE b2::pnr AS pnr, b2::date_key AS date_key,
    b2::train_no AS train_no, b2::class_code AS class_code,
    b2::from_station AS from_station, b2::to_station AS to_station,
    b2::fare AS fare, b2::age_group AS age_group, b2::status AS status;

-- ===== row counts (difference = rows dropped for broken keys) =====
g1 = GROUP runs ALL;
c1 = FOREACH g1 GENERATE 'runs_clean_in' AS metric, COUNT_STAR(runs) AS value;
g2 = GROUP fact_train_run ALL;
c2 = FOREACH g2 GENERATE 'fact_train_run_rows' AS metric, COUNT_STAR(fact_train_run) AS value;
g3 = GROUP bk ALL;
c3 = FOREACH g3 GENERATE 'bookings_clean_in' AS metric, COUNT_STAR(bk) AS value;
g4 = GROUP fact_booking ALL;
c4 = FOREACH g4 GENERATE 'fact_booking_rows' AS metric, COUNT_STAR(fact_booking) AS value;
stats = UNION c1, c2, c3, c4;

STORE fact_train_run INTO '$OUT/bench_fact_train_run' USING PigStorage(',');
STORE fact_booking INTO '$OUT/bench_fact_booking' USING PigStorage(',');
STORE stats INTO '$OUT/bench_dq_facts' USING PigStorage(',');
