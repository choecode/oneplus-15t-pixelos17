#!/usr/bin/env python3
"""
Zero-dependency upstream ROM tracker for OnePlus 15T (fairlady / PLZ110).
Fetches:
  1. Recent commits from watched GitHub repositories via public Atom feeds
     (avoids unauthenticated GitHub REST API 60 req/hr rate limits).
  2. Recently updated open & merged changes on LineageOS Gerrit.
  3. Exact status & review scores of tracked Gerrit change numbers.

Usage:
  python3 check_upstreams.py [--days 14] [--limit 6] [--json]
"""

import argparse
import concurrent.futures
import datetime as dt
import json
import pathlib
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

USER_AGENT = "fairlady-upstream-watch/1.0"
ATOM_NS = {"atom": "http://www.w3.org/2005/Atom"}


def http_get(url: str, timeout: int = 15) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode("utf-8", errors="replace")


def fetch_github_atom(entry: dict, cutoff: dt.datetime, limit: int) -> dict:
    repo = entry["repo"]
    branch = entry["branch"]
    url = f"https://github.com/{repo}/commits/{branch}.atom"
    result = {
        "group": entry["group"],
        "repo": repo,
        "branch": branch,
        "role": entry["role"],
        "commits": [],
        "error": None,
    }
    try:
        xml_text = http_get(url)
        root = ET.fromstring(xml_text)
        for item in root.findall("atom:entry", ATOM_NS):
            updated_s = (item.findtext("atom:updated", "", ATOM_NS) or "").strip()
            title = (item.findtext("atom:title", "", ATOM_NS) or "").strip()
            author = (item.findtext("atom:author/atom:name", "", ATOM_NS) or "").strip()
            link_el = item.find("atom:link", ATOM_NS)
            href = link_el.attrib.get("href", "") if link_el is not None else ""
            sha = href.rstrip("/").split("/")[-1][:10] if "/commit/" in href else ""

            updated_dt = None
            if updated_s:
                try:
                    updated_dt = dt.datetime.fromisoformat(updated_s.replace("Z", "+00:00"))
                except ValueError:
                    updated_dt = None

            if updated_dt and updated_dt < cutoff and len(result["commits"]) > 0:
                continue

            result["commits"].append({
                "sha": sha,
                "date": updated_s[:10],
                "author": author,
                "title": " ".join(title.split()),
                "url": href,
                "recent": bool(updated_dt and updated_dt >= cutoff),
            })
            if len(result["commits"]) >= limit:
                break
    except Exception as exc:
        result["error"] = str(exc)
    return result


def gerrit_get_json(url: str):
    raw = http_get(url)
    if raw.startswith(")]}'"):
        raw = raw.split("\n", 1)[1]
    return json.loads(raw)


def fetch_gerrit_recent(projects: list, days: int) -> dict:
    proj_q = " OR ".join(f"project:{p}" for p in projects)
    query = f"({proj_q}) -age:{days}d"
    url = (
        "https://review.lineageos.org/changes/?q="
        + urllib.parse.quote(query)
        + "&o=LABELS&n=40"
    )
    try:
        items = gerrit_get_json(url)
        cleaned = []
        for ch in items:
            labels = ch.get("labels", {})
            cr = max((v.get("value", 0) for v in labels.get("Code-Review", {}).get("all", [])), default=0)
            ver = max((v.get("value", 0) for v in labels.get("Verified", {}).get("all", [])), default=0)
            neg_ver = min((v.get("value", 0) for v in labels.get("Verified", {}).get("all", [])), default=0)
            ver_score = neg_ver if neg_ver < 0 else ver
            cleaned.append({
                "number": ch.get("_number"),
                "project": ch.get("project", "").replace("LineageOS/", ""),
                "branch": ch.get("branch", ""),
                "status": ch.get("status", ""),
                "subject": ch.get("subject", ""),
                "updated": (ch.get("updated", "") or "")[:10],
                "cr": cr,
                "verified": ver_score,
                "url": f"https://review.lineageos.org/c/{ch.get('project')}/+/{ch.get('_number')}",
            })
        return {"items": cleaned, "error": None}
    except Exception as exc:
        return {"items": [], "error": str(exc)}


def fetch_tracked_gerrit(tracked: list) -> list:
    out = []
    if not tracked:
        return out
    q = " OR ".join(f"change:{t['number']}" for t in tracked)
    url = "https://review.lineageos.org/changes/?q=" + urllib.parse.quote(q) + "&o=LABELS"
    by_num = {}
    try:
        for ch in gerrit_get_json(url):
            labels = ch.get("labels", {})
            cr_vals = [v.get("value", 0) for v in labels.get("Code-Review", {}).get("all", [])]
            ver_vals = [v.get("value", 0) for v in labels.get("Verified", {}).get("all", [])]
            by_num[ch.get("_number")] = {
                "status": ch.get("status", ""),
                "project": ch.get("project", "").replace("LineageOS/", ""),
                "subject": ch.get("subject", ""),
                "updated": (ch.get("updated", "") or "")[:10],
                "cr": min(cr_vals) if any(v < 0 for v in cr_vals) else (max(cr_vals) if cr_vals else 0),
                "verified": min(ver_vals) if any(v < 0 for v in ver_vals) else (max(ver_vals) if ver_vals else 0),
                "url": f"https://review.lineageos.org/c/{ch.get('project')}/+/{ch.get('_number')}",
            }
    except Exception as exc:
        for t in tracked:
            out.append({**t, "error": str(exc)})
        return out

    for t in tracked:
        info = by_num.get(t["number"], {"status": "NOT_FOUND", "subject": "", "updated": "", "cr": 0, "verified": 0})
        out.append({**t, **info, "error": None})
    return out


def print_markdown(gh_results: list, gerrit_recent: dict, tracked: list, days: int):
    now_str = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    print(f"# OnePlus 15T (`fairlady`) Upstream Watch Report ({now_str}, window={days}d)\n")

    print("## 1. Tracked LineageOS Gerrit Changes")
    print("| Change | Status | CR / V | Updated | Repo & Subject | Note |")
    print("|---|---|---|---|---|---|")
    for t in tracked:
        if t.get("error"):
            print(f"| #{t['number']} | ERR | - | - | {t['error']} | {t['note']} |")
        else:
            print(
                f"| [#{t['number']}]({t.get('url', '')}) | `{t['status']}` | "
                f"CR:{t['cr']:+d} / V:{t['verified']:+d} | {t['updated']} | "
                f"`{t.get('project', '')}`: {t['subject']} | {t['note']} |"
            )

    print(f"\n## 2. LineageOS Gerrit Activity (last {days} days)")
    if gerrit_recent["error"]:
        print(f"- ERROR: {gerrit_recent['error']}")
    elif not gerrit_recent["items"]:
        print("- No Gerrit updates in window.")
    else:
        for ch in gerrit_recent["items"]:
            print(
                f"- `[#{ch['number']}]({ch['url']})` `{ch['status']}` "
                f"(CR:{ch['cr']:+d}/V:{ch['verified']:+d}, {ch['updated']}) "
                f"`{ch['project']}` — {ch['subject']}"
            )

    print(f"\n## 3. GitHub Watched Repositories (commits within last {days} days highlighted)")
    cur_group = None
    for r in gh_results:
        if r["group"] != cur_group:
            cur_group = r["group"]
            print(f"\n### {cur_group}")
        header = f"- **`{r['repo']}`** (`{r['branch']}`) — {r['role']}"
        print(header)
        if r["error"]:
            print(f"  - ⚠️ Fetch failed: `{r['error']}`")
            continue
        recent_commits = [c for c in r["commits"] if c["recent"]]
        shown = recent_commits if recent_commits else r["commits"][:2]
        if not recent_commits:
            print(f"  - _(No commits in last {days}d; latest head below)_")
        for c in shown:
            tag = "🆕" if c["recent"] else "  "
            print(f"  - {tag} `{c['date']}` `{c['sha']}` {c['title']} ({c['author']})")


def main():
    parser = argparse.ArgumentParser(description="Check OnePlus 15T (fairlady) upstream ROM repos & Gerrit.")
    parser.add_argument("--days", type=int, default=14, help="Lookback window in days (default: 14)")
    parser.add_argument("--limit", type=int, default=6, help="Max commits per GitHub repo (default: 6)")
    parser.add_argument("--json", action="store_true", help="Output machine-readable JSON")
    args = parser.parse_args()

    watchlist_path = pathlib.Path(__file__).resolve().parent.parent / "references" / "watchlist.json"
    cfg = json.loads(watchlist_path.read_text(encoding="utf-8"))
    cutoff = dt.datetime.now(dt.timezone.utc) - dt.timedelta(days=args.days)

    gh_results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        futs = [pool.submit(fetch_github_atom, entry, cutoff, args.limit) for entry in cfg["github_repos"]]
        gerrit_recent_fut = pool.submit(fetch_gerrit_recent, cfg["gerrit_projects"], args.days)
        tracked_fut = pool.submit(fetch_tracked_gerrit, cfg["tracked_gerrit_changes"])
        gh_results = [f.result() for f in futs]
        gerrit_recent = gerrit_recent_fut.result()
        tracked = tracked_fut.result()

    if args.json:
        print(json.dumps({
            "days": args.days,
            "tracked_gerrit": tracked,
            "gerrit_recent": gerrit_recent,
            "github": gh_results,
        }, ensure_ascii=False, indent=2))
    else:
        print_markdown(gh_results, gerrit_recent, tracked, args.days)


if __name__ == "__main__":
    main()
