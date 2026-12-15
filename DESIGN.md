# Repforge — design

> Working title. The display name may change; internal IDs are deliberately neutral
> (Dart package `gym_tracker`, Android `applicationId` `io.github.farhanadikap.gymtracker`).

## Purpose and scope

A personal Android app for tracking strength, hypertrophy and calisthenics training:
form guides, a training journal, a rest timer and workout plans. Built for one user
(the author) and as a mobile-development learning project. Not published to the Play Store;
installed directly from the development machine.

## Stack

| Area | Decision |
|---|---|
| Framework | Flutter (VS Code, Android command-line tools, no Android Studio) |
| Local database | drift (SQLite, typed queries, watched queries, migrations) |
| State management | Riverpod |
| Charts | fl_chart |
| Remote (M5) | Supabase Postgres, email + password auth, RLS `user_id = auth.uid()`, migrations in `supabase/migrations/` |
| Development target | Windows desktop, content area 412 × 760 logical px (phone width; height fits a 1080p screen at 125 %) |
| Device target | Android phone over wireless debugging (USB as fallback); checked at the end of every milestone |

## Architecture

Feature-first, lighter clean architecture. Dependencies point inward; core logic never
imports Flutter or drift.

```
lib/
  core/            db (drift), theme, router, platform services, utils
  features/
    workout/       data/ (repository, dao)  domain/ (progression engine)  ui/  providers.dart
    routines/      data/  ui/  providers.dart          ← no domain/ for plain CRUD
    exercises/     ...
    history/       ...
    analytics/     data/ (SQL queries)  domain/ (e1rm)  ui/
    readiness/     ...
    sync/          (M5)
test/              unit tests for every domain/ service
```

- A feature gets a `domain/` folder only when it has logic worth testing.
- Android-only capabilities sit behind interfaces with an Android implementation and a
  desktop stand-in, chosen by Riverpod at startup:
  `RestAlert`, `Haptics`, `WakeLock`, `BatteryOptimizationPrompt`.

## Data model rules

- Every user-data row has a client-generated UUID, `updated_at`, `deleted_at` (soft delete)
  and a `synced` flag. Timestamps are stored in UTC.
- The bundled exercise library is read-only seed data and never syncs.
- Sync (M5): hand-written. On reconnect push unsynced rows, then pull rows changed since the
  last pull. Last write wins (single user).
- JSON export / import (M2) as a manual backup, in Settings (gear on Home):
  - Export writes `repforge-backup-YYYY-MM-DD.json` through the system save dialog (Files /
    Drive). It holds every row of custom exercises, notes, routines, workouts and sets as
    stored (soft-deleted ones included), plus the rotation pointer and reminder settings.
    Device-only state (rest timer, seed version, one-time setup) stays out.
  - Import merges by id and never deletes: missing rows are added, a row is replaced only
    when the file's `updated_at` is newer, settings are added only if missing here. One
    transaction: a file that does not fit changes nothing. Files from a newer schema are
    refused with "update the app first". A confirmation shows the file's date and counts.

## Exercises and form

- Bundled open dataset (free-exercise-db; licence to be verified before bundling) plus custom exercises.
- Per exercise: personal "my cues" and "common mistakes" fields.
- Heavy / light tag (defaults from compound / isolation), editable.
- Tracking types: weight × reps · bodyweight reps ± added/assisted load · timed hold · progression variation.
- Calisthenics progressions defined in bundled JSON (ordered variations).

## Workout flow

- Start "Next: <routine>" from the rotation. "Choose routine…" opens a sheet with every routine
  (next one marked) and an empty workout; doing a routine out of order moves the rotation on
  from that routine, so the same routine never comes twice in a row.
- Exercise rows show a small thumbnail (first dataset photo, cached on first view; an icon for
  the tracking type when there is no photo).
- A routine lists exercises in order, each with working sets, a rep range per set (hold time for
  holds; equal ends = fixed target) and optional warm-up sets. Defaults: 3 sets; heavy 6–10,
  light 10–15, holds 20–40 s. The rotation order is set by dragging on the Routines screen.
- Scrolling list of exercises; the current set has steppers pre-filled with the suggestion
  and a "Last: …" hint from the previous session.
- Swap (exercises with nothing done yet) or add exercises for one session without changing the
  routine. A routine workout copies each exercise's target, so later routine edits don't rewrite
  history. New sets start from last session's values, else at the bottom of the target range.
- The rotation keeps a pointer to the next routine. Finishing a routine workout moves it past that
  routine; Skip on Home moves it on without training; discarding or an empty workout leaves it.
- Warm-up set type "W": excluded from progression, PRs, volume and the RPE estimate.
- No supersets.
- Screen stays on during a workout; a short tick on Done; at the end of rest the "Rest over" notification buzzes twice (400 ms, pause, 400 ms), app open or not.
- Main actions in the thumb zone; tap targets at least 56 dp.

## Rest timer

- Global defaults: heavy 3:00, light 2:00. Starts automatically on Done. −30 / Skip / +30.
- Full-screen rest screen.
- Implementation stores the rest end time (no tick counter), shows a lock-screen notification
  with a native countdown, and schedules an exact alarm (`USE_EXACT_ALARM`) for the end alert,
  so it survives the process being killed.
- One-time setup screen asking to exempt the app from battery optimisation ("Never sleeping").
- Actual rest duration is recorded on every set.

## Progression engine

- Double progression per exercise: rep range (e.g. 8–12); when all sets hit the top,
  suggest + increment and reset to the bottom.
- Increments (kg): barbell 2.5, dumbbell 2, kettlebell 4, machine / cable 5, bodyweight and
  other 2.5. Settings › Weight steps changes them per kind of equipment for the whole gym (kept
  in app_meta and in backups); an exercise's own "Weight step" on its form guide wins over that.
  The step is what the + / − buttons move, what progression adds, and the lightest prefill.
- RIR is stored on the set it was asked after (`workout_sets.rir`, null = not asked or skipped).
- Conservative loading: minimum 5 reps and an RPE 8 cap
  (`load ≤ e1RM ÷ (1 + (targetReps + 2) / 30)`). Never prompts a 1RM test.
- Reps in reserve (RIR): optional prompt after the last set of each exercise, on the rest screen;
  when skipped, estimated from e1RM. It appears after the last working set of a rep-based
  exercise (not holds, not warm-ups) as 0 1 2 3 4 5+ buttons that can be changed while the rest
  runs, with Skip to hide it. The answer shows on the set's row ("60 kg × 9 · RIR 2").
- Short-rest rule: a set after less than 70 % of target rest that misses its reps does not count
  as a miss; if it hits the target it still counts as a success.
- Two consecutive misses → suggest a −10 % deload.
- Calisthenics: hitting target reps / hold time suggests the next variation.
- Everything is a suggestion; the user can always override.
- How it decides (`workout/domain/progression.dart`), from the last two sessions of the exercise:
  - Each working set is judged against the target its session had (today's if it had none):
    at the top = hit, below the bottom = miss, short-rested and below the top = excused.
  - Every counted set hit → +1 increment from the last set's load, reps to the bottom. If that
    passes the RPE 8 cap it stays at the same load ("capped"). Holds, and calisthenics
    variations with a harder one, suggest the next variation instead.
  - A miss in each of the last two sessions → deload: −10 % rounded down to a step (loaded
    lifts), one step less added load (bodyweight; never into assistance), none for holds.
  - Anything else repeats the load, aiming for more reps.
  - Bodyweight progresses by added load (2.5 kg), or less assistance.
  - e1RM = Epley with reps in reserve counted as reps, from sets of ≤ 12 reps; without an
    e1RM there is no cap. A skipped RIR is estimated from the previous session's e1RM.
  - Only exercises with a target (routine workouts) get suggestions.
- On the workout screen each exercise shows the suggestion under its target: green for more
  weight or the next variation, amber for capped or deload, grey for the same load. New working
  sets start from it. A next variation has "Swap" (while nothing is done yet): "This workout",
  or "From now on", which also puts it in the routine with the same sets and target.

## Journal and analytics

- Readiness check-in before a workout (optional): sleep hours + optional quality (1–5), energy (1–5).
  Soreness and pain go into free-text notes. Stored on the workout. A card at the top of a new
  workout asks "How are you today?" (Check in / Skip) until the first set is done; sleep starts
  from the last check-in. Filled in, it is one line, editable there and in History.
- Bodyweight: one reading per day (logging a day again replaces it), from a card on Home with
  the change since the reading before; tap one to change or delete it.
- Notes per session and per exercise. Bodyweight log.
  - A workout note (⋮ → Add workout note; shown at the top of the workout and in History) and a
    note on each exercise in a workout (its ⋮ → Add note). An exercise's note from the last
    session shows next time as "Last time: …". Both stay editable in History. Blank clears.
- e1RM trend (Epley, only from sets of ≤ 12 reps) · PR list · PR badges · training streak ·
  hard sets per muscle group per week · consistency heatmap and session duration ·
  sleep and energy vs e1RM · bodyweight trend. No tonnage.
- How it counts (`analytics/domain/`), from done working sets only, the open workout included:
  - PR kinds: heaviest (or least assistance), most reps at a load used before (heavier loads
    count too, so a deload is no PR), best e1RM, longest hold. An exercise's first workout is
    only the baseline. Within a workout a record belongs to the set that still holds it at the
    end, so working up in weight marks the top set only; a PR from an earlier workout stays. It
    shows as a green "PR" on the set's row and a count in History.
  - e1RM for trends and PRs uses the reps done; RIR answers are left out, so a guess cannot
    make a PR (the RPE 8 cap does use them).
  - Streak: weeks in a row (Monday–Sunday) with a workout. The current week counts once
    trained and does not break the streak before it ends.
  - Hard sets: one per done working set, for the exercise's main muscle group; stretching and
    cardio (the dataset's category) are left out.
- Progress tab, top to bottom: streak, consistency, hard sets this week against last week,
  strength, latest PRs (with a Records list of every exercise's best set and e1RM), workout
  length, sleep and energy, bodyweight. Cards without enough data say what is missing.
- Charts (fl_chart): one orange (`AppColors.chart`, a step deeper than the accent) because
  each shows one thing; touch a point, column or day to read it.
  - Consistency: 16 weeks as a calendar, one ramp by done sets (1–9, 10–19, 20+). Stretches
    count here, since the day was trained.
  - Strength: best e1RM per day as a line, for the exercise done most or one you pick.
  - Workout length: the last 12 as columns. Over 4 hours means left open: not counted, and
    the card says so.
  - Sleep and energy: two scatter plots, never two scales on one chart. Lifts have different
    maxes and all grow, so each workout is its e1RMs against the average of the 3 workouts
    before, in percent. Shown from 5 workouts on, with group averages as text.
  - Bodyweight: the Home log as a line.

## Scheduling

Rotation-based ("next routine in order", not fixed weekdays), with local reminder
notifications on chosen training days.

- Reminders: chosen weekdays + one time (default 18:00), set from Home. The notification says
  "Next up: <routine>". A day you already trained (finished, or a workout in progress) is skipped.
- Scheduled as one-off notifications for the next 28 days and rescheduled whenever the settings,
  the next routine or today's training change while the app runs, so the text stays current.
  Settings live in app_meta (device-local).
- Settings → Debug has checks for the phone's alerts, each saying what it tests and what to
  expect: "Test reminder" (shows the reminder now) and "Test rest alert" (a 10-second rest;
  greyed out during a workout so it cannot replace a real rest timer).

## UI

- Dark theme only, Material 3, accent orange `#FF7A1A`.
- Status colours: green = hit / PR, amber = short rest / deload suggestion, red = miss.
- Numbers in Oswald with tabular figures; body text in Roboto.
- Filled cards without borders, 12 dp corner radius.
- Bottom tabs: Home · History · Exercises · Progress. Routines are managed from Home.

## Engineering

- Unit tests for `domain/` services only (progression, e1RM, RPE cap, short-rest rule,
  deload rule, rotation order), table-driven.
- GitHub Actions: `flutter analyze` + `flutter test` on every push. Signed release APK builds later.
- MIT licence.

## Milestones

| # | Deliverable |
|---|---|
| M0 | Toolchain, project skeleton, theme, CI; Windows and Android builds working |
| M1 | Exercise library + form cues, all tracking types, empty workout, set logging, warm-up sets, basic history list, rest timer |
| M2 | Routines, rotation, per-session swaps, reminders, JSON export / import |
| M3 | Progression engine and RIR prompt |
| M4 | Notes, readiness, bodyweight, analytics, PR badges, streak |
| M5 | Supabase sync with auth and RLS |
| Later | Calisthenics skill tree, video review, pose detection, Health Connect sleep import, AI insights, signed APK builds in CI |
