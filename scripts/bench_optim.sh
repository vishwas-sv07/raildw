#!/bin/bash
# RailDW optimisation benchmark. Usage: bench_optim.sh <100k|1m|5m>
SIZE=${1:-1m}
PIGDIR=$HOME/raildw/pig
OUT=/raildw/curated/$SIZE
LOGDIR=$HOME/raildw/logs/optim-$SIZE
RES=$HOME/raildw/data/optim.csv
mkdir -p "$LOGDIR" "$PIGDIR/bench"
[ -f "$RES" ] || echo "size,experiment,variant,seconds,exit_code" > "$RES"

REDIR1='s#\$OUT/fact_train_run#$OUT/bench_fact_train_run#g;s#\$OUT/fact_booking#$OUT/bench_fact_booking#g;s#\$OUT/dq_facts#$OUT/bench_dq_facts#g'
REDIR2='s#\$OUT/an_#$OUT/bench_an_#g'
sed "$REDIR1" "$PIGDIR/04_build_facts.pig" > "$PIGDIR/bench/04_replicated.pig"
sed "$REDIR1;s/ USING 'replicated'//g" "$PIGDIR/04_build_facts.pig" > "$PIGDIR/bench/04_default.pig"
sed "$REDIR2" "$PIGDIR/05_analytics.pig" > "$PIGDIR/bench/05_combiner.pig"
sed "$REDIR2;s/^SET job.name.*/&\nSET pig.exec.nocombiner true;/" "$PIGDIR/05_analytics.pig" > "$PIGDIR/bench/05_nocombiner.pig"

run () {
  local s=$(date +%s)
  printf "%-10s %-12s" "$1" "$2"
  pig -x mapreduce -param OUT="$OUT" "$PIGDIR/bench/$3" > "$LOGDIR/$2.log" 2>&1
  local rc=$?
  local secs=$(( $(date +%s) - s ))
  echo "$SIZE,$1,$2,$secs,$rc" >> "$RES"
  if [ $rc -eq 0 ]; then echo "done in ${secs}s"; else echo "FAILED (read $LOGDIR/$2.log)"; fi
}

echo "=== RailDW optimisation benchmark | size=$SIZE ==="
run join replicated 04_replicated.pig
run join default    04_default.pig
run combiner on     05_combiner.pig
run combiner off    05_nocombiner.pig
echo "=== Finished ==="
