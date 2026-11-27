-- 06_route_health.pig : route summary -> Route Health Score (0-100)
SET job.name 'raildw_06_route_health';

rmf $OUT/an_route_health;

rs = LOAD '$OUT/an_route_summary' USING PigStorage(',') AS (
    route:chararray, runs:long, cancelled:long, cancel_pct:double,
    avg_delay:double, avg_occupancy:double);

-- component points, each on a 0-100 scale (higher = healthier)
p1 = FOREACH rs GENERATE route, runs, cancel_pct, avg_delay, avg_occupancy,
    (100.0 * (1.0 - ((avg_delay > 60.0 ? 60.0 : avg_delay) / 60.0))) AS delay_pts,
    (100.0 * (1.0 - ((cancel_pct > 5.0 ? 5.0 : cancel_pct) / 5.0))) AS cancel_pts,
    (avg_occupancy > 100.0 ? 100.0 : avg_occupancy) AS occ_pts;

-- weighted score: 45% delay, 30% cancellations, 25% occupancy
p2 = FOREACH p1 GENERATE route, runs, cancel_pct, avg_delay, avg_occupancy,
    delay_pts, cancel_pts, occ_pts,
    ROUND_TO(0.45 * delay_pts + 0.30 * cancel_pts + 0.25 * occ_pts, 1) AS score;

-- grade and the weakest component
p3 = FOREACH p2 GENERATE route, runs, cancel_pct, avg_delay, avg_occupancy, score,
    ((score >= 70.0) ? 'Healthy' : ((score >= 55.0) ? 'Watch' : 'Critical')) AS grade,
    (((delay_pts <= cancel_pts) AND (delay_pts <= occ_pts)) ? 'Delays' :
        ((cancel_pts <= occ_pts) ? 'Cancellations' : 'Low occupancy')) AS main_issue;

ranked = ORDER p3 BY score DESC;
STORE ranked INTO '$OUT/an_route_health' USING PigStorage(',');
