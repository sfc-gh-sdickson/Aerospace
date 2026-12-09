"""Build reports/daily_mission_brief.html: the Daily Mission Brief for the AERO_DEMO data mesh.

Mission status by domain, today's objectives with owning roles, constellation health, ground
network, anomaly reports with AI summaries, test failures, late-PO predictions, supplier risk
and the building energy forecast. Every number is queried live from AERO_DEMO and embedded in
the HTML; charts are inline SVG, so the file needs no network, scripts or libraries.

Re-run to refresh:  python3 tools/build_mission_brief.py [--connection AWS161]
"""
import argparse
import datetime
import html
import json
import pathlib
import re

import snowflake.connector

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "reports" / "daily_mission_brief.html"
DB = "AERO_DEMO"
ASOF = f"(SELECT MAX(HEALTH_DATE) FROM {DB}.SPACE_OPS.SATELLITE_HEALTH_DAILY)"
LAST_HOUR = f"(SELECT MAX(USAGE_HOUR) FROM {DB}.FACILITIES.ENERGY_USAGE_HOURLY)"

SQL = {
    "fleet": f"""SELECT SATELLITE_ID, PROGRAM_CODE, ORBIT_TYPE, ANOMALY_RATE_PCT, MIN_BUS_VOLTAGE, MAX_BATTERY_TEMP_C,
       EPS_ANOMALIES, ADCS_ANOMALIES, COMMS_ANOMALIES, TCS_ANOMALIES, IS_NOMINAL
FROM {DB}.SPACE_OPS.SATELLITE_HEALTH_DAILY WHERE HEALTH_DATE = {ASOF}
ORDER BY ANOMALY_RATE_PCT DESC""",
    "trend": f"""SELECT HEALTH_DATE, ROUND(AVG(ANOMALY_RATE_PCT), 2) AS AVG_ANOMALY_RATE_PCT, COUNT_IF(NOT IS_NOMINAL) AS OFF_NOMINAL
FROM {DB}.SPACE_OPS.SATELLITE_HEALTH_DAILY WHERE HEALTH_DATE >= DATEADD(DAY, -13, {ASOF})
GROUP BY 1 ORDER BY 1""",
    "contacts": f"""SELECT GROUND_STATION, COUNT(*) AS PASSES, COUNT_IF(PASS_STATUS = 'DROPPED') AS DROPPED, ROUND(SUM(DOWNLINK_GB), 1) AS DOWNLINK_GB
FROM {DB}.SPACE_OPS.GROUND_CONTACTS WHERE AOS_TS >= DATEADD(DAY, -6, {ASOF})
GROUP BY 1 ORDER BY DROPPED DESC, PASSES DESC""",
    "anomalies": f"""SELECT REPORT_ID, SATELLITE_ID, REPORTED_DATE, AI_SUBSYSTEM, AI_FIELDS:suspected_cause::STRING AS SUSPECTED_CAUSE,
       AI_FIELDS:action_taken::STRING AS ACTION_TAKEN, AI_SUMMARY::STRING AS AI_SUMMARY
FROM {DB}.ENGINEERING.ANOMALY_REPORTS_ENRICHED WHERE SEVERITY = 'HIGH' AND REPORTED_DATE >= DATEADD(DAY, -1, {ASOF})
ORDER BY REPORTED_DATE DESC, REPORT_ID DESC LIMIT 6""",
    "anomaly_counts": f"""SELECT COUNT_IF(SEVERITY = 'HIGH') AS HIGH_7D, COUNT_IF(SEVERITY = 'MEDIUM') AS MEDIUM_7D, COUNT(*) AS TOTAL_7D,
       COUNT_IF(SEVERITY = 'HIGH' AND REPORTED_DATE = {ASOF}) AS HIGH_TODAY
FROM {DB}.ENGINEERING.ANOMALY_REPORTS_ENRICHED WHERE REPORTED_DATE >= DATEADD(DAY, -6, {ASOF})""",
    "tests": f"""SELECT TEST_TYPE, COUNT(*) AS TESTS, COUNT_IF(RESULT = 'FAIL') AS FAILS
FROM {DB}.ENGINEERING.TEST_RESULTS WHERE TEST_TS >= DATEADD(DAY, -6, {ASOF})
GROUP BY 1 ORDER BY FAILS DESC""",
    "weak_parts": f"""SELECT PART_NUMBER, PART_FAMILY, PRIMARY_SUPPLIER_ID, TVAC_TESTS_RUN, TVAC_PASS_RATE_PCT
FROM {DB}.ENGINEERING.PART_QUALITY WHERE IS_TVAC_WEAK ORDER BY TVAC_PASS_RATE_PCT, TVAC_TESTS_RUN DESC LIMIT 5""",
    "weak_count": f"SELECT COUNT_IF(IS_TVAC_WEAK) AS TVAC_WEAK, COUNT(*) AS PARTS FROM {DB}.ENGINEERING.PART_QUALITY",
    "po_late": f"CALL {DB}.PRODUCTS.PREDICT_PO_LATE(NULL, NULL)",
    "po_value": f"""SELECT PO_ID, QUANTITY * UNIT_COST_USD AS PO_VALUE_USD FROM {DB}.SUPPLY_CHAIN.PURCHASE_ORDERS WHERE PO_STATUS = 'OPEN'""",
    "suppliers": f"""SELECT SUPPLIER_ID, SUPPLIER_NAME, CATEGORY, REGION, OPEN_PO_COUNT, AVG_LEAD_SLIP_DAYS, ON_TIME_PCT, RISK_TIER
FROM {DB}.SUPPLY_CHAIN.SUPPLIER_SCORECARD ORDER BY ON_TIME_PCT""",
    "buildings": f"SELECT BUILDING, NAME, USE_TYPE FROM {DB}.FACILITIES.BUILDINGS ORDER BY BUILDING",
    "energy_actual": f"""SELECT BUILDING, ROUND(SUM(ENERGY_KWH)) AS LAST_24H_KWH
FROM {DB}.FACILITIES.ENERGY_USAGE_HOURLY WHERE USAGE_HOUR > DATEADD(HOUR, -24, {LAST_HOUR}) GROUP BY 1""",
    "energy_forecast": f"CALL {DB}.PRODUCTS.FORECAST_BUILDING_ENERGY('{{building}}', 24)",
}

OWNERS = {"space": "SPACE_OPS_ENG", "eng": "ENGINEERING_ANALYST", "supply": "SUPPLY_CHAIN_ANALYST", "fac": "FACILITIES_ANALYST"}


def esc(x):
    return html.escape("" if x is None else str(x))


def run(cur, sql):
    cur.execute(sql)
    cols = [c[0] for c in cur.description]
    return [dict(zip(cols, r)) for r in cur.fetchall()]


def table(cols, rows, empty="None today."):
    head = "".join(f"<th>{esc(c)}</th>" for c, _ in cols)
    body = "".join("<tr>" + "".join(f"<td>{fn(r)}</td>" for _, fn in cols) + "</tr>" for r in rows)
    body = body or f'<tr><td colspan="{len(cols)}">{esc(empty)}</td></tr>'
    return f'<div class="table-wrap"><table><thead><tr>{head}</tr></thead><tbody>{body}</tbody></table></div>'


def pill(level, text=None):
    return f'<span class="pill {level}">{esc(text or level.upper())}</span>'


def logo():
    """Snowflake logo inlined as SVG markup so its spin animation plays (an <img> data URI can freeze it)."""
    s = re.sub(r"<\?xml[^>]*>", "", (ROOT / "Snowflake_Logo.svg").read_text()).strip()
    s = re.sub(r'(<svg\b[^>]*?)\s(?:width|height)="[^"]*"', r"\1", s, count=1)
    s = re.sub(r'(<svg\b[^>]*?)\s(?:width|height)="[^"]*"', r"\1", s, count=1)
    return s.replace("<svg", '<svg class="logo" role="img" aria-label="Snowflake"', 1)


# ---------- inline SVG charts (colors come from CSS classes so they follow light/dark) ----------
def bar_line_chart(labels, bars, line, bar_name, line_name, w=760, h=260):
    pl, pr, pt, pb = 44, 44, 16, 42
    iw, ih = w - pl - pr, h - pt - pb
    n = len(labels)
    bmax, lmax = max(max(bars), 1), max(max(line), 0.1) * 1.15
    step = iw / n
    out = [f'<svg class="chart" viewBox="0 0 {w} {h}" role="img" aria-label="{esc(bar_name)} and {esc(line_name)} by day">']
    for i in range(5):
        y = pt + ih * i / 4
        out.append(f'<line class="grid" x1="{pl}" x2="{w - pr}" y1="{y:.1f}" y2="{y:.1f}"/>')
        out.append(f'<text class="axis" x="{pl - 6}" y="{y + 4:.1f}" text-anchor="end">{bmax * (4 - i) / 4:.0f}</text>')
        out.append(f'<text class="axis" x="{w - pr + 6}" y="{y + 4:.1f}">{lmax * (4 - i) / 4:.1f}%</text>')
    pts = []
    for i, (lab, b, v) in enumerate(zip(labels, bars, line)):
        x = pl + step * i + step * 0.18
        bh = ih * b / bmax
        out.append(f'<rect class="bar-a" x="{x:.1f}" y="{pt + ih - bh:.1f}" width="{step * 0.64:.1f}" height="{bh:.1f}"><title>{esc(lab)}: {b} {esc(bar_name)}</title></rect>')
        cx, cy = pl + step * (i + 0.5), pt + ih - ih * v / lmax
        pts.append(f"{cx:.1f},{cy:.1f}")
        if i % 2 == 0 or i == n - 1:
            out.append(f'<text class="axis" x="{cx:.1f}" y="{h - pb + 16}" text-anchor="middle">{esc(lab)}</text>')
    out.append(f'<polyline class="line-a" points="{" ".join(pts)}"/>')
    for (p, v, lab) in zip(pts, line, labels):
        x, y = p.split(",")
        out.append(f'<circle class="dot-a" cx="{x}" cy="{y}" r="3.5"><title>{esc(lab)}: {v}% {esc(line_name)}</title></circle>')
    out.append(f'<rect class="bar-a" x="{pl}" y="{h - 14}" width="12" height="10"/><text class="axis" x="{pl + 16}" y="{h - 5}">{esc(bar_name)} (left)</text>')
    out.append(f'<line class="line-a" x1="{pl + 210}" x2="{pl + 230}" y1="{h - 9}" y2="{h - 9}"/><text class="axis" x="{pl + 236}" y="{h - 5}">{esc(line_name)} (right)</text>')
    out.append("</svg>")
    return "".join(out)


def hbar_chart(rows, a_key, b_key, a_name, b_name, label_key, w=760, row_h=34):
    pl, pr, pt = 150, 40, 10
    h = pt + row_h * len(rows) + 34
    iw = w - pl - pr
    vmax = max([max(float(r[a_key]), float(r[b_key])) for r in rows] + [1])
    out = [f'<svg class="chart" viewBox="0 0 {w} {h}" role="img" aria-label="{esc(a_name)} and {esc(b_name)}">']
    for i, r in enumerate(rows):
        y = pt + row_h * i
        a, b = float(r[a_key]), float(r[b_key])
        out.append(f'<text class="axis" x="{pl - 8}" y="{y + row_h / 2 + 4:.1f}" text-anchor="end">{esc(r[label_key])}</text>')
        out.append(f'<rect class="bar-b" x="{pl}" y="{y + 5}" width="{iw * a / vmax:.1f}" height="11"><title>{esc(r[label_key])}: {a:,.0f} {esc(a_name)}</title></rect>')
        out.append(f'<rect class="bar-c" x="{pl}" y="{y + 17}" width="{iw * b / vmax:.1f}" height="11"><title>{esc(r[label_key])}: {b:,.0f} {esc(b_name)}</title></rect>')
        out.append(f'<text class="axis" x="{pl + iw * max(a, b) / vmax + 6:.1f}" y="{y + 22}">{a:,.0f} / {b:,.0f}</text>')
    y = h - 18
    out.append(f'<rect class="bar-b" x="{pl}" y="{y}" width="12" height="10"/><text class="axis" x="{pl + 16}" y="{y + 9}">{esc(a_name)}</text>')
    out.append(f'<rect class="bar-c" x="{pl + 190}" y="{y}" width="12" height="10"/><text class="axis" x="{pl + 206}" y="{y + 9}">{esc(b_name)}</text>')
    out.append("</svg>")
    return "".join(out)


CSS = """
:root { color-scheme: light dark; --card: light-dark(#ffffff, #18202e); --line: light-dark(#e3e7ee, #334055); --muted: light-dark(#5f6b7a, #9aa6b8);
  --ink: light-dark(#1a1a2e, #e7ecf3); --accent: #29b5e8; --red: #d93025; --amber: #e8a200; --green: #00a843; }
* { box-sizing: border-box; }
body { font-family: -apple-system, system-ui, "Segoe UI", sans-serif; max-width: 1000px; width: 100%; margin: 0 auto; padding: clamp(14px, 4vw, 28px);
  color: var(--ink); background: light-dark(#f3f6fa, #0d1320); line-height: 1.5; }
h1, h2, h3 { margin: 0; color: var(--ink); }
h2 { font-size: 18px; margin: 30px 0 10px; }
h3 { font-size: 15px; margin: 4px 0 8px; }
.hero { display: flex; align-items: center; gap: 18px; flex-wrap: wrap; background: linear-gradient(135deg, #0b2545, #11567f 60%, #29b5e8); color: #fff;
  border-radius: 14px; padding: 16px 20px; }
.hero .logo-wrap { background: #fff; border-radius: 10px; padding: 8px 12px; line-height: 0; }
.hero svg.logo { height: 34px; width: auto; display: block; }
.hero h1 { color: #fff; font-size: clamp(22px, 5vw, 30px); }
.hero .sub { font-size: 14px; opacity: .9; }
.hero .asof { margin-left: auto; text-align: right; font-size: 13px; opacity: .9; }
.status { display: flex; align-items: center; gap: 12px; flex-wrap: wrap; margin-top: 14px; padding: 12px 18px; border-radius: 12px; color: #fff; font-size: 15px; }
.status.red { background: linear-gradient(135deg, #8e1b14, #d93025); } .status.amber { background: linear-gradient(135deg, #7a5200, #e8a200); }
.status.green { background: linear-gradient(135deg, #00602a, #00a843); }
.status b { font-size: 13px; letter-spacing: .12em; border: 2px solid rgba(255,255,255,.85); border-radius: 999px; padding: 3px 12px; }
.board { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 12px; margin-top: 12px; }
.area { background: var(--card); border: 1px solid var(--line); border-top: 5px solid var(--muted); border-radius: 10px; padding: 10px 14px; }
.area.red { border-top-color: var(--red); } .area.amber { border-top-color: var(--amber); } .area.green { border-top-color: var(--green); }
.area .name { display: flex; justify-content: space-between; gap: 6px; font-weight: 700; }
.area .why { font-size: 13px; color: var(--muted); margin-top: 4px; }
.pill { font-size: 11px; font-weight: 800; letter-spacing: .06em; padding: 1px 8px; border-radius: 999px; white-space: nowrap; }
.pill.red { background: light-dark(#fde3e0, #5a1712); color: light-dark(#a61b12, #ff9d94); }
.pill.amber { background: light-dark(#fff1c9, #4d3a05); color: light-dark(#7a5200, #ffd36b); }
.pill.green { background: light-dark(#ddf5e6, #0f3a20); color: light-dark(#00692b, #7be0a1); }
.objectives { counter-reset: o; display: grid; gap: 10px; }
.obj { display: grid; grid-template-columns: 30px 1fr; gap: 10px; background: var(--card); border: 1px solid var(--line); border-left: 4px solid var(--accent);
  border-radius: 10px; padding: 10px 14px; }
.obj::before { counter-increment: o; content: counter(o); font-weight: 800; font-size: 20px; color: var(--accent); }
.obj .meta { font-size: 12px; color: var(--muted); margin-top: 2px; }
.card { background: var(--card); border: 1px solid var(--line); border-radius: 10px; padding: 12px 14px; }
.grid2 { display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 14px; }
.table-wrap { overflow-x: auto; background: var(--card); border: 1px solid var(--line); border-radius: 8px; }
table { border-collapse: collapse; width: 100%; font-size: 13px; }
th, td { padding: 7px 10px; text-align: left; border-bottom: 1px solid var(--line); vertical-align: top; }
th { background: light-dark(#eef2f7, #212b3c); font-weight: 600; white-space: nowrap; }
tr:last-child td { border-bottom: 0; }
td.num { text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }
.note { color: var(--muted); font-size: 13px; margin: 6px 0 0; }
svg.chart { width: 100%; height: auto; display: block; }
svg.chart text.axis { font-size: 11px; fill: var(--muted); }
svg.chart line.grid { stroke: var(--line); stroke-width: 1; }
svg.chart .bar-a { fill: light-dark(#bfe6f6, #1f4f66); }
svg.chart .line-a { fill: none; stroke: #e8530e; stroke-width: 2.5; }
svg.chart .dot-a { fill: #e8530e; }
svg.chart .bar-b { fill: #29b5e8; } svg.chart .bar-c { fill: #7b61ff; }
.ai { font-size: 12px; color: var(--muted); }
footer { margin-top: 34px; padding-top: 12px; border-top: 1px solid var(--line); color: var(--muted); font-size: 12px; }
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--connection", default="AWS161")
    args = ap.parse_args()
    cur = snowflake.connector.connect(connection_name=args.connection).cursor()
    cur.execute("USE WAREHOUSE AERO_DEMO_WH")
    asof = cur.execute(f"SELECT {ASOF}").fetchone()[0]
    R = {k: run(cur, v) for k, v in SQL.items() if k != "energy_forecast"}
    forecast = {}
    for b in R["buildings"]:
        # The procedure returns 7 days of hours regardless of its second argument, so keep the first 24.
        rows = sorted(run(cur, SQL["energy_forecast"].format(building=b["BUILDING"])), key=lambda r: r.get("HOUR") or 0)[:24]
        if rows and "FORECAST_KWH" in rows[0]:
            peak = max(rows, key=lambda r: r["FORECAST_KWH"])
            forecast[b["BUILDING"]] = {"kwh": sum(float(r["FORECAST_KWH"]) for r in rows), "peak_hour": peak["HOUR"], "peak_kwh": float(peak["FORECAST_KWH"])}

    # ---------- derived figures ----------
    fleet, trend = R["fleet"], R["trend"]
    off = [s for s in fleet if not s["IS_NOMINAL"]]
    worst = fleet[0]
    prior = trend[:-1][-7:]
    avg7 = sum(float(r["AVG_ANOMALY_RATE_PCT"]) for r in prior) / max(len(prior), 1)
    today_rate = float(trend[-1]["AVG_ANOMALY_RATE_PCT"])
    passes = sum(int(r["PASSES"]) for r in R["contacts"])
    dropped = sum(int(r["DROPPED"]) for r in R["contacts"])
    drop_pct = 100 * dropped / max(passes, 1)
    worst_gs = R["contacts"][0]
    ac = R["anomaly_counts"][0]
    tests = sum(int(r["TESTS"]) for r in R["tests"])
    fails = sum(int(r["FAILS"]) for r in R["tests"])
    fail_pct = 100 * fails / max(tests, 1)
    wc = R["weak_count"][0]
    pos = sorted(R["po_late"], key=lambda r: -float(r["LATE_PROBABILITY"]))
    value = {r["PO_ID"]: float(r["PO_VALUE_USD"]) for r in R["po_value"]}
    likely_late = [p for p in pos if float(p["LATE_PROBABILITY"]) >= 0.8]
    due_30 = [p for p in likely_late if (p["PROMISED_DATE"] - asof).days <= 30]
    late_share = 100 * len(likely_late) / max(len(pos), 1)
    late_value = sum(value.get(p["PO_ID"], 0) for p in likely_late)
    names = {s["SUPPLIER_ID"]: s["SUPPLIER_NAME"] for s in R["suppliers"]}
    high_sup = [s for s in R["suppliers"] if s["RISK_TIER"] == "HIGH"]
    actual = {r["BUILDING"]: float(r["LAST_24H_KWH"]) for r in R["energy_actual"]}
    bname = {b["BUILDING"]: b["NAME"] for b in R["buildings"]}
    energy_rows = [{"BUILDING": bname[b], "ACTUAL": actual.get(b, 0), "FORECAST": f["kwh"], "CHANGE": (f["kwh"] - actual.get(b, 0)) / max(actual.get(b, 1), 1) * 100,
                    "PEAK": f["peak_hour"], "PEAK_KWH": f["peak_kwh"]} for b, f in forecast.items()]
    e_tot_a = sum(r["ACTUAL"] for r in energy_rows)
    e_tot_f = sum(r["FORECAST"] for r in energy_rows)
    e_change = (e_tot_f - e_tot_a) / max(e_tot_a, 1) * 100
    e_top = max(energy_rows, key=lambda r: r["CHANGE"]) if energy_rows else None

    # ---------- mission status (thresholds are printed under the board) ----------
    def lvl(red, amber):
        return "red" if red else "amber" if amber else "green"
    areas = [
        ("Constellation", lvl(len(off) >= 5 or float(worst["ANOMALY_RATE_PCT"]) >= 8, bool(off)),
         f"{len(off)} of {len(fleet)} satellites off-nominal; worst {worst['SATELLITE_ID']} at {float(worst['ANOMALY_RATE_PCT']):.2f}% anomaly rate"),
        ("Ground network", lvl(drop_pct >= 8, drop_pct >= 3), f"{dropped} of {passes} passes dropped in 7 days ({drop_pct:.1f}%)"),
        ("Engineering & test", lvl(fail_pct >= 8 or int(ac["HIGH_TODAY"]) >= 15, fail_pct >= 4 or int(ac["HIGH_TODAY"]) > 0),
         f"{fail_pct:.1f}% test failure rate in 7 days; {int(ac['HIGH_TODAY'])} HIGH anomaly reports today"),
        ("Supply chain", lvl(late_share >= 25, late_share >= 10), f"{len(likely_late):,} of {len(pos):,} open POs likely late ({late_share:.0f}%); {len(high_sup)} HIGH-risk suppliers"),
        ("Facilities", lvl(e_change >= 20, e_change >= 10), f"next 24 h forecast {'flat' if abs(e_change) < 0.1 else f'{e_change:+.1f}%'} vs last 24 h ({e_tot_f:,.0f} kWh)"),
    ]
    reds = sum(a[1] == "red" for a in areas)
    overall = "red" if reds >= 2 else "amber" if reds or any(a[1] == "amber" for a in areas) else "green"
    status_line = {"red": "Several domains need action before the next pass.", "amber": "Mission go, with items to work today.", "green": "All domains within tolerance."}[overall]
    board = "".join(f'<div class="area {l}"><div class="name">{esc(n)}{pill(l)}</div><div class="why">{esc(w)}</div></div>' for n, l, w in areas)

    # ---------- objectives ----------
    objs = []
    if off:
        objs.append((f"Review {worst['SATELLITE_ID']} ({worst['PROGRAM_CODE']}, {worst['ORBIT_TYPE']}) and the other {len(off) - 1} off-nominal satellites before their next contact.", OWNERS["space"], "Before next pass"))
    if R["anomalies"]:
        a0 = R["anomalies"][0]
        objs.append((f"Disposition today's HIGH anomaly reports, starting with {a0['REPORT_ID']} on {a0['SATELLITE_ID']} ({a0['AI_SUBSYSTEM']}: {a0['SUSPECTED_CAUSE']}).", OWNERS["eng"], "Today"))
    if int(worst_gs["DROPPED"]):
        objs.append((f"Check {worst_gs['GROUND_STATION']}: {worst_gs['DROPPED']} of {worst_gs['PASSES']} passes dropped this week.", OWNERS["space"], "Today"))
    if due_30:
        objs.append((f"Expedite the {len(due_30)} likely-late POs promised within 30 days; the riskiest is {due_30[0]['PO_ID']} from {names.get(due_30[0]['SUPPLIER_ID'], due_30[0]['SUPPLIER_ID'])}.", OWNERS["supply"], "This week"))
    if int(wc["TVAC_WEAK"]):
        objs.append((f"Hold flight builds that use the {int(wc['TVAC_WEAK'])} TVAC-weak part numbers until re-test, worst first.", OWNERS["eng"], "This week"))
    if e_top and e_top["CHANGE"] >= 5:
        objs.append((f"Pre-stage HVAC for {e_top['BUILDING']}: forecast {e_top['CHANGE']:+.0f}% over the last 24 h, peaking at {e_top['PEAK']:%H:%M}.", OWNERS["fac"], "Tonight"))
    obj_html = "".join(f'<div class="obj"><div><div>{esc(t)}</div><div class="meta">Owner: <b>{esc(o)}</b> &middot; Due: <b>{esc(d)}</b></div></div></div>' for t, o, d in objs[:6])

    # ---------- tables ----------
    num = lambda v, f="{:,.0f}": f'<span class="num">{f.format(float(v))}</span>'
    fleet_tbl = table([("Satellite", lambda r: esc(r["SATELLITE_ID"])), ("Program", lambda r: esc(r["PROGRAM_CODE"])), ("Orbit", lambda r: esc(r["ORBIT_TYPE"])),
                       ("Anomaly rate", lambda r: f'{float(r["ANOMALY_RATE_PCT"]):.2f}%'), ("Min bus V", lambda r: f'{float(r["MIN_BUS_VOLTAGE"]):.2f}'),
                       ("Max battery °C", lambda r: f'{float(r["MAX_BATTERY_TEMP_C"]):.1f}'),
                       ("EPS / ADCS / COMMS / TCS", lambda r: f'{r["EPS_ANOMALIES"]} / {r["ADCS_ANOMALIES"]} / {r["COMMS_ANOMALIES"]} / {r["TCS_ANOMALIES"]}'),
                       ("Status", lambda r: pill("green", "NOMINAL") if r["IS_NOMINAL"] else pill("red", "OFF-NOMINAL"))], fleet)
    anom_tbl = table([("Report", lambda r: esc(r["REPORT_ID"])), ("Satellite", lambda r: esc(r["SATELLITE_ID"])), ("Date", lambda r: esc(r["REPORTED_DATE"])),
                      ("Subsystem", lambda r: esc(r["AI_SUBSYSTEM"])), ("AI summary", lambda r: f'{esc(r["AI_SUMMARY"])}<div class="ai">Action: {esc(r["ACTION_TAKEN"])}</div>')], R["anomalies"])
    tests_tbl = table([("Test type", lambda r: esc(r["TEST_TYPE"])), ("Tests", lambda r: f'{int(r["TESTS"]):,}'), ("Fails", lambda r: f'{int(r["FAILS"]):,}'),
                       ("Fail rate", lambda r: f'{100 * int(r["FAILS"]) / max(int(r["TESTS"]), 1):.1f}%')], R["tests"])
    weak_tbl = table([("Part", lambda r: esc(r["PART_NUMBER"])), ("Family", lambda r: esc(r["PART_FAMILY"])), ("Supplier", lambda r: esc(names.get(r["PRIMARY_SUPPLIER_ID"], r["PRIMARY_SUPPLIER_ID"]))),
                      ("TVAC tests", lambda r: esc(r["TVAC_TESTS_RUN"])), ("TVAC pass rate", lambda r: f'{float(r["TVAC_PASS_RATE_PCT"]):.1f}%')], R["weak_parts"])
    po_tbl = table([("PO", lambda r: esc(r["PO_ID"])), ("Supplier", lambda r: esc(names.get(r["SUPPLIER_ID"], r["SUPPLIER_ID"]))), ("Part", lambda r: f'{esc(r["PART_NUMBER"])} ({esc(r["PART_FAMILY"])})'),
                    ("Promised", lambda r: esc(r["PROMISED_DATE"])), ("Value", lambda r: f'${value.get(r["PO_ID"], 0):,.0f}'),
                    ("Late probability", lambda r: f'{100 * float(r["LATE_PROBABILITY"]):.1f}%')], (due_30 or likely_late)[:8])
    sup_tbl = table([("Supplier", lambda r: esc(r["SUPPLIER_NAME"])), ("Category", lambda r: esc(r["CATEGORY"])), ("Region", lambda r: esc(r["REGION"])),
                     ("Open POs", lambda r: esc(r["OPEN_PO_COUNT"])), ("Avg slip (days)", lambda r: f'{float(r["AVG_LEAD_SLIP_DAYS"]):.1f}'),
                     ("On time", lambda r: f'{float(r["ON_TIME_PCT"]):.1f}%')], high_sup[:6])
    energy_tbl = table([("Building", lambda r: esc(r["BUILDING"])), ("Last 24 h kWh", lambda r: f'{r["ACTUAL"]:,.0f}'), ("Next 24 h forecast kWh", lambda r: f'{r["FORECAST"]:,.0f}'),
                        ("Change", lambda r: f'{r["CHANGE"]:+.1f}%'), ("Peak hour", lambda r: f'{r["PEAK"]:%m-%d %H:%M} ({r["PEAK_KWH"]:,.0f} kWh)')], energy_rows)

    trend_svg = bar_line_chart([str(r["HEALTH_DATE"])[5:] for r in trend], [int(r["OFF_NOMINAL"]) for r in trend],
                               [float(r["AVG_ANOMALY_RATE_PCT"]) for r in trend], "Off-nominal satellites", "Fleet avg anomaly rate")
    gs_svg = hbar_chart(R["contacts"], "PASSES", "DROPPED", "Passes (7 days)", "Dropped passes", "GROUND_STATION")
    en_svg = hbar_chart([{"B": r["BUILDING"].replace("Demo ", ""), "A": r["ACTUAL"], "F": r["FORECAST"]} for r in energy_rows], "A", "F", "Last 24 h kWh", "Next 24 h forecast kWh", "B")

    sections = [
        {"id": "mission-status", "title": "Mission status", "producerNotes": "RAG thresholds are in tools/build_mission_brief.py (areas list) and printed on the page."},
        {"id": "objectives", "title": "Today's objectives", "producerNotes": "Generated from the figures below; owners are the AERO_DEMO domain roles."},
        {"id": "constellation", "title": "Constellation health", "dataSources": [{"type": "query", "sql": SQL["fleet"]}, {"type": "query", "sql": SQL["trend"]}]},
        {"id": "ground-network", "title": "Ground network", "dataSources": [{"type": "query", "sql": SQL["contacts"]}]},
        {"id": "anomalies", "title": "HIGH anomaly reports", "dataSources": [{"type": "query", "sql": SQL["anomalies"]}, {"type": "query", "sql": SQL["anomaly_counts"]}]},
        {"id": "engineering", "title": "Engineering and test", "dataSources": [{"type": "query", "sql": SQL[k]} for k in ("tests", "weak_parts", "weak_count")]},
        {"id": "supply-chain", "title": "Supply chain", "dataSources": [{"type": "query", "sql": SQL[k]} for k in ("po_late", "po_value", "suppliers")]},
        {"id": "facilities", "title": "Facilities energy", "dataSources": [{"type": "query", "sql": SQL["buildings"]}, {"type": "query", "sql": SQL["energy_actual"]},
                                                                          {"type": "query", "sql": SQL["energy_forecast"].format(building="<each BUILDING>")}]},
    ]
    meta = {"generated": datetime.date.today().isoformat(), "intent": "Daily Mission Brief for the AERO_DEMO aerospace FFRDC data mesh", "asOfDay": str(asof),
            "dataSources": [{"type": "query", "sql": f"SELECT {ASOF}"}], "sections": sections}
    meta_json = json.dumps(meta, indent=1).replace("</", "<\\/")

    page = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<meta name="snowflake-source" content="cortex-agent-authored" />
<title>Daily Mission Brief {esc(asof)}</title>
<script type="application/json" id="snowflake-report-metadata">
{meta_json}
</script>
<style>{CSS}</style>
</head>
<body>
<header class="hero">
<div class="logo-wrap">{logo()}</div>
<div><h1>Daily Mission Brief</h1><div class="sub">Aerospace FFRDC data mesh &middot; space operations, engineering, supply chain, facilities</div></div>
<div class="asof">Data as of {esc(asof)}<br>Built {datetime.datetime.now():%Y-%m-%d %H:%M}</div>
</header>

<div class="status {overall}" id="mission-status"><b>MISSION STATUS: {overall.upper()}</b><span>{reds} of {len(areas)} domains red. {esc(status_line)}</span></div>
<div class="board">{board}</div>
<p class="note">Red: 5+ satellites off-nominal or any above 8% anomaly rate; 8%+ dropped passes; 8%+ test failures or 15+ HIGH reports in a day; 25%+ of open POs likely late; energy forecast 20%+ above the last 24 h. Amber: any lesser exposure in the same domain.</p>

<h2 id="objectives">Today's objectives</h2>
<div class="objectives">{obj_html}</div>

<h2 id="constellation">Constellation health</h2>
<div class="card">{trend_svg}</div>
<p class="note">Fleet average anomaly rate on {esc(asof)}: {today_rate:.2f}% (7-day average {avg7:.2f}%).</p>
{fleet_tbl}

<h2 id="ground-network">Ground network, last 7 days</h2>
<div class="card">{gs_svg}</div>

<h2 id="anomalies">HIGH anomaly reports, last 2 days</h2>
{anom_tbl}
<p class="note">Last 7 days: {int(ac['HIGH_7D'])} HIGH, {int(ac['MEDIUM_7D'])} MEDIUM of {int(ac['TOTAL_7D'])} reports. Subsystem, cause, action and summary are extracted by Cortex AI from the narrative.</p>

<h2 id="engineering">Engineering and test, last 7 days</h2>
<div class="grid2"><div><h3>Results by test type</h3>{tests_tbl}</div><div><h3>Weakest TVAC parts</h3>{weak_tbl}<p class="note">{int(wc['TVAC_WEAK'])} of {int(wc['PARTS'])} parts are flagged TVAC-weak.</p></div></div>

<h2 id="supply-chain">Supply chain</h2>
<h3>Likely-late POs{' promised within 30 days' if due_30 else ''}</h3>
{po_tbl}
<p class="note">PREDICT_PO_LATE scores all {len(pos):,} open POs; {len(likely_late):,} are 80%+ likely late, worth ${late_value:,.0f}. Probabilities are predictions from a model trained on synthetic data.</p>
<h3 style="margin-top:16px">HIGH-risk suppliers</h3>
{sup_tbl}

<h2 id="facilities">Facilities energy, next 24 hours</h2>
<div class="card">{en_svg}</div>
{energy_tbl}
<p class="note">Forecast from FORECAST_BUILDING_ENERGY against the weather forecast; last 24 h is metered IoT usage.</p>

<footer>Synthetic data only: fictional programs, satellites, suppliers and people. Source: {DB} on Snowflake account AWS161 (SPACE_OPS, ENGINEERING, SUPPLY_CHAIN, FACILITIES, PRODUCTS).
Refresh with <code>python3 tools/build_mission_brief.py</code>.</footer>
</body>
</html>
"""
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text(page, encoding="utf-8")
    print(f"wrote {OUT} {len(page):,} bytes | as of {asof} | status {overall} | " + " | ".join(f"{n}={l}" for n, l, _ in areas))


if __name__ == "__main__":
    main()
