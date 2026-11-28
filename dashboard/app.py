import os
import pandas as pd
import plotly.express as px
import plotly.graph_objects as go
import streamlit as st

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EXPORT = os.path.join(BASE, "export")
BENCH = os.path.join(BASE, "data", "benchmark.csv")
MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
GRADE_COLORS = {"Healthy": "#2e9e5b", "Watch": "#e0a030", "Critical": "#d64545"}
ORDER = {"100k": 1, "1m": 2, "5m": 3}

COLS = {
    "an_train_delay": ["train_no", "train_name", "train_type", "route", "runs", "avg_delay", "pct_late15"],
    "an_route_summary": ["route", "runs", "cancelled", "cancel_pct", "avg_delay", "avg_occupancy"],
    "an_zone_month": ["zone", "month_no", "runs", "cancelled", "avg_delay"],
    "an_hour": ["dep_hour", "runs", "avg_delay"],
    "an_class_rev": ["class_code", "class_name", "tickets", "revenue", "avg_fare"],
    "an_route_rev": ["from_station", "to_station", "tickets", "revenue"],
    "an_month_rev": ["month_no", "tickets", "revenue"],
    "an_station_traffic": ["station_code", "station_name", "city", "state", "zone",
                           "latitude", "longitude", "departures", "arrivals", "total"],
    "an_route_health": ["route", "runs", "cancel_pct", "avg_delay", "avg_occupancy",
                        "score", "grade", "main_issue"],
    "dq_bookings": ["metric", "value"],
    "dq_runs": ["metric", "value"],
}

st.set_page_config(page_title="RailDW", layout="wide")

sizes = []
if os.path.isdir(EXPORT):
    sizes = sorted([d for d in os.listdir(EXPORT) if os.path.isdir(os.path.join(EXPORT, d))], key=lambda s: ORDER.get(s, 9))
if not sizes:
    st.error("No exported data found in ~/raildw/export. Run the pipeline first.")
    st.stop()


@st.cache_data
def _read(path, mtime, cols):
    return pd.read_csv(path, header=None, names=cols)


def get(name):
    path = os.path.join(EXPORT, size, name + ".csv")
    return _read(path, os.path.getmtime(path), COLS[name])


def month_label(df):
    return df.assign(month=df["month_no"].map(lambda m: MONTHS[int(m) - 1]))


def weighted_delay(df):
    ok = df["runs"] - df["cancelled"]
    return float((df["avg_delay"] * ok).sum() / ok.sum()) if ok.sum() > 0 else 0.0


# ---------- sidebar ----------
st.sidebar.title("RailDW")
page = st.sidebar.radio("Page", ["Overview", "Delay analysis", "Revenue", "Station congestion",
                                 "Route health", "Data quality", "Benchmark"])
size = st.sidebar.selectbox("Dataset", sizes)
m1, m2 = st.sidebar.slider("Months", 1, 12, (1, 12))
zone_all = sorted(get("an_zone_month")["zone"].unique())
zones = st.sidebar.multiselect("Zones", zone_all, default=zone_all)
st.sidebar.caption("Month and zone filters apply to delay and cancellation figures. "
                   "Month filter also applies to ticket and revenue trends.")

zm_all = get("an_zone_month")
zm = zm_all[zm_all["month_no"].between(m1, m2) & zm_all["zone"].isin(zones)]
mr_all = get("an_month_rev")
mr = mr_all[mr_all["month_no"].between(m1, m2)]

# ---------- pages ----------
if page == "Overview":
    st.title("Railway operations overview")
    k1, k2, k3, k4 = st.columns(4)
    k1.metric("Paid tickets", f"{int(mr['tickets'].sum()):,}")
    k2.metric("Revenue", f"₹{mr['revenue'].sum() / 1e7:,.1f} Cr")
    k3.metric("Avg arrival delay", f"{weighted_delay(zm):.1f} min")
    k4.metric("Cancelled runs", f"{zm['cancelled'].sum() / max(zm['runs'].sum(), 1) * 100:.1f}%")
    c1, c2 = st.columns(2)
    c1.plotly_chart(px.line(month_label(mr), x="month", y="tickets", markers=True,
                            title="Paid tickets per month"))
    if zm.empty:
        c2.warning("No zones selected.")
    else:
        g = zm.assign(ok=zm["runs"] - zm["cancelled"],
                      w=zm["avg_delay"] * (zm["runs"] - zm["cancelled"]))
        g = g.groupby("month_no")[["w", "ok"]].sum().reset_index()
        g["avg_delay"] = g["w"] / g["ok"]
        c2.plotly_chart(px.line(month_label(g), x="month", y="avg_delay", markers=True,
                                title="Average delay per month (selected zones)"))

elif page == "Delay analysis":
    st.title("Delay analysis")
    td = get("an_train_delay")
    types = sorted(td["train_type"].unique())
    sel = st.multiselect("Train types", types, default=types)
    n = st.slider("Show top N trains", 5, 30, 10)
    top = td[td["train_type"].isin(sel)].nlargest(n, "avg_delay")
    top = top.assign(label=top["train_name"] + " (" + top["train_no"].astype(str) + ")")
    st.plotly_chart(px.bar(top.sort_values("avg_delay"), x="avg_delay", y="label",
                           orientation="h", color="pct_late15",
                           title="Most delayed trains (average arrival delay, minutes)"))
    c1, c2 = st.columns(2)
    c1.plotly_chart(px.bar(get("an_hour"), x="dep_hour", y="avg_delay",
                           title="Average delay by scheduled departure hour"))
    if zm.empty:
        c2.warning("No zones selected.")
    else:
        pv = zm.pivot_table(index="zone", columns="month_no", values="avg_delay")
        pv.columns = [MONTHS[int(m) - 1] for m in pv.columns]
        c2.plotly_chart(px.imshow(pv, aspect="auto", color_continuous_scale="Reds",
                                  title="Average delay: zone by month"))

elif page == "Revenue":
    st.title("Revenue")
    st.caption("Counts confirmed and RAC tickets only. Class and route charts cover the whole year.")
    cr = get("an_class_rev").sort_values("revenue", ascending=False)
    c1, c2 = st.columns(2)
    c1.plotly_chart(px.bar(cr, x="class_name", y="revenue", title="Revenue by class (₹)"))
    c2.plotly_chart(px.pie(cr, names="class_name", values="tickets", title="Share of paid tickets"))
    rr = get("an_route_rev").nlargest(10, "revenue")
    rr = rr.assign(route=rr["from_station"] + " to " + rr["to_station"])
    st.plotly_chart(px.bar(rr.sort_values("revenue"), x="revenue", y="route", orientation="h",
                           title="Top 10 routes by revenue (₹)"))
    st.plotly_chart(px.bar(month_label(mr), x="month", y="revenue", title="Revenue per month (₹)"))

elif page == "Station congestion":
    st.title("Station congestion")
    stn = get("an_station_traffic")
    fig = px.scatter_geo(stn, lat="latitude", lon="longitude", size="total", color="zone",
                         hover_name="station_name",
                         hover_data={"departures": True, "arrivals": True,
                                     "latitude": False, "longitude": False},
                         title="Station traffic (departures plus arrivals)")
    fig.update_geos(lataxis_range=[6, 37], lonaxis_range=[67, 98],
                    showcountries=True, showland=True)
    st.plotly_chart(fig)
    top = stn.nlargest(10, "total").sort_values("total")
    st.plotly_chart(px.bar(top, x="total", y="station_name", orientation="h",
                           title="Ten busiest stations"))

elif page == "Route health":
    st.title("Route Health Score")
    rh = get("an_route_health")
    counts = rh["grade"].value_counts()
    k1, k2, k3 = st.columns(3)
    k1.metric("Healthy routes", int(counts.get("Healthy", 0)))
    k2.metric("Watch", int(counts.get("Watch", 0)))
    k3.metric("Critical", int(counts.get("Critical", 0)))
    st.plotly_chart(px.bar(rh.sort_values("score"), x="score", y="route", color="grade",
                           color_discrete_map=GRADE_COLORS, orientation="h",
                           height=max(400, 22 * len(rh)), title="Routes ranked by health score"))
    pick = st.selectbox("Route details", list(rh["route"]))
    r = rh[rh["route"] == pick].iloc[0]
    st.write(f"{pick}: score {r['score']} ({r['grade']}). Average delay {r['avg_delay']} min, "
             f"cancellations {r['cancel_pct']}%, seat occupancy {r['avg_occupancy']}%. "
             f"Weakest area: {r['main_issue']}.")
    with st.expander("How the score is calculated"):
        st.write("Score = 45% delay points + 30% cancellation points + 25% occupancy. "
                 "Delay points fall from 100 to 0 as average delay rises from 0 to 60 minutes. "
                 "Cancellation points fall from 100 to 0 as the cancelled share rises from 0% to 5%. "
                 "Occupancy points equal average seat occupancy. "
                 "Grades: Healthy 70 and above, Watch 55 to 70, Critical below 55.")
    st.dataframe(rh)

elif page == "Data quality":
    st.title("Data quality")
    for label, name in [("Bookings", "dq_bookings"), ("Train runs", "dq_runs")]:
        df = get(name)
        d = dict(zip(df["metric"], df["value"]))
        st.subheader(label)
        k1, k2, k3, k4 = st.columns(4)
        k1.metric("Raw rows", f"{d.get('raw_rows', 0):,}")
        k2.metric("Rejected", f"{d.get('rejected_rows', 0):,}")
        k3.metric("Duplicates removed", f"{d.get('clean_before_dedupe', 0) - d.get('clean_final', 0):,}")
        k4.metric("Clean rows", f"{d.get('clean_final', 0):,}")
        c1, c2 = st.columns(2)
        fig = go.Figure(go.Funnel(y=["Raw rows", "After validation", "After de-duplication"],
                                  x=[d.get("raw_rows", 0), d.get("clean_before_dedupe", 0),
                                     d.get("clean_final", 0)]))
        fig.update_layout(title=f"{label}: records in versus clean")
        c1.plotly_chart(fig)
        rej = df[df["metric"].str.startswith("rejected_") & (df["metric"] != "rejected_rows")]
        c2.plotly_chart(px.bar(rej, x="value", y="metric", orientation="h",
                               title=f"{label}: rejected rows by reason"))

elif page == "Benchmark":
    st.title("Pipeline benchmark")
    if not os.path.exists(BENCH):
        st.info("No benchmark.csv yet. Run the pipeline first.")
        st.stop()
    b = pd.read_csv(BENCH).drop_duplicates(["size", "mode", "step"], keep="last")
    tot = b[b["step"] == "TOTAL"]
    st.plotly_chart(px.bar(tot, x="size", y="seconds", color="mode", barmode="group",
                           text="seconds", title="Total pipeline time (seconds)"))
    steps = b[b["step"] != "TOTAL"]
    st.plotly_chart(px.bar(steps, x="step", y="seconds", color="size", barmode="group", facet_col="mode",
                           title="Time per Pig step (seconds)"))
    st.dataframe(b)
    OPTIM = os.path.join(BASE, "data", "optim.csv")
    if os.path.exists(OPTIM):
        o = pd.read_csv(OPTIM).drop_duplicates(["size", "experiment", "variant"], keep="last")
        o["label"] = o["experiment"] + ": " + o["variant"]
        st.subheader("Optimisation experiments")
        st.plotly_chart(px.bar(o, x="label", y="seconds", color="size", barmode="group",
                               text="seconds", title="Optimisation experiments (seconds)"))
        st.caption("Replicated vs default join was timed on the fact-building step, and combiner on vs off on the analytics step. "
                   "Each variant ran once on one laptop, so treat differences as indicative.")
