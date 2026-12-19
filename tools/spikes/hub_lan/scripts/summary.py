import json, sys
t = open(sys.argv[1], encoding='utf-8', errors='replace').read()
i = t.find('{')
d = json.loads(t[i:]) if i >= 0 else {}
keys = ['passed','ok','duplicate_replies','hub_committed_delta','lost','stream_events','stream_gaps','stream_resumes','stream_close','retried_commands','failed_after_retries','latency_ms_p50','latency_ms_p95','latency_ms_max','wall_seconds','problems','error']
print(json.dumps({k: d.get(k) for k in keys if k in d}))
