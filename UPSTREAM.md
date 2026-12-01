# Upstream

**Undamap** is a HarmonyOS port of **wifi-heatmapper**:

| | |
| --- | --- |
| Repository | https://github.com/hnykda/wifi-heatmapper |
| Website and guide | https://wifi-heatmapper.danielalder.cz |
| Author | Daniel Alder ([@hnykda](https://github.com/hnykda)) |
| Licence | MIT (see `reference/upstream/LICENSE`) |
| Ported version | **0.10.0** |
| Ported commit | `1543e3a` — *Access point markers on the floor plan (#154) (#157)* |
| Ported on | 2026-11-22 |
| Caught up to | **1.0.0** (`0bf59fb`, 2026-11-28) on 2026-11-29 — scanning every access point in range, scanned-signal heat maps, marker icons |

The full source of the 0.10.0 commit is kept at `reference/upstream/`
(read-only, no `.git`), so the port can always be compared with what it was
ported from. The 1.0.0 changes are described in
[docs/port-feasibility.md](docs/port-feasibility.md) §6.

## Keeping the port up to date

The ported repository has the original registered as a git remote named
`upstream` (set up by `git init` + the command below), and
`scripts/sync-upstream.ps1` does the bookkeeping:

```powershell
# one-time: register the original in this repository
git remote add upstream https://github.com/hnykda/wifi-heatmapper.git

# check what changed upstream since the ported commit
pwsh scripts/sync-upstream.ps1

# check against a specific upstream revision
pwsh scripts/sync-upstream.ps1 -Revision v0.11.0
```

The script fetches `upstream`, extracts that revision to a temporary directory,
diffs it against `reference/upstream`, and prints the files that changed
(plus a `git diff --no-index` you can read). Nothing is applied
automatically: a change has to be ported by hand, because the HarmonyOS app is
ArkTS, not Next.js/React.

When the port has caught up:

1. copy the new upstream source over `reference/upstream/`
2. update the table above (version, commit, date)
3. commit both together, so the reference snapshot always names the version
   the port was made from.

## What was ported, and what was not

Everything the app itself needs is ported: the four tabs, the survey file
format with all its migrations, the WebGL heat map pipeline (in native C++),
the CSVs, the iperf3 speed test, the dialogs, the design tokens.

Not ported (they belong to the desktop/web project):

* the Next.js API routes and the SSE measurement job (a local store replaces
  them),
* the MCP server for AI agents (`src/mcp/`),
* the macOS Wi-Fi helper, the Windows `netsh`/`wlanapi` and Linux `iw`
  backends (HarmonyOS reads Wi-Fi through `@ohos.wifiManager`),
* the desktop packaging (`desktop/`), Docker, the website (`site/`), the
  Playwright e2e suite and the unit tests.

`port-spec/` holds the implementation-ready specification that was extracted
from the original source while porting (data model, heat map rendering, floor
plan interactions, UI copy and design tokens) — useful when porting a future
upstream change.
