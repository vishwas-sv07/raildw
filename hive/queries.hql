USE raildw;
SET hive.cli.print.header=true;
SELECT 'Q0 booking rows (Pig says 4863922)' AS query, COUNT(*) AS n FROM fact_booking;
SELECT 'Q1 top 10 most delayed trains' AS query;
SELECT t.train_no, t.train_name, COUNT(*) AS runs, ROUND(AVG(f.arr_delay_min), 2) AS avg_delay FROM fact_train_run f JOIN dim_train t ON f.train_no = t.train_no WHERE f.is_cancelled = 0 GROUP BY t.train_no, t.train_name ORDER BY avg_delay DESC LIMIT 10;
SELECT 'Q2 revenue by class (paid tickets)' AS query;
SELECT c.class_name, COUNT(*) AS tickets, SUM(b.fare) AS revenue FROM fact_booking b JOIN dim_class c ON b.class_code = c.class_code WHERE b.status IN ('CNF', 'RAC') GROUP BY c.class_name ORDER BY revenue DESC;
SELECT 'Q3 Northern Railway delay by month (fog effect)' AS query;
SELECT d.month_no, ROUND(AVG(f.arr_delay_min), 2) AS avg_delay FROM fact_train_run f JOIN dim_train t ON f.train_no = t.train_no JOIN dim_date d ON f.date_key = d.date_key WHERE f.is_cancelled = 0 AND t.zone = 'NR' GROUP BY d.month_no ORDER BY d.month_no;
