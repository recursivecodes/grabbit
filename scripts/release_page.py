#!/usr/bin/env python3
"""Writes latest.json, releases.json and index.html for a Grabbit release.

Called by scripts/release.sh; releases.json is the running history (newest
first) that the download page lists.
"""
import argparse
import datetime
import html
import json
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent

p = argparse.ArgumentParser()
p.add_argument("--version", required=True)
p.add_argument("--zip", required=True)
p.add_argument("--sha", required=True)
p.add_argument("--size", type=int, required=True)
p.add_argument("--notes", required=True)
p.add_argument("--releases", required=True)
p.add_argument("--base", required=True)
p.add_argument("--out", required=True)
a = p.parse_args()

out = pathlib.Path(a.out)
import re

# Commit subjects → team-facing notes, grouped. Internal changes are left out.
GROUPS = {"feat": "New", "fix": "Fixes", "tweak": "Improvements", "perf": "Improvements"}
HIDDEN = {"chore", "build", "ci", "docs", "test", "refactor", "style"}
ORDER = ["New", "Improvements", "Fixes"]


def group_notes(subjects):
    out = {}
    for line in subjects:
        m = re.match(r"^(\w+)(\([^)]*\))?(!)?:\s*(.+)$", line)
        kind, text = (m.group(1).lower(), m.group(4)) if m else ("", line)
        if kind in HIDDEN:
            continue
        text = text[:1].upper() + text[1:]
        out.setdefault(GROUPS.get(kind, "Improvements"), []).append(text)
    return {g: out[g] for g in ORDER if g in out}


notes = group_notes([l.strip() for l in pathlib.Path(a.notes).read_text().splitlines() if l.strip()])
releases = json.loads(pathlib.Path(a.releases).read_text() or "[]")
releases = [r for r in releases if r.get("version") != a.version]
entry = {
    "version": a.version,
    "date": datetime.date.today().isoformat(),
    "zip": a.zip,
    "url": f"{a.base}/{a.zip}",
    "sha256": a.sha,
    "size": a.size,
    "notes": notes,
}
releases.insert(0, entry)
(out / "releases.json").write_text(json.dumps(releases, indent=2) + "\n")

latest = {"version": a.version, "url": entry["url"], "page": f"{a.base}/index.html",
          "sha256": a.sha, "date": entry["date"]}
(out / "latest.json").write_text(json.dumps(latest, indent=2) + "\n")

# ── Download page ────────────────────────────────────────────────────────────
logo = (ROOT / "Resources" / "logo.svg").read_text()
logo = logo.replace('width="1024" height="1024"', 'width="96" height="96"')


def note_items(notes):
    """Notes as HTML: grouped ({"New": [...], ...}) or a plain list (older releases)."""
    if isinstance(notes, list):
        notes = {"": notes} if notes else {}
    if not any(notes.values()):
        return "<p class=\"meta\">Maintenance release.</p>"
    parts = []
    for group, items in notes.items():
        if group:
            parts.append(f"<h3>{html.escape(group)}</h3>")
        parts.append("<ul>" + "".join(f"<li>{html.escape(n)}</li>" for n in items) + "</ul>")
    return "".join(parts)


def mb(n):
    return f"{n / 1_000_000:.1f} MB"


older = "".join(
    f"""<details><summary><span class="v">{html.escape(r['version'])}</span>
<span class="d">{html.escape(r['date'])}</span>
<a href="{html.escape(r['url'])}">Download</a></summary>
<div class="notes">{note_items(r.get('notes', []))}</div></details>"""
    for r in releases[1:]
)

page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow">
<title>Grabbit {html.escape(a.version)}</title>
<style>
:root {{ --bg:#F4F5F9; --card:#FFFFFF; --fg:#14171F; --muted:#5E6573; --line:#DDE1EA;
        --accent:#4F74E3; --accent-ink:#FFFFFF; --page:#F4EFE6; }}
@media (prefers-color-scheme: dark) {{
  :root {{ --bg:#111319; --card:#1A1D25; --fg:#ECEEF3; --muted:#9BA2B0; --line:#2C303B;
          --accent:#91ABF2; --accent-ink:#0E1220; }}
}}
* {{ box-sizing:border-box; }}
body {{ margin:0; background:var(--bg); color:var(--fg);
       font:15px/1.55 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
       padding:48px max(16px, env(safe-area-inset-left)) 64px; }}
main {{ max-width:680px; margin:0 auto; display:grid; gap:20px; }}
.hero {{ display:flex; gap:20px; align-items:center; }}
.hero svg {{ flex:none; }}
h1 {{ margin:0; font-size:30px; letter-spacing:-0.02em; }}
.sub {{ margin:2px 0 0; color:var(--muted); }}
.card {{ background:var(--card); border:1px solid var(--line); border-radius:14px; padding:22px 24px; }}
.dl {{ display:flex; flex-wrap:wrap; gap:14px 20px; align-items:center; justify-content:space-between; }}
.btn {{ display:inline-block; background:var(--accent); color:var(--accent-ink); text-decoration:none;
       font-weight:600; padding:11px 20px; border-radius:10px; }}
.btn:focus-visible, a:focus-visible {{ outline:2px solid var(--accent); outline-offset:3px; }}
.meta {{ color:var(--muted); font-size:13px; font-variant-numeric:tabular-nums; }}
code {{ font:12px ui-monospace, Menlo, monospace; word-break:break-all; }}
h2 {{ font-size:13px; text-transform:uppercase; letter-spacing:0.08em; color:var(--muted); margin:0 0 10px; }}
ol, ul {{ margin:0; padding-left:20px; }}
li + li {{ margin-top:4px; }}
details {{ border-top:1px solid var(--line); padding:10px 0; }}
details:first-of-type {{ border-top:none; }}
summary {{ cursor:pointer; display:flex; gap:14px; align-items:baseline; }}
summary .v {{ font-weight:600; min-width:4.5em; }}
summary .d {{ color:var(--muted); font-size:13px; flex:1; font-variant-numeric:tabular-nums; }}
summary a {{ color:var(--accent); font-size:13px; }}
details .notes {{ margin:8px 0 4px; color:var(--muted); font-size:14px; }}
.notes h3 {{ font-size:14px; margin:14px 0 6px; }}
.notes h3:first-child {{ margin-top:0; }}
</style>
</head>
<body>
<main>
  <div class="hero">{logo}
    <div><h1>Grabbit</h1><p class="sub">Screenshots and annotation from the menu bar.</p></div>
  </div>

  <section class="card dl">
    <div>
      <div style="font-weight:600">Version {html.escape(a.version)}</div>
      <div class="meta">{html.escape(entry['date'])} · {mb(a.size)} · macOS 13 or later · Apple Silicon &amp; Intel</div>
    </div>
    <a class="btn" href="{html.escape(entry['url'])}">Download Grabbit {html.escape(a.version)}</a>
  </section>

  <section class="card">
    <h2>What's new</h2>
    <div class="notes">{note_items(notes)}</div>
  </section>

  <section class="card">
    <h2>Install</h2>
    <ol>
      <li>Download the zip and open it.</li>
      <li>Drag <b>Grabbit</b> into <b>Applications</b> (replace the old one when updating).</li>
      <li>Open Grabbit. On first launch, allow <b>Screen Recording</b> when asked
          (System Settings → Privacy &amp; Security → Screen Recording).</li>
    </ol>
    <p class="meta" style="margin:14px 0 0">Grabbit checks for new versions and shows
      <b>Update Available</b> in its menu bar menu when one is out.</p>
  </section>

  {f'<section class="card"><h2>Earlier versions</h2>{older}</section>' if older else ''}

  <p class="meta">SHA-256 of this download: <code>{html.escape(a.sha)}</code></p>
</main>
</body>
</html>
"""
(out / "index.html").write_text(page)
print(f"Wrote {out}/latest.json, releases.json, index.html")
