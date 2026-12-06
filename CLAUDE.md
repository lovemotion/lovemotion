# LoveMotion — Claude Code Instructions

## What This Is
LoveMotion is a standalone Common Lisp (SBCL) matching engine, Apache 2.0, air-gapped from HeyU (Elixir/Phoenix): no shared DB, no shared code. Only derived **digital twins** cross the boundary, keyed by opaque twin IDs (`tw_...`), via a DigitalOcean Spaces courier as an off-hours batch. **No PII anywhere in this system** — identity lives in a separate locked-down third system nothing here holds a foreign key into.

The engine is one deterministic pure function: twin-set → match-set. Postgres and the courier are adapters underneath fetch/persist seams; **domain code never knows about them**.

Read `Handoff.md` for the full design rationale. This file is the working summary.

## The Pipeline (locked 2026-07-01)
```
twins in (courier)
  → eligibility gate         (work-ethic floor, confidence-guarded)
  → pair dealbreaker filters (family plans, pet allergy, substances,
                              sexual hard limits)
  → 7-axis scoring           (scalars, matrices, tag-set)
  → weighted composite       (confidence discounts weight: min(confA, confB);
                              shrunk toward 0.5 by :prior-weight 1.0 —
                              thin/weak evidence lowers the LEVEL)
  → coverage floor           (:min-shared-axes 3 — too little shared
                              evidence is not a match at ANY score)
  → findings generation      (min 1, max 4 per match — never blank)
  → versioned payload out    (courier)
```
Each stage narrows or annotates; no stage reaches backward.

## Layout
```
lovemotion.asd       — :lovemotion (pure core, zero deps) + :lovemotion/test
src/
  package.lisp       — defpackage + boundary-contract header
  engine.lisp        — the whole pipeline: structs, config, axes, matrices,
                       gate, dealbreakers, scoring, findings, run-matching
  fixtures.lisp      — the golden twins (alpha/bravo/charlie), smoke-test
  courier.lisp       — MessagePack codecs: payload out, twin batches in
  transport.lisp     — courier transport: local dir + DO Spaces (zs3 shim)
  db.lisp            — Postgres adapter under the fetch/persist seams
  batch.lisp         — courier batch entrypoint: drain → run → ship
  harness.lisp       — the clean room: engine over a pool (read-only DB /
                       twins/v1 batch file / synthetic cohort), per-axis
                       visibility, ships nothing (deploy/harness-run.sh).
                       :emit writes the matches/v1 payload to a LOCAL file —
                       the simulated handoff (deploy/simulate-run.sh)
  cohort.lisp        — synthetic cohorts: hundreds of invented twins from
                       archetypes + coverage tiers, deterministic from a seed,
                       + population report (deploy/cohort-report.sh). Pure.
  cohort-diff.lisp   — THE TUNING INSTRUMENT: one cohort through two engine
                       configurations, reporting who moved. Config knobs AND
                       matrix contents (progv over the matrix defparameters),
                       named scenarios (deploy/cohort-diff.sh). Pure.
  cast.lisp          — THE STANDING CAST: 24 named invented people, coherent
                       enough to hold in your head and form hypotheses about,
                       + 18 checked hypotheses and a roster that teaches the
                       twin data model (deploy/cast-run.sh). Pure. NOT CI.
  watch.lisp         — THE INTERNAL NIGHTLY RUN: cast + a FRESH cohort each
                       night (seed from the date) against population
                       assertions — test layer 3 (deploy/watch-run.sh,
                       lovemotion-watch.timer 04:30 UTC). Pure. NOT CI.
  lab.lisp           — cohorts through the real Postgres path into
                       lovemotion_lab ONLY (name-suffix guard), incl. replay
                       verification (deploy/lab-run.sh)
test/
  golden.lisp        — blessed payloads + golden-test (plain equal, no framework)
  properties.lisp    — metamorphic properties: the engine vs ITSELF under a
                       controlled mutation. Never re-blessed (deploy/invariants-run.sh)
  coverage.lisp      — every matrix cell reached, every finding code shipped,
                       every code documented, every reject branch taken. The
                       mute-cell audit lives here. Never re-blessed
  bench.lisp         — THE scoreboard: engine over 19 invented people, ordinal
                       expectations over named cases + a readable spec of the
                       twin data model. Pure; no DB/network/creds, cannot ship.
                       Run it: deploy/bench-run.sh  (~1s)
site/                — static landing page for lovemotion.io (palette +
                       assets cut from lovemotion_art.png; self-contained)
FINDINGS.md          — finding-code vocabulary shared with HeyU
COURIER.md           — courier convention: bucket, keys, handshake, wire shapes
Handoff.md           — design handoff: rationale, schema design, rejected list
```

## Load & Test
```bash
# The bench — how matching gets tested. One box, ~1s, nothing leaves.
deploy/bench-run.sh

# The layers that never need re-blessing: ~1.7s, pure.
deploy/invariants-run.sh

# Who moves if I change this? Read the "the bar" section first.
deploy/cohort-diff.sh 1000 1 floor-1       # what the coverage floor did
deploy/cohort-diff.sh 600 1 attachment-v0  # what attachment v1 did
deploy/cohort-diff.sh 600 1 k-2            # what raising k would do
deploy/cohort-diff.sh                      # lists the scenarios

# Is the production loop running? (one line per 15-min tick)
cat courier/log
sudo journalctl -u lovemotion-batch -n 50     # detail + backtraces

# The test lane: HeyU <-> bucket <-> us, invented people only.
sudo journalctl -u lovemotion-batch-test -n 20   # what the lane has done
deploy/test-lane-seed.sh 40 1        # publish invented twins to twins/test/
sudo systemctl start lovemotion-batch-test.service   # one tick by hand

# The internal nightly run, by hand. Fresh population every day.
deploy/watch-run.sh                  # 1000 twins, seed from today's date
LM_WATCH_SEED=777 deploy/watch-run.sh  # reproduce a specific night
sudo journalctl -u lovemotion-watch -n 20   # what the timer has been finding
cat watch/log                        # one line per night, HELD or SURPRISED

# 24 named invented people, with hypotheses. Internal, ships nothing.
deploy/cast-run.sh                 # roster + matches + hypotheses, ~2s
LM_CAST_ROSTER=0 deploy/cast-run.sh  # skip the roster

# Populations: what the engine does to hundreds of invented people.
deploy/cohort-report.sh 1000 1     # size, seed — pure, no DB, ~2.4s
deploy/lab-run.sh 200 1            # same cohort through Postgres + replay
deploy/lab-dbtest.sh               # the DESTRUCTIVE tests, safely, vs the lab

# Simulate a match handoff: invented people in -> report + the exact
# matches/v1 payload, as a local file in gitignored sim/. No DB, no
# creds, no network. Reproducible from (size, seed) alone.
deploy/simulate-run.sh 200 1       # size, seed [, top]
# A real HeyU twin batch instead of a cohort (same emit, same no-ship):
LM_HARNESS_EMIT=sim/out.msgpack deploy/harness-run.sh batch.msgpack

# Load
sbcl --load ~/.quicklisp/setup.lisp \
     --eval "(push #p\"/home/danny/development/lovemotion/\" asdf:*central-registry*)" \
     --eval "(ql:quickload :lovemotion)"

# Golden test (the CI step)
sbcl --non-interactive --load ~/.quicklisp/setup.lisp \
     --eval "(push #p\"/home/danny/development/lovemotion/\" asdf:*central-registry*)" \
     --eval "(asdf:test-system :lovemotion)"
```
The golden test asserts `(lovemotion:run-matching lovemotion:*fixture-twins*)` is `equal` to the blessed payload in `test/golden.lisp`. Any engine behavior change must either preserve it bit-for-bit or **consciously re-bless**: run `(lovemotion:smoke-test)`, verify the new payload by hand, paste it into `+golden-payload+`, and say so in the commit message.

## The Seven Axes (love languages was cut — do not re-add)
| axis-id | value kind | scoring | weight |
|---------|-----------|---------|--------|
| `:chronotype` | scalar 0–1 | 1 − \|a−b\| | 1.0 |
| `:home-vs-outside` | scalar 0–1 | 1 − \|a−b\| | 1.0 |
| `:conflict-style` | categorical | matrix **v2** | 1.5 |
| `:attachment` | categorical | matrix **v1** | 1.5 |
| `:ambition` | scalar 0–1 | scalar-floor (< 0.30 → ×0.5) | 1.0 |
| `:humor` | tag set | Jaccard — NOT embeddings | 1.0 |
| `:curiosity` | scalar 0–1 | 1 − \|a−b\| | 1.0 |

`:cross` scoring exists in the dispatcher, deliberately errors — no live axis until one earns it (candidate: emotional expressiveness give/need, combined with MIN not average).

## Dealbreaker Axes (stage 2 — vetoes, never scored)
| axis-id | values | clash rule |
|---------|--------|-----------|
| `:family-plans` | `:yes :no :open` | hard yes × hard no; `:open` collides with neither |
| `:pet-allergy` / `:must-have-pet` | boolean | allergy × must-have, both directions |
| `:substance-use` / `:substance-boundary` | use `:none :social :regular`; boundary `:none-acceptable :social-ok :no-limit` | one twin's use exceeds the other's stated boundary, both directions |
| `:sexual-requirements` / `:sexual-limits` | opaque tag sets — engine does set math only, HeyU owns tag meaning | a requirement appears on the other's hard-limit list, both directions |

Missing data on either side never vetoes (same no-gating-on-noise spirit as the eligibility gate).

## Two Lanes (added 2026-12-06)
The courier carries two independent conversations over one bucket and one
key. `LM_COURIER_LANE` is a single knob; both prefixes derive from it.

| lane | twins | matches | our DB | real people | timer |
|------|-------|---------|--------|-------------|-------|
| `v1` | `twins/v1/` | `matches/v1/` | `lovemotion_v0` | **yes** | `lovemotion-batch.timer` — **ARMED 2026-12-06, */15min** |
| `test` | `twins/test/` | `matches/test/` | `lovemotion_lab` | no | `lovemotion-batch-test.timer` — stood down 12-06, one command to return |

**Lane and database are cross-checked; a mismatch is refused outright**
(`lovemotion.batch:assert-lane`): the test lane may only ever touch a
`_lab` database, the production lane never one. That guard is what makes
an unattended test lane safe — without it, one wrong line in an env file
drains invented people into the production pool, which is not a crash,
not a corruption, invisible in every log, and unrecoverable (the `twins`
FKs are NO ACTION by design). It caught `deploy/lab-dbtest.sh` on first
contact: pinning the lab DB while leaving the lane at its `v1` default
*is* a crossed lane.

**Shipping needs a positive opt-in on either lane: `LM_COURIER_SHIP=1`.**
Unset means drain + match + persist but write nothing. This is the
kill-switch deferred on 12-05. **If the production timer is ever
re-armed, `/etc/lovemotion/batch.env` needs `LM_COURIER_SHIP=1` or it
will run and send nothing** — a deliberate failure direction, since a
forgotten variable costs a shipment where the opposite costs an
unintended one.

One knob, not two prefix settings, on purpose: two can express
`twins/test/` against `matches/v1/`. Lane names are allowlisted because
a lane name reaches an object key. Guards tested in
`test/lane.lisp` (`lovemotion/lane-test`, pure — safe in CI and on this
box): 30 assertions incl. `prod_labs` refused by suffix, unset lane
defaulting to **production** not test, and the kill-switch's accepted
spellings.

## The Production Lane Is Live Again (re-armed 2026-12-06)
**Danny's call, and he had resolved his own precondition first:** he said
on 12-06 "it is disabled until I can work with you to NOT SEND
invitations", then "I think I have everything resolved in HeyU, it should
be scheduled to run every 15 minutes." The invitation/send path is a
**HeyU** concern — LoveMotion has no email, SMTP, SMS or notification
code at all (grepped 12-06: zero hits) and could not acquire one without
a new dependency.

Current state, verified 2026-12-06 ~03:50Z:
- `lovemotion-batch.timer` **enabled**, `OnCalendar=*:00/15`,
  `Persistent=false` (a 15-min job has nothing to catch up on; the cursor
  makes a skipped window a no-op), `RandomizedDelaySec=60` so we are not
  listing the bucket at the instant HeyU writes it. `MemoryMax=800M`.
- `/etc/lovemotion/batch.env` carries `LM_COURIER_SHIP=1` — **Danny added
  this himself at 03:36:32Z.** Without it the timer runs and sends
  nothing, which is the deliberate failure direction.
- `lovemotion-batch-test.timer` **stood down** (redundant once the real
  loop runs, and two 15-min SBCL jobs contend on a 1 GB box). Units stay
  installed: `sudo systemctl enable --now lovemotion-batch-test.timer`.
- `deploy/courier-batch-run.sh` now appends one line per tick to
  gitignored `courier/log`, so "is the loop running?" is `cat courier/log`
  and not a journalctl incantation. The journal still gets everything
  verbatim including backtraces — that is how the 11-16 Spaces failure
  was diagnosed, so the rewrite captures stdout to a temp file and
  `cat`s it rather than swallowing it.

**HEYU'S PIPE IS LIVE AGAIN:** `twins/v1/20261206T032913Z-batch-000029
.msgpack` landed 03:29:13Z, the first since batch-000028 on 2026-10-10.

**What happened on the first real round trip, in order, because it is
instructive:**
1. 03:29:13Z HeyU ships batch-000029.
2. 03:35:18Z Danny runs the batch by hand: `drained 1, ship OFF`. **The
   kill-switch did its job on first contact with real data** — the batch
   drained and matched and sent nothing, because `LM_COURIER_SHIP` was
   not yet set.
3. 03:35:49Z a second invocation fails: `SignatureDoesNotMatch` then
   `ZS3::UNSUPPORTED-CREDENTIALS` — the env file was mid-edit. **Now
   hardened:** `make-spaces-transport-from-env` only checked for MISSING
   variables, so a blank one sailed through and surfaced much later as a
   signature mismatch naming neither the file nor the variable. It now
   rejects empty and whitespace-only values by name (verified for all
   five).
4. 03:36:32Z Danny adds `LM_COURIER_SHIP=1`.
5. 03:36:35Z a run **ships `matches/v1/20261206T033635Z-47656789-...`** —
   the first real production payload since 2026-07-12.
6. 03:45/03:46Z the armed timer ticks: `drained 0` (cursor caught up).

**AND THAT FIRST PAYLOAD IS THE WHOLE ARGUMENT FOR THE TEST LANE.**
Decoded from the bucket: 130 bytes, `pool-size 1`, **`matches` = 0, and
the matches field byte is `0x90` — an empty ARRAY.** The pool holds one
twin, so zero matches is the only correct answer. Until 02:58:56Z that
same payload would have carried `matches: nil` (`0xc0`), because of the
bug the test lane surfaced 38 minutes earlier. **The fix shipped in the
very first production payload it could possibly have affected.** Had the
lane not been built first, HeyU's first message back after five months
would have been malformed.

**WHAT TO EXPECT NEXT, so a quiet pipe is not read as breakage:** the
production pool was purged on 12-02 (R16) and now holds 1 twin. With
`:min-shared-axes 3`, **a cold-start pool produces few or no matches for
a while** — the old July pool averaged ~2.5 axes/twin against a 3-axis
floor, which is the caveat recorded under COVERAGE FLOOR. So HeyU should
expect well-formed EMPTY match payloads until twins accumulate coverage.
That is the floor working, not a fault.

**NOT VERIFIABLE FROM THIS BOX:** whether HeyU actually suppresses
invitations/notifications now. That is Danny's stated precondition and it
lives entirely on their side; nothing here can check it. Also still
unverified there: `@min_score 0.75` in `Heyu.LoveMotion.Reveal`, and
whether `substantial?/2` counts only confident axes.

The clean-room tools (`bench`, `cohort`, `cast`, `watch`, `harness`)
still have **no transport dependency at all** and cannot write anywhere —
that guarantee is unchanged and is structural, not policy.

## Going Live Is Not A Goal
**Nobody is invited until Danny says so, and that is not on any schedule.**
Not 2026. Danny's estimate is well into 2027, and it is his call alone.

He suspended matching 2026-10-10 **because the push to go live kept coming
up**, which is the opposite of what this repo should be doing to him. So:

- Do not propose go-live, soft launches, pilots, real users, or "readiness."
  Do not frame work as a step toward launch. Do not report a "critical path."
- Matching running ≠ matching shipping. The wanted state is the engine
  exercised **continuously over invented people**, with shipping structurally
  impossible — not avoided by policy, impossible by dependency graph
  (`lovemotion/bench` and `lovemotion/harness` do not depend on
  `lovemotion/transport`; there is no code path from either to the bucket).
- HeyU not shipping twins is **not a blocker**. There is nothing to wait for.
  The bench is the test bed and it is complete on this box.
- The work is making the matching *good*: tuning, more comparison points,
  arguing with results. That is the whole job for the foreseeable future.

## Iron Rules
- **Confidence must never silently default to 1.0.** Fixtures are 1.0 by design; real twins never are.
- **Matrices are immutable**: tuning = new version + flip active pointer, never edit. Only the ORDERING of cells is load-bearing at MVP scale; Danny has ordinal-level veto.
- **Eligibility is computed per run, never stored on the twin.** `:unassessed` (missing value or confidence < 0.70) is NEVER `:ineligible` — no gating on noise.
- **Per-axis scores never cross the boundary** — findings only (see FINDINGS.md).
- **Every match ships ≥1 finding** (universal maintenance rule). A blank schedule is a lie.
- **Pair ordering** (`twin_a < twin_b` by `string<`) enforced in Lisp at the single write site + DB CHECK as tripwire. No trigger auto-swap.
- **LoveMotion never writes prose and never calls LLMs.** HeyU owns all prose. Name HeyU, not its chatbot: that was Lexi + Atlas, is **Scout** as of 2026-12, and will be something else eventually — the air gap is with HeyU, not with a component on their side.

## Rejected — do not re-propose
Prolog/rules engine; embedding categoricals; pgvector in the MVP loop; BEFORE INSERT pair-swap trigger; S3 ETag matrix integrity; storing eligibility on twins; love-languages axis; LoveMotion calling LLMs.

## Postgres (adapter — schema design in Handoff.md)
- `axis_values` is **append-only**: PK (twin_id, axis_id, observed_at), never UPDATE. Runs read latest-per-(twin,axis) as of `runs.started_at` via `DISTINCT ON`.
- Typed-value trio (scalar/categorical/tagset) with `CHECK num_nonnulls(...) = 1`. Normalized, NOT JSONB.
- `provenance` ∈ observed | self-reported | inferred — load-bearing (involuntary-channels thesis).
- Pipeline wraps snapshot+read in one REPEATABLE READ transaction.
- `runs` carries `config_snapshot` + `matrix_versions` JSONB; `run_twins` freezes the pool — every historical run bit-for-bit replayable.

## History
The previous architecture (13-rule engine, pgvector ANN, hunchentoot HTTP API) lives on branch `archive/rules-engine`. It was **retired from the droplet 2026-07-12** (service stopped/disabled, unit archived in gitignored `backups/`, nginx proxy blocks removed — there is no public API surface anymore; v0's courier replaced it). Don't build on it. nginx serves only `site/` at lovemotion.io; redeploy with `deploy/deploy-site.sh`. Its old DB data was left in place (inert, disk only).

**This working directory IS the production droplet** (`ubuntu-s-1vcpu-1gb-lovemotion-01`, lovemotion.io — confirmed by machine-id 2026-07-10). Dev and prod are one box: `lovemotion_v0` here is the live DB the nightly courier batch feeds. Consequences:
- **Never run `lovemotion/db-test` or `lovemotion/batch-test` bare here** — with the default environment they TRUNCATE the production DB, courier cursor included. Run them **only** via `deploy/lab-dbtest.sh`, which pins `LM_DB_NAME=lovemotion_lab` and refuses any name not ending in `_lab`. (Before the lab DB existed, 2026-12-05, CI was the only place they could run at all.)
- **`lovemotion_lab`** is the throwaway peer of prod: same `schema.sql` + `seed-v0.sql`, same role, invented people only, and nothing ships out of it (the batch timer reads `lovemotion_v0` per `/etc/lovemotion/batch.env`). Build/rebuild with `scripts/create-lab-db.sh [--reset]`. Anything in `lovemotion.lab` that writes calls `assert-lab-db` first, so a misread env errors instead of seeding the real pool with fake twins.
- `deploy/deploy-site.sh` and the `ssh lovemotion.io` in it are this box addressing itself (key `~/.ssh/lovemotion_droplet`, passwordless sudo) — harmless, and keeps working if dev ever moves off-box.
- Mind the 1 GB RAM: heavy SBCL compiles share the box with nginx, Postgres, the old API, and the 03:15 UTC batch timer.

## Next Actions (owner-approved order)
1. ~~Golden test~~ ✓ (now four blessed payloads: base + mixed-confidence + dealbreakers + slow-burn)  2. ~~ASDF/repo structure + FINDINGS.md~~ ✓  3. ~~Postgres adapter~~ ✓ (`src/db.lisp`; dev DB `lovemotion_v0`; integration test `(asdf:test-system :lovemotion/db-test)` — DESTRUCTIVE truncate, needs LM_DB_PASS)
4. Courier adapter (Spaces): ~~MessagePack serialization~~ ✓ (`src/courier.lisp`, both directions); ~~transport code~~ ✓ (`src/transport.lisp` + `src/zs3-shim.lisp`, `COURIER.md` convention; test `(asdf:test-system :lovemotion/transport)`); ~~bucket + LoveMotion key~~ ✓ (sfo3, live round-trip tested 2026-07-10; creds in gitignored `.env`, load via `set -a && source .env`); ~~COURIER.md veto pass~~ ✓ (Danny, 2026-07-10, all keep); ~~batch entrypoint~~ ✓ (`src/batch.lisp`: `(lovemotion.batch:courier-batch-run)` drains twins/v1 → runs → ships matches/v1, skips the run when the courier is quiet; cursor + idempotency tables in schema; test `(asdf:test-system :lovemotion/batch-test)` — DESTRUCTIVE, needs live DB). ~~scheduling on the droplet~~ ✓ (`deploy/lovemotion-batch.{service,timer}`, nightly 03:15 UTC, first-run verified 2026-07-10; env in droplet `/etc/lovemotion/batch.env`). ~~HeyU's Spaces plumbing~~ ✓ (~~agreement~~ ✓ ~~Elixir encoder~~ ✓ ~~HeyU's scoped key~~ ✓ minted 2026-07-11; ~~30-day lifecycle rule~~ ✓ set + verified 2026-07-11 via `deploy/set-lifecycle.lisp`; first two real twin batches landed in twins/v1 night of 2026-07-11 — 1 + 17 twins, confidences 0.15–0.60, decode verified against our codec; HeyU's reader verified both directions incl. run-id as UUID *string* — was an `<int>` doc bug in COURIER.md, fixed 2026-07-12 before it bit). ~~first integration batch~~ ✓ **GO-LIVE COMPLETE 2026-07-12**: run `e7912af9` shipped 21 matches (pool 19), HeyU ingested and resolved all 21 to real users. Getting there surfaced and fixed, same day: snapshot-vs-delta batch overlap (now absorbed via ON CONFLICT DO NOTHING; COURIER.md says deltas preferred), the pool product call (gate ejects `:ineligible`, admits `:unassessed` — Danny; mixed golden consciously re-blessed), and a no-evidence guard (zero shared axes → not a match; run `79c5bdbd` shipped 153 finding-less matches before the guard, object deleted from bucket, HeyU never ingested it). Both sides polled **every 15 min** during integration (we shipped :00/15, HeyU shipped :10/15 and read :05/15; full loop closed in <30 min). **MATCHING PAUSED since 2026-10-10** (Danny, deliberate): HeyU's shipper stopped after batch-000028. His reason, stated 2026-12-04: **the push to go live kept coming up**, so he shut the pipe to make it stop. This is a settled decision with no reopening date — see "Going Live Is Not A Goal" above; bucket empty both directions (30-day lifecycle). On 2026-11-30: cadence reverted to nightly 03:15 UTC (dev-cadence lines preserved in timer comments), timer path switched to `courier-batch-run/retry` (a transient Spaces non-XML response had killed the 2026-11-16 16:35Z tick unhandled), journald capped at 200M, box dist-upgraded + rebooted. NOTES: prod DB purged of golden fixtures + Jul 3 smoke run 2026-07-12 (pre-purge pg_dump in gitignored `backups/`). The work-ethic floor is dormant — HeyU derives no `:work-ethic` axis yet, so nobody is ever `:ineligible`. ~~Sparse-coverage pairs outscore data-rich ones (coverage unpriced)~~ ✓ RESOLVED in two steps: priced 2026-12-01 (`:prior-weight 1.0`), then floored 2026-12-05 (`:min-shared-axes 3`) once measurement showed pricing alone cannot bar a thin pair — see COVERAGE FLOOR below.
5. **The clean room (CURRENT, started 2026-11-30)**: exercise the engine with NOTHING shipped anywhere, so matching can be inspected, argued with and tuned for as long as that takes. Two tools, neither of which depends on `lovemotion/transport`, so neither *can* ship: **`deploy/bench-run.sh`** (pass/fail scoreboard over 19 invented people — the normal way to test matching) and **`deploy/harness-run.sh`** (per-pair, per-axis detail over a real pool or a batch file). ~~Harness skeleton~~ ✓ 2026-12-01 (`src/harness.lisp` + `deploy/harness-run.sh`: live pool read-only or a twins/v1 batch file, no transport dependency so it CANNOT ship; per-axis scores visible — they still never cross the boundary). First real-data run confirmed HeyU's bench finding: top 10 pairs are ALL 1-shared-axis, scores 0.95–1.00; coverage pricing (prior-shrinkage composite) is the agreed next engine change, bench-first. ~~HeyU's bench copy re-baselined~~ ✓ 2026-12-01 (16/17 on the live engine, up from 13/15 — the gate handles `:unassessed` natively now, so the old work-ethic workaround is gone).
**TUNING PASS 2026-12-01** (Danny's two rulings): `:prior-weight 1.0` ON (coverage pricing live) + **conflict-matrix v1** (slow-burn x slow-burn 0.20 -> 0.60, `:quiet-cold-war` finding retained; DB `conflict-style-active-version` flipped to 1). All four goldens consciously re-blessed. Bench cast lives at gitignored `bench-cast.msgpack`; sweep with `deploy/bench-ksweep.lisp`, labels in `lovemotion.harness:*bench-cast-labels*`.
~~**The bar question**~~ ✓ RESOLVED 2026-12-02 (Danny): **HeyU's `@min_score` drops 0.8 -> 0.75**, because k=1.0 costs every pair ~0.05 (adam+beth 0.860 -> 0.814) and the 0.8 bar was calibrated against UNSHRUNK scores — holding it would make the system stricter than designed rather than more accurate. At 0.75: adam+beth 0.814 and cole+dana 0.771 both clear, thin pairs stay out (0.724). The matrix stays ordinally conservative (slow-burn x slow-burn joint 4th) instead of the 0.85 that a 0.8 bar would have forced. **HeyU-side change, Danny's to apply** — `@min_score 0.75` in `Heyu.LoveMotion.Reveal`. CAVEAT to verify there: at 0.75 `beth_unsure` (0.788) clears our bar and relies on HeyU's `substantial?/2` to hold her back; confirm it counts only axes above a confidence threshold, or a half-known twin gets introduced.
~~**Pool purge (R16)**~~ ✓ DONE 2026-12-02: 33 twins, 107 axis_values, 719 run_twins, 2634 match_results deleted in one transaction (full `pg_dump` first, gitignored `backups/lovemotion_v0-pre-R16-purge-*.sql.gz`). The `twins` FKs are NO ACTION by design — you cannot forget a person while still holding matches about them — so results and pool rows had to go with it. KEPT: `runs` (28, config/matrix snapshots, no twin data), `courier_batches` + `courier_cursor` (idempotency; cursor still at batch-000028 so stale keys are never re-drained), `config`. Replay of those 28 runs was ALREADY silently invalid after the matrix flip, which is why no replay value was lost — and `replay-run` now calls `check-matrix-versions` and refuses outright rather than scoring old runs against today's matrices.
**ATTACHMENT v1 — THE MUTE MID BAND 2026-12-05** (Danny ruled: annotate, don't move scores; attachment only): the bench's two `:unruled` cases (`adam x beth_avoidant` 0.765, `adam_anxious x beth` 0.773) turned out not to be a scoring problem. Those cells were **MUTE** — above the 0.50 low-band threshold and carrying no annotation, so the only code they emitted was the generic `:maintenance/:watch` that a textbook secure×secure pair also emits. HeyU's prose layer writes from codes, so the most common attachment pairing in the pool was being described as routine upkeep. **attachment v1 adds two codes and moves NO score** (verified cell-for-cell against v0): secure×anxious 0.65 → `:reassurance-load`, secure×avoidant 0.60 → `:closeness-asymmetry`, both `:watch`. Severity now tracks the cell score — watch 0.60/0.65, attention 0.45, structural 0.20 — the gradient v0 lacked. **Why not lower the scores:** measured, both cells must fall to ≤0.50 to hold those pairs, against secure×disorganized at 0.45, which would say secure paired with anxious/avoidant/disorganized is all much the same work — erasing the matrix's ordinal structure and running against the literature direction (a secure partner buffers an insecure one). **No HeyU coordination needed:** FINDINGS.md makes unknown codes forward-compatible, so HeyU's prose layer renders generic severity-keyed prose until it learns them — exactly what ships today. Blast radius at 1000 twins: the new codes are the 3rd and 4th most common findings overall (11,423 and 8,812), and 310 of 1,726 introductions had been carrying an unannotated mid-band read. Base golden re-blessed (alpha secure × bravo anxious is the live case; attachment finding `:maintenance 0.65` → `:reassurance-load (:secure :anxious)`, score unmoved at 0.7472222); other three goldens changed only the version stamp. Courier test now pins both matrix versions AND the new finding on the wire — a categorical PAIR as `:detail` where a bare number used to be is the shape change HeyU's decoder must tolerate. Four writes done + fresh-DB verified. **STILL OPEN, deliberately unbundled:** the same mute mid band in `:conflict-style` — `direct-loud x direct-loud` 0.70, `slow-burn x calm-dissect` 0.60, `avoid-explode x calm-dissect` 0.50. One matrix per ordinal decision.
**COVERAGE FLOOR 2026-12-05** (Danny: "raise k so two-axis pairs don't clear"): `:min-shared-axes 3` — a pair sharing fewer than 3 scored axes is **not a match at any score**, the original no-evidence guard (1) raised. **Raising k could not do this, and the attempt is the lesson:** prior shrinkage prices TOTAL EVIDENCE WEIGHT, so a pair agreeing *perfectly* on two light axes outscores cole+dana at every k through 2.0 (measured: 0.828 vs 0.771 at k=1.0, 0.744 vs 0.740 at k=2.0), and the k≥2.5 that finally separates them puts cole+dana at 0.727 — below the bar, so Danny's "good pair" ruling would be reversed. No (k, bar) combination separates them either, since the thin pair is higher at every k. Coverage is a structural question (how much must we KNOW?) and a score cannot carry it, so it is vetoed like a dealbreaker instead of priced. Counts AXES not weight — ordinal, and "known on three of seven" is a sentence about people; a weight floor is the v2 refinement. **Effects:** mixed golden consciously re-blessed 4 matches → 1 (`foxtrot x golf`, 0.777 on 2 axes, had been *clearing the 0.75 bar* — the 12-01 docstring had recorded exactly this as the unrepaired defect and named "a coverage floor" as the fix). Bench 18/18 with a new adversarial `duo_a x duo_b` case (2 axes, perfect, conf 0.95 → floor-rejected) that locks the rule in. At 1000 twins matches fall 242,497 → 83,648: **65% of all matches were 1–2 axis pairs**, and the cohort report now itemizes the floor's cost on its own line (158,849 pairs, 34.4%). CAVEAT worth remembering: the floor is right for a surveyed pool but silences a cold-start one — the real July pool averaged ~2.5 axes/twin, so a 3-axis floor would have matched almost nobody in it. Config written to seed + prod + lab; fresh-DB build verified.
**STALE TEST FOUND 2026-12-05:** `test/courier-roundtrip.lisp` still asserted `score 0.778125` and `conflict-style 0` — pre-12-01 values missed in that re-blessing, so it had been failing since. Not caught by CI because **nothing has been pushed since 2026-07-12** (`origin/main` at `15fbd78`, 15 local commits ahead); CI runs on push, so it simply never ran. Lesson: when re-blessing a golden, grep all of `test/` for the old constants — `test/golden.lisp` is not the only place they live.
**LAB + SYNTHETIC COHORTS 2026-12-05:** the bench answers "did the engine change its mind about anybody?"; cohorts answer "what does it do to a population?". `src/cohort.lisp` generates hundreds of invented twins from 6 archetypes × 4 coverage tiers, **deterministic from a seed alone** (explicit LCG, not CL:RANDOM — a surprising run travels as two numbers). Archetype centers are INVENTED, not measured: enough to ask whether ranking is sane, never evidence about real couples. `lovemotion_lab` (`scripts/create-lab-db.sh`) is a real peer of prod — same schema+seed, same role — so `src/lab.lisp` exercises the whole adapter: append-only writes, as-of read, frozen pool, stored results, **and replay verified bit-for-bit on a 192-twin pool** (previously only ever on 3 fixtures). Guard: everything that writes calls `assert-lab-db`, a name-SUFFIX check (`_lab`), so `prod_labs` is refused too. Measured on this box: 1000 twins = 461k pairs, 2.4s, 174MB; 2000 = 12.4s, 551MB and near the limit. **Findings at 1000 twins:** all finding codes fire (no dead vocabulary — 9 at the time of writing, **11** since attachment v1; now asserted, not observed, by the coverage layer); ~1.8–2.0% of matches clear the 0.75 bar at every size tried (**PRE-COVERAGE-FLOOR — stale; see THE INTERNAL TIMER below. Post-floor it is ~4.2–5.2%, because the floor cut the DENOMINATOR by 65% and barely touched the numerator**); mean score rises monotonically with coverage (1 axis 0.529 → 7 axes 0.589); and the k=1.0 property holds decisively — **103,483 single-axis pairs, max 0.716, ZERO over the bar.** OPEN QUESTION for Danny: 2-shared-axis pairs DO clear it (625 of 55,366, max 0.792) — is "known on 2 of 7, both excellent" enough to introduce two people? NOTE a naming subtlety: `run_twins` freezes the twins READ (pre-gate), while payload `:pool-size` counts post-gate survivors, so the two differ by the ejected count; that is correct, since eligibility is recomputed at replay and never stored.
**SCOREBOARD BROUGHT IN-HOUSE 2026-12-04:** the bench expectations used to exist only on the HeyU box in `mix heyu.matchbench`, so every tuning question meant scp the engine over → run it there → paste results back. No privacy reason for that (the cast is invented people with bench-key ids) — a filing accident. Now `test/bench.lisp`: the cast rebuilt as **readable Lisp** (two baselines, everyone else one field changed) + ordinal expectations over 17 named cases + structural invariants, verified to reproduce HeyU's msgpack cast score-for-score. **17/17 green** incl. cole+dana at 0.771, so Danny's two rulings are confirmed on this box with no round trip. Expectations are VERDICTS not decimals — a knob moving a score 0.01 needs no re-blessing, a knob moving a *person* fails loudly. CI runs it (pure, ~1s). Two cases flagged `:unruled` (assert current behavior, print as open questions, don't fail): `adam x beth_avoidant` 0.765 and `adam_anxious x beth` 0.773 — one mediocre attachment cell carried over the bar by six strong axes; attachment is still literature-seeded v0. HeyU's reveal gate is MIRRORED in `*heyu-reveal-model*` (`:min-score 0.75` + a *model* of `substantial?/2`) — declared, labeled non-authoritative, so that coupling lives in a file instead of Danny's head. `beth_far` turns out to be `beth` byte-for-byte: she tests HeyU's DISTANCE filter, and we have no location axis, so on this side she only proves the boundary holds. `bench-cast.msgpack` + `*bench-cast-labels*` are still used for decoding real courier batches, not for testing.
**SEED/CI FIX 2026-12-04:** the 2026-12-01 matrix flip was applied to the prod DB BY HAND only — `scripts/seed-v0.sql` still seeded `conflict-style-active-version 0` and held no v1 cells, so any fresh DB (CI's throwaway Postgres, or a new deployment) would fail the version tripwire on every run and refuse to match. Seed now carries conflict-style v1 (10 cells, v0 retained) + pointer 1 + the `prior-weight`/`prior` knobs (so k is tunable without an engine deploy, like every other knob); prod got the missing v1 `matrix_cells` rows and the two config rows. Verified by building a throwaway DB exactly as CI does (`psql -U lovemotion -f schema.sql -f seed-v0.sql`) and passing the tripwire. **Lesson for future matrix flips: pointer + cells + seed, or fresh DBs break.**
**SIMULATED HANDOFF 2026-12-05** (Danny asked whether to wire HeyU and
LoveMotion together for testing, or administer the tests here).
**Ruling: administer here; the handoff is a FILE, not a connection.**
The reasoning, so it is never re-derived: the courier was never a
connection either — HeyU writes objects to `twins/v1/` and we poll, we
write `matches/v1/` and they poll — so a file on local disk is the SAME
artifact the bucket would carry, minus the automated copy. Wiring the
two boxes therefore buys no tighter integration; it buys automation of
the copy, which is (a) the part deliberately switched off and (b) the
**best-tested** part already: `lovemotion/transport-test` runs the whole
loop — twin batch in → engine → matches out, byte-identical — through a
local directory on every push, and the real bucket was proven in July's
21-match loop. Risk lives in match *quality*, which is inspected on this
box. Built for it: `harness-run` gained a third pool source
(`:cohort N :seed S` — invented people, no DB, no file, no creds) and
`:emit <path>`, which writes the exact matches/v1 bytes locally;
`deploy/simulate-run.sh <size> <seed> [top]` is those two preset, output
to gitignored `sim/`. **Serializing is not shipping** and the guarantee is
still structural, re-verified after adding the cohort dep: the transitive
system graph of `lovemotion/harness` is `lovemotion`, `/cohort`,
`/courier`, `/db` — `lovemotion/transport` is NOT in it, so the harness
can produce shippable bytes and has nowhere to send them (`courier` is
the CODEC, `transport` is the NETWORK; keep that distinction). Emitted
payloads carry `run-id "harness-<universal-time>"`, not a UUID, so a
simulation is self-identifying and cannot be confused with a production
run — if HeyU ever renders one, a strict UUID validator there will reject
it, and that rejection is the safety property working. Verified both
directions: a 60-twin cohort and HeyU's real `bench-cast.msgpack` each
produced a decodable payload with both matrix versions stamped, **zero
per-axis scores on the wire**, and no finding-less match. Deliberately
NOT done: a shared test lane in the bucket (`twins/test/`, `matches/test/`
against `lovemotion_lab`). That is the only thing a wire-up would add and
it stays unbuilt unless Danny asks — it needs the timer or a shipper, and
the whole point is that nothing can ship.
**INVARIANT LAYERS 2026-12-05** (Danny asked how to build the test suite
for matching; advice given, then layers 1 and 2 built). The framing worth
keeping: **sort test layers by what an intentional change COSTS.** Goldens
bill you on every change (4 payloads, re-blessed ~4x in two months, and one
stale constant sat unnoticed in `test/courier-roundtrip.lisp`); the bench
bills you only when a ruling changes. Properties and coverage bill you
**never** — so they were the missing layers, and they are free from here on.
Also worth remembering: every real discovery to date (1-axis top 10, 65%
thin pairs, the mute mid band, "k cannot do it") came from an INSTRUMENT a
human read, not from an assertion. Nothing tripped. These two layers make a
machine look.

`test/properties.lisp` — 14 **metamorphic** properties over cohort seeds
1–5 (120 twins each): the engine compared against ITSELF under a controlled
mutation, so no invented couple ever has to be adjudicated and no ruling can
make them stale. Symmetry; determinism; score strictly inside (0,1);
**confidence moves the composite toward that axis's own score**
(d(composite)/dw_j = (s_j − composite)/(W+k) — the strongest statement about
what confidence MEANS here, true at every k); adding perfect agreement never
hurts; confidence 0 ≡ absence; **veto is absolute** (perfect agreement on all
seven axes does not un-veto); **coverage floor is absolute** (no score buys
past it); gate ejects only `:ineligible`; pair ordering; sort order; findings
well-formed; **payload key-set conformance** (the air gap's cheapest guard —
the courier encodes whatever the plist holds, so a stray debug key would
cross silently). 14/14, ~1s.

`test/coverage.lisp` — four questions, over a 800-twin cohort PLUS all four
fixture sets (both needed: the cohort generates no sexual axes by design, so
the dealbreakers fixture is the only place that veto fires — it fires once).
Results: **matrix cells reached 20/20, finding codes fired 11/11, codes
declared in FINDINGS.md 11, reject branches exercised 7/7.** The
**mute-cell audit** is the point: a cell scoring ≥ `:low-band-threshold`
with no finding code tells HeyU nothing but generic `:maintenance`, which
IS the bug fixed on 12-05. Such a cell now fails unless it is on
`*mute-by-design*` (calm-dissect², secure² — "nothing to say") or
`*mute-open-ruling*` (the three conflict-style cells), and the latter print
as open questions every run rather than failing — same convention as the
bench's `:unruled` cases. So the three open conflict cells now nag on every
run until ruled on.

**Both layers were MUTATION-TESTED, which is the only reason to trust a
green suite.** Five deliberate engine breaks in a throwaway copy: dropped
`abs` in scalar scoring → caught by symmetry; off-by-one in the floor →
caught; `(> score 0.75)` buying past the floor → caught; a stray `:debug`
payload key → caught; **deleting the `:reassurance-load` annotation →
caught by the mute audit with the exact 12-05 complaint**; renaming a code
so FINDINGS.md no longer documents it → caught. One mutation SURVIVED and
should not be "fixed": `(> score 0.90)` past the floor is an **equivalent
mutant** — at k=1.0 a two-axis pair maxes out at 0.8333 (two unit-weight
axes agreeing perfectly), so 0.90 is unreachable and nothing could catch
it. That ceiling is also why the floor was needed: 0.8333 clears the 0.75
bar comfortably.

NOT built from that advice, deliberately: layer 3 (population assertions —
promote the cohort report's prose to tripwires: monotonic mean score vs
coverage, zero single-axis pairs over the bar, bar-clear rate in a band)
and the **`cohort-diff` instrument** (config A vs config B over one cohort,
reporting who moved) — which is the one I'd want most, since every ruling
this week assembled it by hand. Also advised: stop adding goldens; four is
already more maintenance than their detection value, and their real worth
turned out to be documentation.
**COHORT-DIFF 2026-12-05** (the instrument every ruling this week
assembled by hand). `src/cohort-diff.lisp` + `deploy/cohort-diff.sh`: one
cohort through TWO engine configurations, reporting who moved. **Not a
test** — nothing passes, nothing fails, nothing is re-blessed; the output
is for arguing with. **Read the "the bar" section first:** mean scores
drifting is interesting, but a pair crossing 0.74 → 0.76 is an
introduction the change CREATES, and that is the product. Sections: pool,
pair-fate table with deltas, matched-set gained/lost/moved, the bar
(crossed up / crossed down / newly matched above / no longer matched),
biggest movers, finding-code deltas with codes that start or stop firing,
pairs whose code SET changed, and twins whose match count changed.
**Matrices as well as config knobs:** `matrix-for` reads the matrix
defparameters at call time, so an arm rebinds them with `progv` — "what
would conflict v2 do?" is answerable BEFORE any of the four writes a real
flip needs. (In such a run `*matrix-versions*` still stamps the live
version, a harmless lie since nothing here builds a payload for anybody —
do not copy the trick into shipping code.) Named scenarios so the common
questions are one word: `baseline k-0 k-2 k-2.5 floor-1 floor-2 floor-4
low-band-0.6 conflict-v0 attachment-v0`. Measured: 1000 twins, two arms,
**2.4s and 114MB peak** — fine on this box.
**VALIDATED against the hand-measured history, which is why it can be
trusted:** `floor-1` at 1000/seed 1 reproduces 12-05's figures exactly —
83,648 matched at floor 3, 242,497 at floor 1, 158,849 below floor, and
**625** pairs newly over the bar (the recorded "625 of 55,366"). Its own
pair walk therefore agrees with `run-matching` to the integer.
`attachment-v0` confirms the 12-05 ruling mechanically: **0 pairs moved,
matched set identical, 2,950 pairs told something different** — the
report prints ANNOTATION-ONLY only when scores AND the matched set are
unchanged, which the floor scenario is not (it moves no score while
gaining 158,849 matches). `conflict-v0` shows the 12-01 flip created 15
introductions at 600 twins. `k-2` prevents 1,144 of 1,295 introductions
(88%) while leaving every finding code untouched — shrinkage moves the
composite, not per-axis scores.
**THE FINDINGS CAP WAS SILENTLY DROPPING FINDINGS — fixed 2026-12-06.**
`generate-findings` computed its cap as
`(min :max-findings (length merged))` where `merged` had just been passed
to `CL:SORT`. **Sort is destructive on lists**: afterward `merged` points
at wherever its own first cons landed, not the head, so `(length merged)`
under-reports and the `subseq` dropped findings `:max-findings` would have
allowed. Measured: a pair with 4 annotated axes shipping 3, and one
shipping **2 of 4**. Fix is to bind the sorted list and measure that.
**Wrong since the v0 pivot (23ac63b), so it was live for the 21 matches
HeyU ingested 2026-07-12.**
**Why nothing caught it for five months, which is the lesson:** the damage
stayed inside the contract. The count never fell below 1, so every match
still shipped a non-blank schedule and the bench invariant
(`:min-findings <= n <= :max-findings`) was satisfied; it was
deterministic, so all four goldens were stable and *reproducibly wrong*;
and the goldens' fixtures are 2–4 twins that never produce enough
findings for the cap to bind, so they **could not** have caught it at any
point. It took `cohort-diff` reporting a `low-band` delta on an
**annotation-only** matrix change — arithmetically impossible, since
`low-band-findings` cannot see a matrix — to surface it. An instrument
found what five assertion layers could not, which is the same pattern as
every other real discovery here.
Regression guard added: `prop-findings-count-is-exactly-the-cap` asserts
`shipped = min(:max-findings, distinct annotated axes)`, since after
dedupe every annotated axis contributes exactly one. Verified to fail on
the reverted fix. Properties now 15. Population effect of the fix at 1000
twins: +653 findings restored over 83,648 matches (~0.3%), concentrated
entirely on the most-annotated pairs — it was dropping findings *exactly
where there was most to say*.
**CORRECTION to the 12-05 entry below:** the "attachment v1 pushed 9
`:asymmetric-pairing` annotations off the wire" figure was measured on
the buggy engine and is not trustworthy, and the `low-band +32` in that
same run was the impossible delta that led here. The *mechanism* stands —
under a hard cap, adding an annotation displaces others at equal severity,
and the sort cuts the highest-scoring axis. Clean figure on the fixed
engine at 1000 twins: attachment v1 displaces **76** of 8,696
`:asymmetric-pairing` annotations (0.9%), and `low-band` moves **+0** as
it must.
**CONFLICT-STYLE v2 — THE MUTE MID BAND CLOSED 2026-12-06** (Danny ruled
all three cells as proposed). The other half of the 12-05 attachment
ruling, deliberately unbundled then — one matrix per ordinal decision.
EVERY SCORE IDENTICAL TO v1:

  direct-loud   x direct-loud  0.70 -> `:no-de-escalator`  :watch
  slow-burn     x calm-dissect 0.60 -> `:surfacing-load`    :attention
  avoid-explode x calm-dissect 0.50 -> `:repair-mismatch`   :attention

Severity tracks the cell score, the gradient attachment v1 set: `:watch`
at 0.70–0.80, `:attention` at 0.50–0.60, `:structural` at 0.15.
`:no-de-escalator` is `:watch` because 0.70 is genuinely good — two loud
processors let nothing accumulate — and all that wants saying is that
neither is the brake. The two `:attention` cells are real friction
patterns, and the distinction is useful: one pair cannot START repair
(nothing surfaces until late), the other cannot FINISH it (no shared way
to close an incident).
**Measured with cohort-diff BEFORE the ruling** (1000 twins, seed 1), so
Danny ruled with the blast radius in hand rather than after: ANNOTATION-
ONLY — no pair moved, matched set identical, nobody introduced who was
not already. 18,969 of 83,648 matches (22.7%) told something different;
`:maintenance` falls 11,957; new codes fire `:surfacing-load` 10,083,
`:repair-mismatch` 5,971, `:no-de-escalator` 2,915. Measured cost: the
`:max-findings` cap displaces 93 attachment annotations
(`:reassurance-load` −34, `:closeness-asymmetry` −59). Paid knowingly.
**BOTH LIVE MATRICES ARE NOW ANNOTATION-COMPLETE.** No cell scores at or
above `:low-band-threshold` while saying nothing, bar the two top cells
that genuinely have nothing to say (calm-dissect², secure²).
`test/coverage.lisp`'s `*mute-open-ruling*` list is now EMPTY and
asserts this every run, so a future version cannot quietly reintroduce a
mute cell.
**Four writes done + verified** (engine defparameter + DB pointer + DB
cells + seed), prod and lab both, and verified the way the 12-04 lesson
demands: `scripts/create-lab-db.sh --reset` rebuilt the lab from
`schema.sql` + `seed-v0.sql` ALONE — pointer 2, v0/v1/v2 all retained,
v2 carrying 6 annotated cells — then the full adapter path ran a
146-twin pool with **replay bit-for-bit identical**. All four goldens
consciously re-blessed: three were version-stamp only, and the MIXED one
carried the single real payload change, since delta x echo turns out to
be slow-burn x calm-dissect — `:maintenance 0.6 :watch` →
`:surfacing-load (:slow-burn :calm-dissect) :attention`. Also updated
`test/courier-roundtrip.lisp` (it pins the version on the wire) and
grepped all of `test/` for stale constants, per the 12-05 lesson.
Coverage layer now: **14/14 codes fired, 14 declared in FINDINGS.md, 0
open rulings, 2 mute-by-design.** FINDINGS.md carries all three codes
plus the forward-compat caveat rows for Scout.
**THE STANDING CAST 2026-12-06** (Danny: "I want to turn matching back on.
I would like to spin up say 24 test/fake users that we can use to simulate
and test our hypotheses"). **Record the reframing, because it corrects this
file:** what made him suspend matching was being nagged to bring in REAL
users and to send matches to test users he does not have. His argument is
sequencing, not hesitancy — human testers need compensation, nobody tests
for free, and the order is solid beta → invite people → then testers have
real people to interact with and the app is not riddled with bugs, because
"people have a LOW TOLLERENCE for software bugs." So: **invented people are
the test population, permanently, and that is not a workaround.** Do not
read "turn matching back on" as a step toward launch; he said in the same
breath "Keep everything internal."

`src/cast.lisp` + `deploy/cast-run.sh`: 24 named people in four tiers
(core 13, gate 2, partial 5, thin 4). Fills the gap between the bench
(19 probes, named for what they TEST) and cohorts (hundreds of anonymous
twins, good for statistics, impossible to have an opinion about): a
population small enough to argue about by name. Pure — transitive closure
verified as `lovemotion` + `lovemotion/cast` and nothing else, so it has
no transport, no DB, no network, and **no capability to notify anybody**.
Sexual axes deliberately absent (same precedent as `cohort.lisp`).
**Deliberately NOT in CI**: it is an instrument, not a gate, and putting it
there would add a fifth re-blessing bill — the trap the properties/coverage
layers exist to avoid. Non-zero exit on a surprise is a prompt to argue.

**18 hypotheses, 18 held** — but two were wrong when written, and the
corrections are the value:
- `Ines x Greta -> :repair-mismatch` was unreachable: Ines drinks socially,
  Greta's boundary is `:none-acceptable`, so the pair is **vetoed at stage 2
  and never scored**. To test a matrix CELL you need a pair that survives
  the dealbreakers. Re-aimed at `Marcus x Jonah`.
- `Ines` veto count guessed at 6; measured 8. Numbers in that file are
  measured, not predicted — the claim is the sentence, not the integer.

**What the cast says about the engine** (23 in pool, 1 ejected, 253 pairs):
137 matched, 28 vetoed, 77 below the coverage floor, 11 share no axis.
**Only 4 pairs clear the 0.75 bar.** First written here as "1.6%, the same
band as the cohort's 1.8-2.0%" and **that was the denominator mistake this
very session warns about, made one entry earlier**: 1.6% is 4/253 *pairs*,
while the cohort figure is a share of *matches*, and the cohort figure was
itself pre-floor. Measured consistently: **4 of 137 matches = 2.9%**,
against the cohort's post-floor 4.2-5.2%. Same order, cast somewhat lower
on a 137-match sample — still mild corroboration the bar is roughly right,
but a weaker claim than the tidy one. **Always restate a rate with its
denominator attached.** All 14 finding
codes fire. **The most consequential single field in the cast is Greta's
`:none-acceptable` substance boundary: it vetoes her against 12 of 23 —
over half the pool, and no score anywhere can touch it.** Worth keeping in
mind when weighing axes: a dealbreaker outranks all seven of them.
**`Cleo x Tomas` 0.753 is the no-gating-on-noise rule paying out in a
name:** she is `:unassessed` (work-ethic 0.20 at confidence 0.40) yet well
covered on 7 axes, so she is correctly matchable and correctly revealed.
**GAP, stated rather than silently filled:** the cast has nobody who is
weakly known THROUGHOUT, which is the twin the 12-02 `substantial?/2`
caveat is actually about. Adding one would need a 25th person, so it is
noted here instead of invented unasked.

**THE INTERNAL TIMER 2026-12-06** (Danny: "Can we turn the timer/scheduler
back on or do we need more house cleaning" → "yes build the internal
timer"). **The answer that matters: the courier timer is the SHIPPING path,
not the matching path, and no amount of house cleaning makes it the latter.**
`lovemotion-batch.timer` does nothing at all unless HeyU writes to
`twins/v1/`, and the moment they do it matches against the production DB and
ships to `matches/v1/` unattended. There is no setting of it that means
"matching runs, internally." Re-arming it today would also be *inert for the
wrong reason* — inert because HeyU is off, the 30-day lifecycle emptied the
bucket, and nobody holding the shared (still-unrotated) key writes an
object. That is the weak guarantee the disable exists to replace.

So the matching path got its own timer. **`lovemotion-watch.timer` is
enabled and running, 04:30 UTC daily** (`deploy/lovemotion-watch.{service,
timer}`, installed; `deploy/watch-run.sh`; reports to gitignored `watch/`,
60 nights kept, one line per night in `watch/log`). Measured under systemd:
**2.3s wall, 120 MB peak** against a `MemoryMax=800M` cap, `Nice=10` — it
shares the box politely. Sources **no** environment file at all: no DB
password, no Spaces key, nothing. Closure verified as `lovemotion`,
`/cohort`, `/cast`, `/watch` — **no transport, no db, no batch**, so it
cannot ship and cannot notify anybody. `lovemotion-batch.timer` confirmed
still `disabled`/`inactive` after the install.

**WHY A FRESH SEED EVERY NIGHT, which is the design idea worth keeping:**
the engine is a deterministic pure function and the cast is fixed, so
re-running identical inputs nightly would produce identical bytes forever —
a cron job proving the disk still spins. Instead the cohort seed is derived
from the DATE, so each night matches a thousand people who have never
existed. That makes the timer an **explorer of the input space**, not a
regression canary: over a month it is thirty independent attempts to
falsify the population claims. A surprising night travels as one integer
(`LM_WATCH_SEED=<n>` reproduces it exactly), which is the payoff for
cohort.lisp using an explicit LCG instead of CL:RANDOM.

This is **test layer 3**, advised 2026-12-05 and left unbuilt: the cohort
report's PROSE promoted to tripwires. Six checks: no single-axis pair
reaches the bar (the k=1.0 property); better-covered pairs outscore thin
ones; no match below the coverage floor; every match ships 1–4 findings;
bar-clear rate in a band; no dead finding vocabulary. **NOT in CI on
purpose** — CI must be fast and never flaky, and an explorer over fresh
random populations is neither. A surprise writes a report to argue with.

**MUTATION-TESTED, the only reason to trust it** (6 mutations, 6 caught,
control clean): floor→1, k=0, k=4, low-band→0.95 all caught. One
SURVIVED and the fix is the lesson: `:max-findings 40` went undetected
because the check compared each match against the *live config's own* cap —
**self-referential, so raising the knob raises the bound**. That matters
here specifically because `config` is a live DB table (`:prior-weight` and
`:prior` already live in it), so a knob can move in production with no
engine deploy. Now pinned to the **FINDINGS.md wire contract (1–4)**
instead of the config, and the mutation is caught.

**TWO OF THE SIX CHECKS WERE MIS-SPECIFIED WHEN WRITTEN, and the
corrections are worth more than the checks:**
1. *Monotonicity.* Written as strict adjacent-bucket monotonicity; failed
   on 2 of 3 seeds at 1000 twins. The 12-05 prose it came from ("1 axis
   0.529 → 7 axes 0.589") is an **endpoint** claim over the full 1–7 range,
   measured **before the coverage floor existed**. With the floor only
   buckets 3–7 survive — the narrow top of that range, where adjacent means
   differ by 0.001–0.002, i.e. noise. Now asserts the TREND across the
   surviving range. Margins measured: 0.0154 / 0.0150 / 0.0211.
2. *Bar-clear rate.* Calibrated against **a stale number**. Measured on one
   cohort (1000, seed 1) at two floors: floor 1 → **242,497** matched,
   **4,181** over bar (**1.72%**); floor 3 → **83,648** matched, **3,556**
   over bar (**4.25%**). The numerator barely moved; the denominator fell
   65%. And **4,181 − 3,556 = 625**, exactly the recorded "625 of 55,366"
   two-axis pairs the floor removed — independent arithmetic confirming the
   two are the same measurement. So the long-standing "~1.8–2.0%" is a
   **pre-floor** statistic; post-floor is ~4.2–5.2%. Fixed in place above.
**Generalizable: a figure recorded before a structural change may still be
arithmetically true and completely misleading. Check which denominator it
was measured over.**

6/6 across seeds 1, 42, 777 and 20261206.

**THE TEST LANE IS LIVE 2026-12-06** (Danny: "can we resume the matching
and the sending from heyu to lovemotion and back to heyu; I know we use
buckets so it's not really sending and recieving but a shared drop
location with timers that wake up to process data" — his description is
exact, and it is the framing that made the answer easy). **Chosen: the
test lane, invented people.** This is the thing he asked HeyU for weeks
ago ("send us (test) data in our preferred handshake format in the bucket
location, then on our scheduled times we could process and put back the
data") and that CLAUDE.md had recorded as "deliberately NOT built ...
unless Danny asks". He asked, twice.

Built: `LM_COURIER_LANE` (one knob, both prefixes derived, allowlisted),
`assert-lane` (lane x database cross-check), `LM_COURIER_SHIP` (the
12-05 kill-switch, default OFF), `/etc/lovemotion/batch-test.env`,
`deploy/lovemotion-batch-test.{service,timer}` (*/15min, the July
integration cadence), `deploy/courier-batch-test-run.sh`, and
`deploy/test-lane-seed.sh` — which publishes invented cohort twins to
`twins/test/`, standing in for HeyU's shipper so the lane can be
exercised before their side is wired. It is the ONE tool in the
clean-room family that writes to the bucket, which is why it is named for
the lane and refuses any other.

**Verified end to end on the real bucket:** 40 invented twins to
`twins/test/` → drained → matched in `lovemotion_lab` (40 twins, 255
axis values, 1 run, 95 match_results) → shipped
`matches/test/...msgpack`, 21,829 bytes, read back and decoded: contract
1, real UUID run-id, both matrix versions stamped (conflict 2, attachment
1), pool-size 39, 95 matches, **zero finding-less, zero over-cap, zero
per-axis scores on the wire** (only `twin-a twin-b score findings`).
`twins/v1/` and `matches/v1/` both **0 objects** afterwards, and the
production DB still 0 twins with its cursor unmoved at batch-000028. The
bucket lifecycle rule is `:prefix ""`, so test objects expire at 30 days
like everything else.

**AND THE LANE FOUND A REAL WIRE BUG ON ITS FIRST RUN — the most
valuable thing here.** `twin->wire` and four sibling fields built their
arrays with a bare `mapcar`/`loop collect`. In Lisp the empty list IS
nil, and cl-messagepack writes nil as msgpack **nil (0xc0)**, not as an
empty array (**0x90**) — so any array-valued field silently changed TYPE
on the wire whenever it happened to be empty. Two live instances,
measured:
- **a payload with ZERO matches shipped `matches: nil`.** That is the
  production wire HeyU reads. It never fired because every real run had
  matches — but the coverage floor makes a zero-match run the EXPECTED
  outcome on a cold-start pool (the July pool averaged ~2.5 axes/twin
  against a 3-axis floor), so it was waiting for any resumption.
- **a twin with no axis values shipped `axis-values: nil`**, which broke
  our OWN decoder. That is how it surfaced.

**Why five months of tests missed it, which is the lesson:** every
golden fixture twin has axes and every golden payload has matches, so no
golden *could* have caught it; the cohort generator deliberately includes
a zero-coverage tier, but cohort twins had never gone through the
**twin-batch** codec before — the harness's `:emit` writes the matches
payload, not twin batches. The test lane was the first thing to push
invented people through the inbound encoder. **A round trip with
different INPUT SHAPES found what more assertions over the same shapes
could not.** Same pattern as every other real discovery here.

Fixed both directions: one `wire-array` helper on every array field
(byte-identical for non-empty — verified `93 01 02 03` either way, and
all four goldens plus `courier-roundtrip` pass unchanged), and the
decoder now accepts nil as the empty array, because whether Elixir's
encoder writes `[]` as 0x90 or nil is that encoder's business. Still
strict about everything else: missing, or wrong-type, is still an error —
the distinction is **empty-vs-absent** and only the former is forgiven.
Regression guard in `test/courier-roundtrip.lisp`, **mutation-tested
both ways** (reverting the encoder → caught; reverting the decoder's
leniency → caught, via a hand-built wire map, because once the encoder is
fixed our own round trip can no longer produce the shape). COURIER.md
carries the rule as a contract point for Scout's side to check too.

6. v2 pile (do NOT build now): hysteresis re-admit, Life Force composite, directional curiosity, `:cross` axis, axis-pair findings, pool sharding at scale (block pairs by dealbreaker compatibility before scoring; index is adapter-layer, a pure function of append-only axis_values, invalidated per twin at drain time, and provably equivalent to recomputation — CI asserts cold-cache run ≡ warm-cache run byte-for-byte. ANN prefilter stays a last resort behind all of that)

## Working Style
Danny approves at the ordinal/architectural level; decimals live in config + literature. Propose concrete strawmen for veto, not open questions. Terse colloquial messages are normal. Leave state written down so no session re-derives.
