#!/bin/bash
# RailDW one-command pipeline
# Usage: ~/raildw/scripts/run_pipeline.sh <100k|1m|5m> [mapreduce|local]
SIZE=${1:-100k}
MODE=${2:-mapreduce}
PIGDIR=$HOME/raildw/pig
RAW=$HOME/raildw/data/raw_$SIZE
LOGDIR=$HOME/raildw/logs/$SIZE-$MODE
EXPORT=$HOME/raildw/export/$SIZE
BENCH=$HOME/raildw/data/benchmark.csv

if [ ! -d "$RAW" ]; then echo "No raw data folder: $RAW"; exit 1; fi
mkdir -p "$LOGDIR" "$EXPORT"
[ -f "$BENCH" ] || echo "size,mode,step,seconds,exit_code" > "$BENCH"

if [ "$MODE" = "local" ]; then
  IN=$RAW
  OUT=$HOME/raildw/data/out_$SIZE
else
  IN=/raildw/raw/$SIZE
  OUT=/raildw/curated/$SIZE
  hdfs dfs -mkdir -p "$IN"
  if ! hdfs dfs -test -e "$IN/bookings.csv"; then
    echo "Uploading raw files to HDFS ..."
    hdfs dfs -put "$RAW"/*.csv "$IN"/
  fi
fi

echo "=== RailDW pipeline | size=$SIZE | mode=$MODE ==="
TOTAL_START=$(date +%s)

run_step () {
  local name=$1
  local script=$2
  local s=$(date +%s)
  printf "%-24s" "$name ..."
  pig -x "$MODE" -param IN="$IN" -param OUT="$OUT" "$PIGDIR/$script" > "$LOGDIR/$name.log" 2>&1
  local rc=$?
  local secs=$(( $(date +%s) - s ))
  echo "$SIZE,$MODE,$name,$secs,$rc" >> "$BENCH"
  if [ $rc -eq 0 ]; then
    echo "done in ${secs}s"
  else
    echo "FAILED (read $LOGDIR/$name.log)"
    exit 1
  fi
}

run_step 01_clean_bookings 01_clean_bookings.pig
run_step 02_clean_runs     02_clean_runs.pig
run_step 03_build_dims     03_build_dims.pig
run_step 04_build_facts    04_build_facts.pig
run_step 05_analytics      05_analytics.pig
run_step 06_route_health   06_route_health.pig

echo "Exporting results to $EXPORT ..."
for t in an_train_delay an_route_summary an_zone_month an_hour an_class_rev an_route_rev \
         an_month_rev an_station_traffic an_route_health dq_bookings dq_runs dq_dims dq_facts; do
  rm -f "$EXPORT/$t.csv" "$EXPORT/.$t.csv.crc"
  if [ "$MODE" = "local" ]; then
    cat "$OUT/$t"/part-* > "$EXPORT/$t.csv"
  else
    hdfs dfs -getmerge "$OUT/$t" "$EXPORT/$t.csv"
  fi
done

TOTAL=$(( $(date +%s) - TOTAL_START ))
echo "$SIZE,$MODE,TOTAL,$TOTAL,0" >> "$BENCH"
echo "=== Pipeline finished in ${TOTAL}s ==="
