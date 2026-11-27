-- 01_clean_bookings.pig : raw -> curated for bookings
SET job.name 'raildw_01_clean_bookings';

rmf $OUT/bookings_clean;
rmf $OUT/bookings_rejected;
rmf $OUT/dq_bookings;

-- 1. LOAD everything as text so bad values never crash the job
raw = LOAD '$IN/bookings.csv' USING PigStorage(',') AS (
    pnr:chararray, booking_date:chararray, journey_date:chararray, train_no:chararray,
    class_code:chararray, from_station:chararray, to_station:chararray,
    fare:chararray, age_group:chararray, status:chararray);

-- 2. STANDARDIZE: trim spaces, upper-case codes, remember if a station code was fixed
std = FOREACH raw GENERATE
    TRIM(pnr) AS pnr,
    booking_date AS booking_date,
    journey_date AS journey_date,
    TRIM(train_no) AS train_no,
    UPPER(TRIM(class_code)) AS class_code,
    UPPER(TRIM(from_station)) AS from_station,
    UPPER(TRIM(to_station)) AS to_station,
    TRIM(fare) AS fare,
    TRIM(age_group) AS age_group,
    UPPER(TRIM(status)) AS status,
    ((from_station == UPPER(TRIM(from_station))) ? 0 : 1) AS fixed_station;

-- 3. VALIDATE: each SPLIT peels off one kind of bad row
SPLIT std INTO bad1 IF (pnr IS NULL OR pnr == ''), r1 OTHERWISE;
SPLIT r1 INTO bad2 IF (train_no IS NULL OR NOT (train_no MATCHES '[0-9]{5}')), r2 OTHERWISE;
SPLIT r2 INTO bad3 IF (journey_date IS NULL OR NOT (journey_date MATCHES '2025-((01|03|05|07|08|10|12)-(0[1-9]|[12][0-9]|3[01])|(04|06|09|11)-(0[1-9]|[12][0-9]|30)|02-(0[1-9]|1[0-9]|2[0-8]))')), r3 OTHERWISE;
SPLIT r3 INTO bad4 IF (fare IS NULL OR fare == ''), r4 OTHERWISE;
SPLIT r4 INTO bad5 IF (NOT (fare MATCHES '[1-9][0-9]*')), r5 OTHERWISE;
SPLIT r5 INTO bad6 IF (class_code IS NULL OR NOT (class_code MATCHES '1A|2A|3A|SL|CC|2S')), r6 OTHERWISE;
SPLIT r6 INTO bad7 IF (from_station IS NULL OR to_station IS NULL OR from_station == '' OR to_station == ''), good OTHERWISE;

-- 4. Label each reject with its reason and combine them
t1 = FOREACH bad1 GENERATE *, 'BLANK_PNR' AS reason;
t2 = FOREACH bad2 GENERATE *, 'BAD_TRAIN' AS reason;
t3 = FOREACH bad3 GENERATE *, 'BAD_DATE' AS reason;
t4 = FOREACH bad4 GENERATE *, 'NULL_FARE' AS reason;
t5 = FOREACH bad5 GENERATE *, 'BAD_FARE' AS reason;
t6 = FOREACH bad6 GENERATE *, 'BAD_CLASS' AS reason;
t7 = FOREACH bad7 GENERATE *, 'BAD_STATION' AS reason;
rejected = UNION t1, t2, t3, t4, t5, t6, t7;

-- 5. Good rows: fill blank age group, build date key, convert types
g1 = FOREACH good GENERATE
    pnr, booking_date, journey_date,
    REPLACE(journey_date, '-', '') AS dk,
    train_no, class_code, from_station, to_station, fare,
    ((age_group IS NULL OR age_group == '') ? 'UNK' : age_group) AS age_group,
    status, fixed_station;
good_typed = FOREACH g1 GENERATE
    pnr, booking_date, journey_date,
    (int)dk AS date_key,
    (int)train_no AS train_no,
    class_code, from_station, to_station,
    (int)fare AS fare,
    age_group, status, fixed_station;

-- 6. Remove exact duplicate tickets
dedup = DISTINCT good_typed;
clean_out = FOREACH dedup GENERATE pnr, booking_date, journey_date, date_key, train_no,
    class_code, from_station, to_station, fare, age_group, status;
rej_out = FOREACH rejected GENERATE pnr, booking_date, journey_date, train_no, class_code,
    from_station, to_station, fare, age_group, status, reason;

-- 7. DATA QUALITY STATS
g_raw = GROUP raw ALL;
c_raw = FOREACH g_raw GENERATE 'raw_rows' AS metric, COUNT_STAR(raw) AS value;
g_rej = GROUP rejected ALL;
c_rej = FOREACH g_rej GENERATE 'rejected_rows' AS metric, COUNT_STAR(rejected) AS value;
g_reason = GROUP rejected BY reason;
c_reason = FOREACH g_reason GENERATE CONCAT('rejected_', group) AS metric, COUNT_STAR(rejected) AS value;
g_good = GROUP good_typed ALL;
c_good = FOREACH g_good GENERATE 'clean_before_dedupe' AS metric, COUNT_STAR(good_typed) AS value;
c_fix = FOREACH g_good GENERATE 'station_codes_fixed' AS metric, SUM(good_typed.fixed_station) AS value;
g_final = GROUP clean_out ALL;
c_final = FOREACH g_final GENERATE 'clean_final' AS metric, COUNT_STAR(clean_out) AS value;
unk = FILTER clean_out BY age_group == 'UNK';
g_unk = GROUP unk ALL;
c_unk = FOREACH g_unk GENERATE 'age_filled_unk' AS metric, COUNT_STAR(unk) AS value;
stats = UNION c_raw, c_rej, c_reason, c_good, c_fix, c_final, c_unk;

STORE clean_out INTO '$OUT/bookings_clean' USING PigStorage(',');
STORE rej_out INTO '$OUT/bookings_rejected' USING PigStorage(',');
STORE stats INTO '$OUT/dq_bookings' USING PigStorage(',');
