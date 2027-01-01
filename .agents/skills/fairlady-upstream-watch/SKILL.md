---
name: fairlady-upstream-watch
description: >-
  Monitors and audits upstream Android 17 / LineageOS 24 / crDroid 17 / PixelOS 17
  repositories and LineageOS Gerrit queues for OnePlus 15T (fairlady / PLZ110 / sm8850).
  Use whenever the user asks to check upstream ROM updates, track LineageOS/crDroid/Gerrit
  changes, triage cherry-pick candidates for the next PixelOS build (v9+), or audit whether
  custom patches in adapt_fairlady_pixelos17.sh have been merged upstream.
---

# OnePlus 15T (`fairlady`) Upstream ROM Watch & Triage

Use this skill to scan all watched upstream GitHub repos and LineageOS Gerrit changes for **OnePlus 15T (`fairlady` / `PLZ110` / `sm8850`)**, cross-check them against our local repo (`scripts/adapt_fairlady_pixelos17.sh`, `TODO.md`, `manifests/fairlady.xml`), and produce a prioritized triage report for the next ROM release.

## Step 1: Run the Upstream Scanner

Execute the bundled zero-dependency Python scanner (uses GitHub Atom feeds + LineageOS Gerrit REST API to avoid GitHub REST API rate limits):

```bash
python3 .agents/skills/fairlady-upstream-watch/scripts/check_upstreams.py --days 14
```

- Adjust `--days` (e.g. `7`, `14`, `30`) to match the window since the last check or last ROM release.
- Add `--json` if you need structured output for programmatic filtering.
- The authoritative repo and Gerrit change list lives in [references/watchlist.json](./references/watchlist.json).

## Step 2: Cross-Check Against Local Repository

Before recommending any commit or Gerrit change, inspect the current local state in parallel:
1. [scripts/adapt_fairlady_pixelos17.sh](../../../scripts/adapt_fairlady_pixelos17.sh) — check if we already carry a local patch/cherry-pick for it (so we can flag **deduplication / cleanup** once upstream merges it!).
2. [TODO.md](../../../TODO.md) — check existing v9+ plans and tracked items.
3. [manifests/fairlady.xml](../../../manifests/fairlady.xml) — check which repos/branches are pulled directly on `repo sync`.

For any high-value commit or Gerrit patch, inspect the actual diff before recommending it:
- GitHub commit diff: `curl -fsSL https://github.com/<org>/<repo>/commit/<sha>.patch`
- Gerrit patch diff: `curl -fsSL https://review.lineageos.org/changes/<change_id>/revisions/current/patch | base64 -d`

## Step 3: Strict OnePlus 15T (`fairlady`) Safety Triage Rules

### Mandatory Gate: Reproduce / Verify on Device Before Cherry-Picking（先复现取证，绝不盲搬）

Never blindly port a community/upstream fix just because it looks good on paper. Before recommending any non-trivial fix for the next build, classify how it is verified against the user's real OnePlus 15T (`fairlady`):

1. **Behavior / Bug Fixes — Reproduce First via ADB or Guided User Steps**:
   - Use wireless ADB (`logcat`, `dumpsys`, `/data/system/dropbox`, `/data/tombstones`, `getprop`, `settings`, `sysfs`) or guide the user step-by-step to reproduce the **pre-fix failure / symptom** on the actual phone first (e.g., capturing the exact `SecurityException` in dropbox, confirming a missing animation/toggle, or measuring a sysfs/HAL behavior).
   - Define the **exact post-fix verification command** alongside the recommendation so every patch is closed-loop verified after flashing.
   - If the issue does **not** reproduce on our OnePlus 15T, do **not** cherry-pick it—park it in "观望" or skip it to keep the ROM clean.
2. **Hardware / Overlay / Framework Symbols — Probe Device & Target Source First**:
   - Confirm required kernel sysfs nodes actually exist and respond validly on the phone (e.g., never port `OplusLtpo` when `min_fps`/`test_te` return `Invalid argument`).
   - Confirm every overlay `<bool>` / Java symbol exists in PixelOS `seventeen-qpr2` before adding it.
3. **Security / Defensive Upstream Syncs (ASB / Spoofing / Hardening)**:
   - For defensive fixes that cannot be trivially reproduced in daily UI (e.g., monthly ASB CVEs, TrickyStore memory hardening), explicitly state why it is defensive, show the minimal diff scope, and confirm zero regression surface before asking the user to approve.

Classify every candidate into **4 clear buckets**:

1. **✅ 建议立即合入下一版（高收益 / 低风险）**：
   - Verified upstream fixes for display, auto-brightness, camera, haptics, telephony/5G, SSR, Wi-Fi/BT, SELinux, or Android 17 framework bugs.
2. **🧹 上游已合入（下次 `repo sync` 可精简本地补丁）**：
   - Any patch currently applied in `adapt_fairlady_pixelos17.sh` or `patches/v6/` that LineageOS or PixelOS has now officially merged (confirm exact parity before dropping local fallback).
3. **👀 继续观望（暂不合入）**：
   - Unverified (`Verified-1` or unreviewed) Gerrit patches;
   - High-blast-radius rewrites (e.g. source-built QCOM PAL audio stack `#523627`/`#523629`, ADFR `#504300`);
   - Full vendor blob / 41-partition firmware bumps (e.g. `TheMuppets` `17.0.2.301+` blobs) — batch separately when ready to flash matching 41-partition firmware.
4. **🚫 严禁照搬（OnePlus 15 / `infiniti` 硬件不兼容项）**：
   - **NEVER** blindly copy `infiniti` (`PLK110`) panel/displayconfig, `0816` vibrator tables (15T uses **`0809`**), camera configs, or firmware (`abl` / `efisp` / `modem`).
   - **NEVER** copy crDroid-only framework bools (`config_HardwareVideoEncode` etc.) that do not exist in PixelOS `frameworks/base` without verifying symbol existence first.

## Step 4: Output Format & Follow-Up

Present a concise Chinese summary grouped by the 4 buckets above (with commit SHA / Gerrit `#id`, affected subsystem, impact on 15T daily use, and whether it conflicts with existing patches).

If the user approves incorporating selected items:
1. Update `scripts/adapt_fairlady_pixelos17.sh` idempotently (and validate with `bash -n`).
2. Update `TODO.md` and `references/watchlist.json` (add any newly discovered repos or Gerrit numbers).
3. Run the private repo's `check_public_sanitize.sh` if present before committing/pushing to the public repo.
