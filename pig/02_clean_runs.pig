-- 02_clean_runs.pig : raw -> curated for train runs
SET job.name 'raildw_02_clean_runs';

rmf $OUT/runs_clean;
rmf $OUT/runs_rejected;
rmf $OUT/dq_runs;

-- 1. LOAD as text
raw = LOAD '$IN/train_runs.csv' USING PigStorage(',') AS (
    run_id:chararray, run_date:chararray, train_no:chararray,
    dep_delay:chararray, arr_delay:chararray, cancelled:chararray,
    seats_total:chararray, seats_booked:chararray);

-- 2. STANDARDIZE: trim, upper-case the flag, mark rows whose flag was non-standard
std = FOREACH raw GENERATE
    TRIM(run_id) AS run_id,
    run_date AS run_date,
    TRIM(train_no) AS train_no,
    TRIM(dep_delay) AS dep_delay,
    TRIM(arr_delay) AS arr_delay,
    UPPER(TRIM(cancelled)) AS cancelled,
    TRIM(seats_total) AS seats_total,
    TRIM(seats_booked) AS seats_booked,
    ((UPPER(TRIM(cancelled)) MATCHES '0|1') ? 0 : 1) AS fixed_flag;

-- 3. VALIDATE: each SPLIT peels off one kind of bad row
SPLIT std INTO bad1 IF (train_no IS NULL OR train_no == ''), r1 OTHERWISE;
SPLIT r1 INTO bad2 IF (NOT (train_no MATCHES '[0-9]{5}')), r2 OTHERWISE;
SPLIT r2 INTO bad3 IF (run_date IS NULL OR NOT (run_date MATCHES '2025-[0-9]{2}-[0-9]{2}')), r3 OTHERWISE;
SPLIT r3 INTO bad4 IF (dep_delay IS NULL OR dep_delay == ''), r4 OTHERWISE;
SPLIT r4 INTO bad5 IF (dep_delay MATCHES '-[0-9]+'), r5 OTHERWISE;
SPLIT r5 INTO bad6 IF (NOT (dep_delay MATCHES '[0-9]{1,3}')), r6 OTHERWISE;
SPLIT r6 INTO bad7 IF (arr_delay IS NULL OR NOT (arr_delay MATCHES '[0-9]{1,3}')), r7 OTHERWISE;
SPLIT r7 INTO bad8 IF (seats_total IS NULL OR seats_booked IS NULL OR NOT (seats_total MATCHES '[0-9]+') OR NOT (seats_booked MATCHES '[0-9]+')), good OTHERWISE;

-- 4. Label each reject with its reason and combine
t1 = FOREACH bad1 GENERATE *, 'BLANK_TRAIN' AS reason;
t2 = FOREACH bad2 GENERATE *, 'BAD_TRAIN' AS reason;
t3 = FOREACH bad3 GENERATE *, 'BAD_RUN_DATE' AS reason;
t4 = FOREACH bad4 GENERATE *, 'NULL_DELAY' AS reason;
t5 = FOREACH bad5 GENERATE *, 'SENTINEL_DELAY' AS reason;
t6 = FOREACH bad6 GENERATE *, 'EXTREME_DELAY' AS reason;
t7 = FOREACH bad7 GENERATE *, 'BAD_ARR_DELAY' AS reason;
t8 = FOREACH bad8 GENERATE *, 'BAD_SEATS' AS reason;
rejected = UNION t1, t2, t3, t4, t5, t6, t7, t8;

-- 5. Good rows: normalize cancel flag, build date key, convert types
g1 = FOREACH good GENERATE
    run_id, run_date,
    REPLACE(run_date, '-', '') AS dk,
    train_no, dep_delay, arr_delay,
    ((cancelled MATCHES 'Y|YES|TRUE|1') ? 1 : 0) AS is_cancelled,
    seats_total, seats_booked;
good_typed = FOREACH g1 GENERATE
    run_id, run_date,
    (int)dk AS date_key,
    (int)train_no AS train_no,
    (int)dep_delay AS dep_delay_min,
    (int)arr_delay AS arr_delay_min,
    is_cancelled,
    (int)seats_total AS seats_total,
    (int)seats_booked AS seats_booked;

-- 6. Remove exact duplicate runs
dedup = DISTINCT good_typed;
clean_out = FOREACH dedup GENERATE run_id, run_date, date_key, train_no,
    dep_delay_min, arr_delay_min, is_cancelled, seats_total, seats_booked;
rej_out = FOREACH rejected GENERATE run_id, run_date, train_no, dep_delay, arr_delay,
    cancelled, seats_total, seats_booked, reason;

-- 7. DATA QUALITY STATS
g_raw = GROUP raw ALL;
c_raw = FOREACH g_raw GENERATE 'raw_rows' AS metric, COUNT_STAR(raw) AS value;
g_rej = GROUP rejected ALL;
c_rej = FOREACH g_rej GENERATE 'rejected_rows' AS metric, COUNT_STAR(rejected) AS value;
g_reason = GROUP rejected BY reason;
c_reason = FOREACH g_reason GENERATE CONCAT('rejected_', group) AS metric, COUNT_STAR(rejected) AS value;
g_good = GROUP good_typed ALL;
c_good = FOREACH g_good GENERATE 'clean_before_dedupe' AS metric, COUNT_STAR(good_typed) AS value;
g_final = GROUP clean_out ALL;
c_final = FOREACH g_final GENERATE 'clean_final' AS metric, COUNT_STAR(clean_out) AS value;
std_all = DISTINCT std;
g_std = GROUP std_all ALL;
c_flag = FOREACH g_std GENERATE 'cancel_flags_fixed' AS metric, SUM(std_all.fixed_flag) AS value;
stats = UNION c_raw, c_rej, c_reason, c_good, c_final, c_flag;

STORE clean_out INTO '$OUT/runs_clean' USING PigStorage(',');
STORE rej_out INTO '$OUT/runs_rejected' USING PigStorage(',');
STORE stats INTO '$OUT/dq_runs' USING PigStorage(',');
