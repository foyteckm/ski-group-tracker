# Club Groups (ski instructor app)

Owner: Mark, PSIA alpine instructor (Breckenridge). Static PWA on GitHub Pages: https://foyteckm.github.io/ski-group-tracker/

## Layout
- `app/` – **Club Groups** (the live product). Single file `app/index.html` (HTML+CSS+JS inline). Supabase sign-in + sync (`SB_URL`/`SB_KEY` publishable key at top of script). Demo mode = "Try the demo" button with fictional sample data.
- `app/sw.js` – offline cache. **Bump the `ski-coach-app-vN` cache name on every change** or phones keep the old copy.
- `app/supabase.js` – vendored @supabase/supabase-js UMD.
- `demo/` – standalone demo (no login). Keep in sync with app UI changes; bump `ski-coach-demo-vN`.
- `schuss/` – **Schuss Club**: copy of Club Groups for the Schuss Ski Club. Passcode screen first (SHA-256 of code in `PASS`), 3 preset regular-club groups, no resort. Same login; data in `schuss_state` table. Cache `schuss-club-vN`.
- `activities/` – PSIA activities reference app (in use; text encrypted in `activities.enc.json`).
- `index.html`, `club/` (root) – retired original apps. Don't delete without asking.

## Data model (app)
One JSON doc per user in Supabase `app_state.data`: `groups` (type `season` = Custom club, `dropin` = Regular club), `students` (custom club: goals[], plan[{goal,drill}]), `logs` (custom club entries: date, resort, conds, note), `drop` (regular club days: skiers[{name,goals,comment}], day comment), `cues`, `profile`. `accounts` table holds plan (trial|season|comp|demo).
- **Regular club skiers are shared** (Club Groups, Tele Club, demo/; not Schuss): one list per app in tables `skiers` (app alpine|tele, name, goals, level) and `skier_notes` (skier, date, conds, note, author, `group_id` = the author's own personal Regular group). Groups stay personal. Only `accounts.plan` comp|season can see/write (`has_skier_access()`); others see "Ask Mark for the instructor access code, then enter it in Settings." Settings → Instructor access code calls `redeem_access_code()` (security definer; only the code's SHA-256 is in the repo) and sets plan comp for good. Notes editable only by their author. SQL: `supabase/shared-skiers.sql` (ran on top of `shared-regular-clubs.sql`, whose club tables are now an unused backup). In the app: `R` + offline queue (`rPut`/`rPull`). Personal doc keeps `dnote` (whole-group day comments) and the old `drop` as backup. Custom clubs are not shared.

## Rules from Mark
- KISS. Don't add fields/features he didn't ask for.
- Drills/activities: only names from the PSIA-AASI National Alpine Activities List v1.2a (`ACTS` list). No PSIA description text in the app.
- No 1–5 ratings. Regular club has no resort (Breckenridge only). Custom club has resort per day.
- Never put real student names/notes in the repo (it's public).
- Instructions to Mark: short, numbered, non-contradictory.
- Anything Mark should copy and paste (prompts, SQL, commands) goes in a code block, never in quotes.
- Mark works in VS Code + Claude Code + Terminal (repo cloned to ~/ski-group-tracker). Give steps for that setup.
