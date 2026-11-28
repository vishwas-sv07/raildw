# RailDW: Big Data Data Warehousing Solution for Railways using Apache Pig

Mini project for Big Data Tools and Techniques, Sapthagiri NPS University (2026-27, Semester V).
Guide: Dr. Gouri Mirji, Professor, Dept. of CSE.

Team: Vishnu Narasimhamurthy (24SUUBECS2441), Vishwas D Shetty (24SUUBECS2445),
Vishwas S M (24SUUBECS2447), Vishwas S V (24SUUBECS2448), Vikas P (24SUUBECS2412).

## What it does

A Hadoop pipeline that takes messy synthetic railway data (bookings and train runs),
cleans and de-duplicates it with Apache Pig, builds a star-schema warehouse in HDFS,
produces analytics tables and a Route Health Score, and shows the results in a
Streamlit dashboard.

    Python generator -> HDFS raw zone -> Pig ETL (6 scripts) -> star schema -> CSV export -> Streamlit

## Layout

- scripts/gen_data.py: synthetic data generator (seed 42, injects known defects)
- pig/01..06: clean bookings, clean runs, dimensions, facts, analytics, Route Health Score
- scripts/run_pipeline.sh: runs all six scripts (cluster or local mode) and logs timings
- scripts/bench_optim.sh: optimisation experiments (replicated vs default join, combiner on/off)
- dashboard/app.py: seven-page Streamlit dashboard
- export/: result tables exported by the pipeline, read by the dashboard
- data/benchmark.csv, data/optim.csv: measured timings

## Star schema

Facts: fact_train_run (one train run per day), fact_booking (one ticket).
Dimensions: dim_train, dim_date, dim_station, dim_class.

## Results (single laptop, WSL2, 8 GB)

Data quality: at 5M bookings the generator injected 361,055 defects and the Pig counts
matched every injected count exactly (5,075,128 raw rows -> 4,863,922 clean).

| Dataset | Cluster (YARN) | Local Pig |
|---|---|---|
| 100K bookings | 1,234 s | not run |
| 1M bookings | 1,239 s | 151 s |
| 5M bookings | 1,591 s | 637 s |

Optimisation at 5M: replicated join 195 s vs default join 355 s (1.8x faster).
Combiner on vs off: 484 s vs 484 s (no measurable difference on this workload).
Each variant ran once on one machine, so treat these as indicative.

## How to run

    python3 scripts/gen_data.py --bookings 1000000 --trains 300 --out data/raw_1m
    scripts/run_pipeline.sh 1m mapreduce
    cd dashboard && python3 -m streamlit run app.py

Requires Hadoop 2.10.2, Apache Pig 0.17.0, OpenJDK 8, Python 3 with streamlit, pandas, plotly.

## Limits

Data is synthetic and the cluster is a single node, so the results show correctness
and headroom, not production-scale speed-ups. Hive external tables over the curated warehouse answer the same questions in SQL (hive/*.hql), matching the Pig results.
