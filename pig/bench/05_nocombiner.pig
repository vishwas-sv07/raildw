-- 05_analytics.pig : star schema -> analytical result tables
SET job.name 'raildw_05_analytics';
SET pig.exec.nocombiner true;

rmf $OUT/bench_an_train_delay;
rmf $OUT/bench_an_route_summary;
rmf $OUT/bench_an_zone_month;
rmf $OUT/bench_an_hour;
rmf $OUT/bench_an_class_rev;
rmf $OUT/bench_an_route_rev;
rmf $OUT/bench_an_month_rev;
rmf $OUT/bench_an_station_traffic;

-- LOAD the star schema
tr = LOAD '$OUT/fact_train_run' USING PigStorage(',') AS (
    run_id:chararray, date_key:int, train_no:int, dep_delay_min:int, arr_delay_min:int,
    is_cancelled:int, seats_total:int, seats_booked:int, occupancy_pct:double, is_late15:int);
bk = LOAD '$OUT/fact_booking' USING PigStorage(',') AS (
    pnr:chararray, date_key:int, train_no:int, class_code:chararray, from_station:chararray,
    to_station:chararray, fare:int, age_group:chararray, status:chararray);
dt = LOAD '$OUT/dim_train' USING PigStorage(',') AS (
    train_no:int, train_name:chararray, train_type:chararray, source:chararray,
    destination:chararray, route:chararray, zone:chararray, distance_km:int, dep_hour:int);
dd = LOAD '$OUT/dim_date' USING PigStorage(',') AS (
    date_key:int, full_date:chararray, year_no:int, month_no:int, day_no:int, quarter_no:int,
    dow_no:int, is_weekend:int, season:chararray, is_festival:int, festival_name:chararray);
ds = LOAD '$OUT/dim_station' USING PigStorage(',') AS (
    station_code:chararray, station_name:chararray, city:chararray, state:chararray,
    zone:chararray, latitude:double, longitude:double);
dc = LOAD '$OUT/dim_class' USING PigStorage(',') AS (
    class_code:chararray, class_name:chararray, fare_per_km:double);

-- ===== One wide table: each train run with its train and date attributes =====
j1 = JOIN tr BY train_no, dt BY train_no USING 'replicated';
w1 = FOREACH j1 GENERATE
    tr::train_no AS train_no, dt::train_name AS train_name, dt::train_type AS train_type,
    dt::route AS route, dt::zone AS zone, dt::dep_hour AS dep_hour,
    tr::date_key AS date_key, tr::arr_delay_min AS arr_delay_min,
    tr::is_cancelled AS is_cancelled, tr::is_late15 AS is_late15,
    tr::occupancy_pct AS occupancy_pct;
j2 = JOIN w1 BY date_key, dd BY date_key USING 'replicated';
run_wide = FOREACH j2 GENERATE
    w1::train_no AS train_no, w1::train_name AS train_name, w1::train_type AS train_type,
    w1::route AS route, w1::zone AS zone, w1::dep_hour AS dep_hour,
    dd::month_no AS month_no, dd::season AS season,
    w1::arr_delay_min AS arr_delay_min, w1::is_cancelled AS is_cancelled,
    w1::is_late15 AS is_late15, w1::occupancy_pct AS occupancy_pct;
ok_runs = FILTER run_wide BY is_cancelled == 0;

-- ===== A1: delay per train =====
g_train = GROUP ok_runs BY (train_no, train_name, train_type, route);
train_delay = FOREACH g_train GENERATE
    FLATTEN(group) AS (train_no, train_name, train_type, route),
    COUNT_STAR(ok_runs) AS runs,
    ROUND_TO(AVG(ok_runs.arr_delay_min), 2) AS avg_delay,
    ROUND_TO((double)SUM(ok_runs.is_late15) * 100.0 / COUNT_STAR(ok_runs), 2) AS pct_late15;
train_delay_sorted = ORDER train_delay BY avg_delay DESC;

-- ===== A2: route summary =====
g_route = GROUP run_wide BY route;
route_summary = FOREACH g_route {
    ok = FILTER run_wide BY is_cancelled == 0;
    GENERATE group AS route,
        COUNT_STAR(run_wide) AS runs,
        SUM(run_wide.is_cancelled) AS cancelled,
        ROUND_TO((double)SUM(run_wide.is_cancelled) * 100.0 / COUNT_STAR(run_wide), 2) AS cancel_pct,
        ROUND_TO(AVG(ok.arr_delay_min), 2) AS avg_delay,
        ROUND_TO(AVG(run_wide.occupancy_pct), 2) AS avg_occupancy;
};

-- ===== A3: zone x month =====
g_zm = GROUP run_wide BY (zone, month_no);
zone_month = FOREACH g_zm {
    ok = FILTER run_wide BY is_cancelled == 0;
    GENERATE FLATTEN(group) AS (zone, month_no),
        COUNT_STAR(run_wide) AS runs,
        SUM(run_wide.is_cancelled) AS cancelled,
        ROUND_TO(AVG(ok.arr_delay_min), 2) AS avg_delay;
};
zone_month_sorted = ORDER zone_month BY zone, month_no;

-- ===== A4: delay by departure hour =====
g_hour = GROUP run_wide BY dep_hour;
hour_delay = FOREACH g_hour {
    ok = FILTER run_wide BY is_cancelled == 0;
    GENERATE group AS dep_hour,
        COUNT_STAR(run_wide) AS runs,
        ROUND_TO(AVG(ok.arr_delay_min), 2) AS avg_delay;
};
hour_sorted = ORDER hour_delay BY dep_hour;

-- ===== Revenue: confirmed and RAC tickets only =====
paid = FILTER bk BY (status == 'CNF' OR status == 'RAC');

-- A5: revenue by class
g_class = GROUP paid BY class_code;
class_rev = FOREACH g_class GENERATE group AS class_code,
    COUNT_STAR(paid) AS tickets, SUM(paid.fare) AS revenue,
    ROUND_TO(AVG(paid.fare), 2) AS avg_fare;
cj = JOIN class_rev BY class_code, dc BY class_code USING 'replicated';
class_out = FOREACH cj GENERATE class_rev::class_code AS class_code,
    dc::class_name AS class_name, class_rev::tickets AS tickets,
    class_rev::revenue AS revenue, class_rev::avg_fare AS avg_fare;

-- A6: revenue by route
g_rroute = GROUP paid BY (from_station, to_station);
route_rev = FOREACH g_rroute GENERATE FLATTEN(group) AS (from_station, to_station),
    COUNT_STAR(paid) AS tickets, SUM(paid.fare) AS revenue;
route_rev_sorted = ORDER route_rev BY revenue DESC;

-- A7: tickets and revenue by month
pj = JOIN paid BY date_key, dd BY date_key USING 'replicated';
pdx = FOREACH pj GENERATE dd::month_no AS month_no, paid::fare AS fare;
g_month = GROUP pdx BY month_no;
month_rev = FOREACH g_month GENERATE group AS month_no,
    COUNT_STAR(pdx) AS tickets, SUM(pdx.fare) AS revenue;
month_sorted = ORDER month_rev BY month_no;

-- ===== A8: station traffic (all bookings) =====
dep_u = FOREACH bk GENERATE from_station AS code, 1 AS dep, 0 AS arr;
arr_u = FOREACH bk GENERATE to_station AS code, 0 AS dep, 1 AS arr;
all_u = UNION dep_u, arr_u;
g_st = GROUP all_u BY code;
st_traffic = FOREACH g_st GENERATE group AS code,
    SUM(all_u.dep) AS departures, SUM(all_u.arr) AS arrivals,
    SUM(all_u.dep) + SUM(all_u.arr) AS total;
sj = JOIN st_traffic BY code, ds BY station_code USING 'replicated';
station_out = FOREACH sj GENERATE ds::station_code AS station_code,
    ds::station_name AS station_name, ds::city AS city, ds::state AS state,
    ds::zone AS zone, ds::latitude AS latitude, ds::longitude AS longitude,
    st_traffic::departures AS departures, st_traffic::arrivals AS arrivals,
    st_traffic::total AS total;

STORE train_delay_sorted INTO '$OUT/bench_an_train_delay' USING PigStorage(',');
STORE route_summary INTO '$OUT/bench_an_route_summary' USING PigStorage(',');
STORE zone_month_sorted INTO '$OUT/bench_an_zone_month' USING PigStorage(',');
STORE hour_sorted INTO '$OUT/bench_an_hour' USING PigStorage(',');
STORE class_out INTO '$OUT/bench_an_class_rev' USING PigStorage(',');
STORE route_rev_sorted INTO '$OUT/bench_an_route_rev' USING PigStorage(',');
STORE month_sorted INTO '$OUT/bench_an_month_rev' USING PigStorage(',');
STORE station_out INTO '$OUT/bench_an_station_traffic' USING PigStorage(',');
