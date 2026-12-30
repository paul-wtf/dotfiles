#!/usr/bin/env python3
"""Claude and Antigravity usage for the bar, one JSON line per call.

  claude-usage.py stats                       Claude + Antigravity activity, merged with the cached devpod data
  claude-usage.py raw                         mergeable local aggregates (what devpod returns)
  claude-usage.py fetch-remote                refresh the devpod cache
  claude-usage.py limits [--response F]       Claude plan limits
  claude-usage.py agy-limits [--response F]   Antigravity quota
"""
import json, os, re, shlex, subprocess, sys, time, urllib.error, urllib.request
from datetime import datetime
from pathlib import Path

CONFIG_DIR = Path(os.environ.get("CLAUDE_CONFIG_DIR", Path.home() / ".claude"))
AGY_DIR = Path(os.environ.get("AGY_DATA_DIR", Path.home() / ".gemini/antigravity-cli"))
CACHE_FILE = Path(os.environ.get(
    "CLAUDE_USAGE_CACHE_DIR",
    Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "quickshell",
)) / "usage-devpod.json"
KUBE_CONTEXT = "paulwtf"
DEFAULT_REMOTE = [
    "kubectl", "--context", KUBE_CONTEXT, "-n", "devpod",
    "exec", "-i", "deploy/devpod", "-c", "devpod", "--",
]
REMOTE_MAX_AGE = 3600
WINDOWS = {"5h": 5 * 3600, "24h": 24 * 3600, "7d": 7 * 86400}
USAGE_URL = "https://api.anthropic.com/api/oauth/usage"
WEEKDAYS = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
EFFORT_RE = re.compile(r"-(none|minimal|low|medium|high|xhigh|max)$")


def parse_ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()


def now():
    s = os.environ.get("CLAUDE_USAGE_NOW")
    return parse_ts(s) if s else time.time()


def remote_cmd():
    if "CLAUDE_USAGE_REMOTE" in os.environ:
        val = os.environ["CLAUDE_USAGE_REMOTE"].strip()
        return shlex.split(val) if val else None
    return DEFAULT_REMOTE


def display_name(model_id):
    m = EFFORT_RE.sub("", model_id)
    if m.startswith("claude-"):
        parts = m.removeprefix("claude-").split("-")
        return parts[0].capitalize() + (" " + ".".join(parts[1:]) if parts[1:] else "")
    if m.startswith("gemini-"):
        parts = [p.capitalize() for p in m.removeprefix("gemini-").split("-") if p and not p.isdigit()]
        return "Gemini " + " ".join(parts) if parts else "Gemini"
    return m


def is_prompt(e):
    if e.get("isMeta") or e.get("isSidechain"):
        return False
    content = (e.get("message") or {}).get("content")
    if isinstance(content, list):
        return not any(isinstance(c, dict) and c.get("type") == "tool_result" for c in content)
    return isinstance(content, str)


def read_claude(oldest):
    responses, prompts, activity = {}, [], []
    for path in (CONFIG_DIR / "projects").rglob("*.jsonl"):
        subagent = "subagents" in path.parts
        try:
            if path.stat().st_mtime < oldest:
                continue
            with open(path, encoding="utf-8", errors="ignore") as f:
                for line in f:
                    if '"type":"user"' not in line and '"usage"' not in line:
                        continue
                    try:
                        e = json.loads(line)
                        ts = parse_ts(e["timestamp"])
                    except (ValueError, KeyError, TypeError):
                        continue
                    if ts < oldest or e.get("type") not in ("user", "assistant"):
                        continue
                    activity.append((ts, None if subagent else e.get("sessionId")))
                    msg = e.get("message") or {}
                    if e["type"] == "user":
                        if not subagent and is_prompt(e):
                            prompts.append(ts)
                    elif msg.get("usage") and msg.get("model") != "<synthetic>":
                        u = msg["usage"]
                        r_io = (u.get("input_tokens") or 0) + (u.get("output_tokens") or 0)
                        r_cache = (u.get("cache_creation_input_tokens") or 0) + (u.get("cache_read_input_tokens") or 0)
                        # One API response is written once per content block, each
                        # line carrying the same usage.
                        responses[(msg.get("id"), e.get("requestId"))] = (ts, msg.get("model"), r_io, r_cache)
        except OSError:
            continue
    return list(responses.values()), prompts, activity


def read_agy(oldest):
    responses, prompts, activity = [], [], []
    for path in (AGY_DIR / "brain").glob("*/.system_generated/logs/transcript.jsonl"):
        sid = path.parent.parent.parent.name
        try:
            if path.stat().st_mtime < oldest:
                continue
            top_level = False
            file_ts = []
            with open(path, encoding="utf-8", errors="ignore") as f:
                for line in f:
                    try:
                        e = json.loads(line)
                        ts = parse_ts(e["created_at"])
                    except (ValueError, KeyError, TypeError):
                        continue
                    if e.get("source") == "USER_EXPLICIT":
                        top_level = True
                    if ts < oldest:
                        continue
                    file_ts.append(ts)
                    if e.get("type") == "USER_INPUT" and e.get("source") == "USER_EXPLICIT":
                        prompts.append(ts)
                    inp = e.get("input_tokens")
                    if isinstance(inp, int) and not isinstance(inp, bool):
                        r_io = inp + (e.get("output_tokens") or 0)
                        r_cache = e.get("cache_read_tokens") or 0
                        responses.append((ts, e.get("model"), r_io, r_cache))
            conv_sid = sid if top_level else None
            for ts in file_ts:
                activity.append((ts, conv_sid))
        except OSError:
            continue
    return responses, prompts, activity


def last_days(t_now):
    today = time.localtime(t_now)
    midnight = time.mktime((today.tm_year, today.tm_mon, today.tm_mday, 0, 0, 0, 0, 0, -1))
    days = [time.localtime(midnight - d * 86400 + 43200) for d in range(6, -1, -1)]
    return days, [time.strftime("%F", d) for d in days]


def aggregate(events, t_now):
    responses, prompts, activity = events
    windows = {}
    for w, span in WINDOWS.items():
        since = t_now - span
        io = cache = 0
        by_model, by_hour = {}, {}
        for ts, model, r_io, r_cache in responses:
            if ts < since:
                continue
            io += r_io
            cache += r_cache
            total = r_io + r_cache
            if model:
                by_model[model] = by_model.get(model, 0) + total
            hour = str(time.localtime(ts).tm_hour)
            by_hour[hour] = by_hour.get(hour, 0) + total
        recent = [(ts, sid) for ts, sid in activity if ts >= since]
        windows[w] = {
            "io": io,
            "cache": cache,
            "prompts": sum(1 for ts in prompts if ts >= since),
            "sessions": sorted({sid for _, sid in recent if sid}),
            "dates": sorted({time.strftime("%F", time.localtime(ts)) for ts, _ in recent}),
            "by_hour": by_hour,
            "by_model": by_model,
        }

    _, dates = last_days(t_now)
    heat = {date: [0] * 24 for date in dates}
    for ts, _, r_io, r_cache in responses:
        lt = time.localtime(ts)
        date = time.strftime("%F", lt)
        if date in heat:
            heat[date][lt.tm_hour] += r_io + r_cache

    return {"windows": windows, "heat": heat}


def merge(raws):
    windows = {}
    for w in WINDOWS:
        io = cache = prompts = 0
        sessions, dates = set(), set()
        by_hour, by_model = {}, {}
        for r in raws:
            rw = (r.get("windows") or {}).get(w) or {}
            io += rw.get("io") or 0
            cache += rw.get("cache") or 0
            prompts += rw.get("prompts") or 0
            sessions.update(rw.get("sessions") or ())
            dates.update(rw.get("dates") or ())
            for h, v in (rw.get("by_hour") or {}).items():
                by_hour[str(h)] = by_hour.get(str(h), 0) + v
            for m, v in (rw.get("by_model") or {}).items():
                by_model[m] = by_model.get(m, 0) + v
        windows[w] = {
            "io": io,
            "cache": cache,
            "prompts": prompts,
            "sessions": sorted(sessions),
            "dates": sorted(dates),
            "by_hour": by_hour,
            "by_model": by_model,
        }

    heat = {}
    for r in raws:
        for date, hours in (r.get("heat") or {}).items():
            row = heat.setdefault(date, [0] * 24)
            for i in range(min(24, len(hours))):
                row[i] += hours[i]
    return {"windows": windows, "heat": heat}


def finalize(raw_data, t_now):
    windows = {}
    for w in WINDOWS:
        rw = raw_data["windows"][w]
        io, cache = rw["io"], rw["cache"]
        by_hour, by_model = rw["by_hour"], rw["by_model"]
        windows[w] = {
            "tokens": io + cache,
            "io": io,
            "cache": cache,
            "prompts": rw["prompts"],
            "sessions": len(rw["sessions"]),
            "active_days": len(rw["dates"]),
            "peak_hour": int(max(by_hour, key=by_hour.get)) if by_hour else None,
            "model": display_name(max(by_model, key=by_model.get)) if by_model else None,
        }

    days, dates = last_days(t_now)
    heat = raw_data["heat"]
    heatmap = {
        "days": [WEEKDAYS[d.tm_wday] for d in days],
        "cells": [heat.get(date, [0] * 24) for date in dates],
    }
    return {"windows": windows, "heatmap": heatmap}


def load_cache():
    try:
        data = json.loads(CACHE_FILE.read_text())
        return data if isinstance(data, dict) else None
    except (OSError, json.JSONDecodeError):
        return None


def save_cache(data):
    CACHE_FILE.parent.mkdir(parents=True, exist_ok=True)
    tmp = CACHE_FILE.with_name(f".{CACHE_FILE.name}.{os.getpid()}.tmp")
    tmp.write_text(json.dumps(data))
    os.replace(tmp, CACHE_FILE)


def raw():
    t_now = now()
    oldest = t_now - max(WINDOWS.values())
    return {
        "claude": aggregate(read_claude(oldest), t_now),
        "antigravity": aggregate(read_agy(oldest), t_now),
    }


def stats():
    t_now = now()
    oldest = t_now - max(WINDOWS.values())
    local = {
        "claude": aggregate(read_claude(oldest), t_now),
        "antigravity": aggregate(read_agy(oldest), t_now),
    }
    cache = load_cache()
    if remote_cmd() is None and cache is None:
        remote = None
    else:
        fetched_at = (cache or {}).get("fetched_at") or 0
        remote = {
            "name": "devpod",
            "fetched_at": fetched_at,
            "error": (cache or {}).get("error"),
            "merged": False,
        }
        if cache and isinstance(cache.get("raw"), dict) and t_now - fetched_at <= REMOTE_MAX_AGE:
            for p in ("claude", "antigravity"):
                if isinstance(cache["raw"].get(p), dict):
                    local[p] = merge([local[p], cache["raw"][p]])
            remote["merged"] = True

    return {
        "claude": finalize(local["claude"], t_now),
        "antigravity": finalize(local["antigravity"], t_now),
        "remote": remote,
    }


def kube_login_ok():
    try:
        r = subprocess.run(
            ["kubectl", "config", "view", "--minify", "--context", KUBE_CONTEXT, "-o", "json"],
            stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10,
        )
        if r.returncode != 0:
            return True
        users = json.loads(r.stdout).get("users") or []
    except (OSError, subprocess.TimeoutExpired, json.JSONDecodeError):
        return True
    if not users:
        return True
    ex = (users[0].get("user") or {}).get("exec") or {}
    cmd, args = ex.get("command"), ex.get("args") or []
    if not cmd or "oidc-login" not in args:
        return True
    try:
        r = subprocess.run(
            [cmd, *args, "--skip-open-browser"],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20,
        )
        return r.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def fetch_remote():
    cmd = remote_cmd()
    if cmd is None:
        return {"ok": False, "error": "disabled"}
    prev = load_cache() or {}

    def fail(err):
        save_cache({
            "fetched_at": prev.get("fetched_at") or 0,
            "raw": prev.get("raw"),
            "error": err,
        })
        return {"ok": False, "error": err}

    if "CLAUDE_USAGE_REMOTE" not in os.environ and not kube_login_ok():
        return fail("login")
    try:
        r = subprocess.run(
            cmd + ["python3", "-I", "-", "raw"],
            input=Path(__file__).read_bytes(),
            capture_output=True,
            timeout=180,
        )
    except subprocess.TimeoutExpired:
        return fail("timeout")
    except OSError as e:
        return fail(type(e).__name__)
    if r.returncode != 0:
        return fail(f"exit {r.returncode}")
    try:
        data = json.loads(r.stdout.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return fail("bad output")
    if not isinstance(data, dict) or "claude" not in data or "antigravity" not in data:
        return fail("bad output")
    save_cache({"fetched_at": int(now()), "raw": data, "error": None})
    return {"ok": True, "error": None}


def label(limit):
    base = {"weekly_all": "Woche", "weekly_scoped": "Woche"}.get(
        limit.get("kind"), limit.get("kind", "?"))
    model = ((limit.get("scope") or {}).get("model") or {}).get("display_name")
    return f"{base} {model}" if model else base


def fetch():
    # Read-only: refreshing here would rotate the refresh token and sign the CLI out.
    creds = json.loads((CONFIG_DIR / ".credentials.json").read_text())
    req = urllib.request.Request(USAGE_URL, headers={
        "Authorization": "Bearer " + creds["claudeAiOauth"]["accessToken"],
        "anthropic-beta": "oauth-2025-04-20",
    })
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        return {"error": {"type": f"http_{e.code}"}}


def limits(response_file=None):
    try:
        data = json.loads(Path(response_file).read_text()) if response_file else fetch()
    except Exception as e:
        return {"ok": False, "error": type(e).__name__}
    if "limits" not in data:
        return {"ok": False, "error": (data.get("error") or {}).get("type", "no limits")}
    return {"ok": True, "fetched_at": int(now()), "limits": [{
        "label": label(l),
        "percent": l.get("percent") or 0,
        "severity": l.get("severity") or "normal",
        "resets_at": int(parse_ts(l["resets_at"])) if l.get("resets_at") else 0,
    } for l in data["limits"] if l.get("kind") != "session"]}


def agy_limits(response_file=None):
    try:
        if response_file:
            data = json.loads(Path(response_file).read_text())
        else:
            r = subprocess.run(
                ["agy", "usage", "--json"],
                stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60,
            )
            if r.returncode != 0:
                return {"ok": False, "error": f"exit {r.returncode}"}
            data = json.loads(r.stdout)
    except Exception as e:
        return {"ok": False, "error": type(e).__name__}
    groups = ((data.get("command") or {}).get("data") or {}).get("groups") or []
    if data.get("status") != "SUCCESS" or not groups:
        return {"ok": False, "error": data.get("status") or "no groups"}

    out = []
    for g in groups:
        short = re.sub(r"\s+models$", "", g.get("name") or "", flags=re.I).replace(" and ", "/")
        buckets = sorted(
            g.get("buckets") or [],
            key=lambda b: 0 if b.get("window") == "5h" else 1 if b.get("window") == "weekly" else 2,
        )
        for b in buckets:
            rem = b.get("remaining_fraction", 0)
            if rem is None:
                rem = 0
            used = round(max(0.0, min(100.0, (1.0 - rem) * 100.0)), 1)
            win = b.get("window") or ""
            win_label = "5h" if win == "5h" else "Woche" if win == "weekly" else win
            sev = "critical" if used >= 90 else "warning" if used >= 70 else "normal"
            rt = b.get("reset_time")
            out.append({
                "label": f"{short} {win_label}".strip(),
                "percent": used,
                "severity": sev,
                "resets_at": int(parse_ts(rt)) if rt else 0,
            })
    return {"ok": True, "fetched_at": int(now()), "limits": out}


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode == "stats":
        result = stats()
    elif mode == "raw":
        result = raw()
    elif mode == "fetch-remote":
        result = fetch_remote()
    elif mode == "limits":
        result = limits(sys.argv[3] if sys.argv[2:3] == ["--response"] else None)
    elif mode == "agy-limits":
        result = agy_limits(sys.argv[3] if sys.argv[2:3] == ["--response"] else None)
    else:
        sys.exit(__doc__)
    print(json.dumps(result), flush=True)
