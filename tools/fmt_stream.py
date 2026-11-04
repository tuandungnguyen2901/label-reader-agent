#!/usr/bin/env python3
"""Turn `claude -p --output-format stream-json --verbose` into a readable live log."""
import json, sys, time

def short(v, n=160):
    s = v if isinstance(v, str) else json.dumps(v, ensure_ascii=False)
    s = " ".join(s.split())
    return s if len(s) <= n else s[: n - 1] + "…"

for line in sys.stdin:
    try:
        ev = json.loads(line)
    except ValueError:
        print(line.rstrip(), flush=True); continue
    t = time.strftime("%H:%M:%S")
    kind = ev.get("type")
    if kind in ("assistant", "user"):
        for b in (ev.get("message") or {}).get("content") or []:
            if not isinstance(b, dict):
                continue
            if b.get("type") == "text" and b.get("text", "").strip():
                print(f"{t}  {b['text'].strip()}", flush=True)
            elif b.get("type") == "tool_use":
                inp = b.get("input") or {}
                arg = inp.get("command") or inp.get("file_path") or inp.get("pattern") or inp
                print(f"{t}  → {b.get('name')}: {short(arg)}", flush=True)
            elif b.get("type") == "tool_result":
                c = b.get("content")
                if isinstance(c, list):
                    c = " ".join(x.get("text", "") for x in c if isinstance(x, dict))
                mark = "✗" if b.get("is_error") else "←"
                print(f"{t}    {mark} {short(c or '', 120)}", flush=True)
    elif kind == "result":
        print(f"\n{t}  ===== RESULT ({ev.get('subtype')}, {round((ev.get('duration_ms') or 0)/60000,1)} min) =====", flush=True)
        print(ev.get("result", ""), flush=True)
