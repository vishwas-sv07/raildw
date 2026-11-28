#!/bin/bash
# Installs Hive 2.3.9, creates external tables over /raildw/curated/5m, runs SQL queries
set -u
LOG=$HOME/raildw/logs/hive_setup.log
say () { echo "[$(date +%H:%M:%S)] $*" | tee -a "$LOG"; }
if ! hdfs dfs -test -d /raildw/curated/5m/fact_booking; then say "HDFS data missing or Hadoop not running. Start Hadoop first."; exit 1; fi
cd ~
if [ ! -d "$HOME/hive" ]; then
  say "Downloading Hive (about 230 MB, can take 20+ minutes) ..."
  wget -c -q https://archive.apache.org/dist/hive/hive-2.3.9/apache-hive-2.3.9-bin.tar.gz || { say "DOWNLOAD FAILED"; exit 1; }
  tar -xzf apache-hive-2.3.9-bin.tar.gz && mv apache-hive-2.3.9-bin hive && rm -f apache-hive-2.3.9-bin.tar.gz
fi
export HIVE_HOME=$HOME/hive; export PATH=$PATH:$HIVE_HOME/bin
grep -q HIVE_HOME ~/.bashrc || printf '\nexport HIVE_HOME=$HOME/hive\nexport PATH=$PATH:$HIVE_HOME/bin\n' >> ~/.bashrc
hdfs dfs -mkdir -p /tmp /user/hive/warehouse; hdfs dfs -chmod g+w /tmp /user/hive/warehouse
mkdir -p ~/hive_meta && cd ~/hive_meta
if [ ! -d metastore_db ]; then
  say "Initialising Hive metastore ..."
  schematool -dbType derby -initSchema >> "$LOG" 2>&1 || { say "SCHEMATOOL FAILED (see $LOG)"; exit 1; }
fi
say "Creating tables ..."
hive -f ~/raildw/hive/create_tables.hql >> "$LOG" 2>&1 || { say "TABLE CREATION FAILED (see $LOG)"; exit 1; }
say "Running four SQL queries (several MapReduce jobs) ..."
hive -f ~/raildw/hive/queries.hql > ~/raildw/export/hive_results.txt 2>> "$LOG" || { say "QUERIES FAILED (see $LOG)"; exit 1; }
say "DONE. Results are in ~/raildw/export/hive_results.txt"
