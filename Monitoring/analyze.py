"""Summarize a single Shikong process. All measurements come from Probe.c."""
import csv
import datetime as dt
import itertools
import json
import math
import statistics
import sys
from pathlib import Path

def stamp(t):
    return dt.datetime.fromtimestamp(t,dt.timezone(dt.timedelta(hours=8))).strftime('%H:%M:%S')

def delta_stats(values):
    if not values:
        return None
    return {k: round(v, 3) for k,v in (
        ('min',min(values)),('median',statistics.median(values)),
        ('mean',statistics.fmean(values)),('p95',sorted(values)[math.ceil(0.95*len(values))-1]),
        ('max',max(values)))}

def slope(series):
    slopes = [(b['idle_mb']-a['idle_mb'])*60/(b['minute']-a['minute'])
              for a,b in itertools.combinations(series,2)
              if b['idle_mb'] is not None and a['idle_mb'] is not None]
    return round(statistics.median(slopes),3) if slopes else None

def analyze(path):
    with path.open(encoding='utf8') as src:
        raw = [row for row in csv.DictReader(src) if row.get('status') in ('running','complete','interrupted')]
    if not raw:
        raise ValueError("No samples available yet")
    status=raw[-1]['status']
    data = []
    gaps = []
    for row in raw:
        if row['status']=='interrupted':
            continue
        point={key:float(value) for key,value in row.items() if key!='status'}
        point['mb']=point['footprint_bytes']/1e6
        point['rss']=point['rss_bytes']/1e6
        point['load']=None
        if data:
            last=data[-1]
            if point['start_ticks']!=last['start_ticks'] or point['pid']!=last['pid']:
                raise ValueError('Unexpected change of process')
            elapsed=point['elapsed_s']-last['elapsed_s']
            if elapsed>2.5:
                gaps.append([stamp(last['unix_s']),round(elapsed,1)])
            if 0.1<elapsed<=2.5:
                point['load']=100*(point['cpu_s']-last['cpu_s'])/elapsed
        data.append(point)
    first,last=data[0],data[-1]
    # Pick idle samples only when CPU usage in the preceding and following intervals
    # is below 2% of one core. Regular minute medians remain available independently.
    for i,p in enumerate(data):
        p['idle'] = i+1<len(data) and all(
            x['load'] is not None and x['load']<2 for x in data[i:i+2])
    series=[]
    for m in range(60):
        lo=m*60
        if last['elapsed_s']<=lo: break
        rows=[x for x in data if lo<=x['elapsed_s']<lo+60]
        if not rows: continue
        idle=[x['mb'] for x in rows if x['idle']]
        loads=[x['load'] for x in rows if x['load'] is not None]
        series.append(dict(minute=m+1, at=stamp(first['unix_s']+lo), count=len(rows),
             median_mb=round(statistics.median(x['mb'] for x in rows),3),
             idle_mb=round(statistics.median(idle),3) if idle else None,
             peak_mb=round(max(x['mb'] for x in rows),3),
             rss_mb=round(statistics.median(x['rss'] for x in rows),3),
             peak_rss_mb=round(max(x['rss'] for x in rows),3),
             cpu_mean=round(statistics.fmean(loads),3) if loads else None,
             cpu_peak=round(max(loads),3) if loads else None))
    def by_span(a,b):
        section=[x for x in data if a<=x['elapsed_s']<b]
        if not section:return None
        return dict(samples=len(section),idle=delta_stats([x['mb'] for x in section if x['idle']]),
                    all_mb=delta_stats([x['mb'] for x in section]),rss=delta_stats([x['rss'] for x in section]))
    seconds=last['elapsed_s']-first['elapsed_s']
    cpu=last['cpu_s']-first['cpu_s']
    summary=dict(status=status,start=stamp(first['unix_s']),end=stamp(last['unix_s']),samples=len(data),
           elapsed=round(seconds,2),pid=int(first['pid']),gaps=gaps,
           first_mb=first['mb'],last_mb=last['mb'],
           footprint_mb=delta_stats([p['mb'] for p in data]),rss_mb=delta_stats([p['rss'] for p in data]),
           cpu_seconds=round(cpu,3),cpu_pct=round(cpu*100/seconds,3) if seconds>0 else None,
           high_water_before_mb=first['life_peak_bytes']/1e6,
           high_water_after_mb=last['life_peak_bytes']/1e6,
           read_mb=(last['read_bytes']-first['read_bytes'])/1e6,
           written_mb=(last['write_bytes']-first['write_bytes'])/1e6,
           idle_slope_mb_per_hour=slope(series),late_idle_slope_mb_per_hour=slope(series[30:]),
           ten_minute_windows=[by_span(t,t+600) for t in range(0,3600,600)])
    return series,summary

if __name__=='__main__':
    path=Path(sys.argv[1])
    series,summary=analyze(path)
    print(json.dumps(summary,ensure_ascii=False,indent=2))
    if '--save' in sys.argv:
        path.with_name('summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2))
        with path.with_name('minutes.csv').open('w',newline='') as dest:
            writer=csv.DictWriter(dest,fieldnames=list(series[0]))
            writer.writeheader()
            writer.writerows(series)
