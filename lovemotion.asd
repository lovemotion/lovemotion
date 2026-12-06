;;;; lovemotion.asd
;;;;
;;;; The :lovemotion system is the pure engine — no dependencies, no I/O.
;;;; Adapters (Postgres, courier) are separate systems layered on top so
;;;; the core stays loadable and testable anywhere SBCL runs.

(defsystem "lovemotion"
  :description "LoveMotion v0 — pure in-memory matching engine: twin-set -> match payload."
  :author "Danny Simon"
  :license "Apache-2.0"
  :version "0.1.0"
  :serial t
  :components ((:module "src"
                :serial t
                :components ((:file "package")
                             (:file "engine")
                             (:file "fixtures"))))
  :in-order-to ((test-op (test-op "lovemotion/test"))))

(defsystem "lovemotion/test"
  :description "Golden test: one equal over one blessed payload."
  :depends-on ("lovemotion")
  :components ((:module "test"
                :components ((:file "golden"))))
  :perform (test-op (o c)
             (unless (symbol-call :lovemotion-test :golden-test)
               (error "GOLDEN-TEST-FAILED — engine payload no longer matches the blessed payload in test/golden.lisp"))))

(defsystem "lovemotion/cohort"
  :description "Synthetic cohorts for the clean room: hundreds of invented twins, deterministic from a seed, a population report, and cohort-diff — one cohort through two engine configurations, reporting who moved. Pure — no DB, no transport, nothing it could ship."
  :depends-on ("lovemotion")
  :components ((:module "src"
                :components ((:file "cohort")
                             (:file "cohort-diff" :depends-on ("cohort"))))))

(defsystem "lovemotion/lab"
  :description "Synthetic cohorts through the real Postgres path, into a guarded lab database only. No transport dependency — nothing here can ship."
  :depends-on ("lovemotion/db" "lovemotion/cohort")
  :components ((:module "src"
                :components ((:file "lab")))))

(defsystem "lovemotion/bench"
  :description "The clean-room scoreboard: the engine over nineteen invented people, ordinal expectations over named cases. Pure — no DB, no network, no credentials, and nothing it could ship. This is how matching gets tested."
  :depends-on ("lovemotion")
  :components ((:module "test"
                :components ((:file "bench"))))
  :perform (test-op (o c)
             (unless (symbol-call :lovemotion.bench :bench-test)
               (error "BENCH-FAILED — the engine changed its mind about somebody; see the named cases above"))))

(defsystem "lovemotion/cast"
  :description "The standing cast: 24 invented people, named and coherent enough to form hypotheses about, with a roster that teaches the twin data model. Pure — no DB, no network, no transport, and not test users: nobody is recruited, compensated or invited."
  :depends-on ("lovemotion")
  :components ((:module "src"
                :components ((:file "cast")))))

(defsystem "lovemotion/watch"
  :description "The internal nightly run: the standing cast plus a FRESH cohort each night (seed derived from the date), checked against population assertions — test layer 3. Pure — no DB, no network, no transport, no way to notify anybody. This is the matching path; lovemotion/batch is the shipping path."
  :depends-on ("lovemotion" "lovemotion/cohort" "lovemotion/cast")
  :components ((:module "src"
                :components ((:file "watch")))))

(defsystem "lovemotion/invariants"
  :description "The layers that never need re-blessing: metamorphic properties (the engine compared against itself under a controlled mutation) and coverage assertions (every active matrix cell, every finding code, every reject branch). Pure — cohort twins only, no DB, no network, no transport."
  :depends-on ("lovemotion" "lovemotion/cohort")
  :components ((:module "test"
                :components ((:file "properties")
                             (:file "coverage"))))
  :perform (test-op (o c)
             (unless (and (symbol-call :lovemotion-properties :properties-test)
                          (symbol-call :lovemotion-coverage :coverage-test))
               (error "INVARIANTS-FAILED — a property or coverage check broke. Unlike a golden, these never need re-blessing: a failure here is a bug, not a ruling."))))

(defsystem "lovemotion/courier"
  :description "Payload serialization for the Spaces courier (MessagePack). Transport deliberately not here yet."
  :depends-on ("lovemotion" "cl-messagepack")
  :components ((:module "src"
                :components ((:file "courier"))))
  :in-order-to ((test-op (test-op "lovemotion/courier-test"))))

(defsystem "lovemotion/courier-test"
  :description "Golden payload through MessagePack and back, field-by-field."
  :depends-on ("lovemotion/courier")
  :components ((:module "test"
                :components ((:file "courier-roundtrip"))))
  :perform (test-op (o c)
             (unless (symbol-call :lovemotion.courier-test :courier-roundtrip-test)
               (error "COURIER-ROUNDTRIP-TEST failed"))))

(defsystem "lovemotion/db"
  :description "Postgres adapter: fetch/persist seams around the pure engine."
  :depends-on ("lovemotion" "postmodern" "jonathan")
  :components ((:module "src"
                :components ((:file "db")))))

(defsystem "lovemotion/db-test"
  :description "Round-trip integration test — needs a live lovemotion_v0 database (scripts/schema.sql + seed-v0.sql applied). Not part of plain test-op; run explicitly."
  :depends-on ("lovemotion/db" "lovemotion/test")
  :components ((:module "test"
                :components ((:file "db-roundtrip"))))
  :perform (test-op (o c)
             (unless (symbol-call :lovemotion.db-test :db-roundtrip-test)
               (error "DB-ROUNDTRIP-TEST failed"))))

(defsystem "lovemotion/transport"
  :description "Courier transport (COURIER.md): local directory + DO Spaces (zs3) behind one protocol."
  :depends-on ("lovemotion/courier" "zs3" "ironclad" "uiop")
  :components ((:module "src"
                :serial t
                :components ((:file "zs3-shim")
                             (:file "transport"))))
  :in-order-to ((test-op (test-op "lovemotion/transport-test"))))

(defsystem "lovemotion/batch"
  :description "Off-hours courier entrypoint: drain twins/v1 into Postgres, run matching, ship matches/v1 (COURIER.md consumer loop)."
  :depends-on ("lovemotion/db" "lovemotion/transport")
  :components ((:module "src"
                :components ((:file "batch"))))
  :in-order-to ((test-op (test-op "lovemotion/batch-test"))))

(defsystem "lovemotion/lane-test"
  :description "The courier lane guards: one lane knob, allowlisted; crossed lane/database combinations refused; the ship kill-switch off by default. Pure — no network, no database, no credentials, so it is safe in CI and safe on the production droplet."
  :depends-on ("lovemotion/batch" "sb-posix")
  :components ((:module "test"
                :components ((:file "lane"))))
  :perform (test-op (o c)
             (unless (symbol-call :lovemotion.lane-test :lane-test)
               (error "LANE-TEST FAILED — a crossed lane or the ship kill-switch is not being refused. Do not run the courier until this passes."))))

(defsystem "lovemotion/batch-test"
  :description "Courier entrypoint against a live DB through the local transport — DESTRUCTIVE truncate (incl. courier state); run explicitly."
  :depends-on ("lovemotion/batch" "lovemotion/test")
  :components ((:module "test"
                :components ((:file "batch-roundtrip"))))
  :perform (test-op (o c)
             (unless (symbol-call :lovemotion.batch-test :batch-roundtrip-test)
               (error "BATCH-ROUNDTRIP-TEST failed"))))

(defsystem "lovemotion/harness"
  :description "The clean room: run the engine over a pool (read-only DB, a twins/v1 batch file, or a synthetic cohort), print an inspection report, and optionally write the matches/v1 payload to a LOCAL file. Depends on lovemotion/courier (the codec) and NOT lovemotion/transport (the network): it can produce shippable bytes and has nowhere to send them."
  :depends-on ("lovemotion/db" "lovemotion/courier" "lovemotion/cohort")
  :components ((:module "src"
                :components ((:file "harness")))))

(defsystem "lovemotion/transport-test"
  :description "Full courier loop through the local transport: twin batch in -> engine -> golden -> matches out. Plus pure key-logic checks."
  :depends-on ("lovemotion/transport" "lovemotion/test")
  :components ((:module "test"
                :components ((:file "transport-roundtrip"))))
  :perform (test-op (o c)
             (unless (symbol-call :lovemotion.transport-test :transport-roundtrip-test)
               (error "TRANSPORT-ROUNDTRIP-TEST failed"))))
