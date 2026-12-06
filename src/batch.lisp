;;;; batch.lisp — the off-hours courier entrypoint (action #4, last piece).
;;;;
;;;; Wires the transport (COURIER.md) to the DB adapter: drain inbound
;;;; twin batches into Postgres, run matching, ship the payload. This is
;;;; the consumer half of the cursor handshake; the cursor lives in the
;;;; courier_cursor table, idempotency in courier_batches. Domain code
;;;; (src/engine.lisp) still knows nothing about any of it.
;;;;
;;;; Failure posture, consistent with the rest of the system:
;;;;   * A decode failure stops the drain with the cursor still pointing
;;;;     before the bad key — a poison batch blocks the queue loudly
;;;;     rather than being skipped silently.
;;;;   * Each batch persists in its own transaction, cursor advance
;;;;     included, so a crash never leaves a half-loaded batch or a
;;;;     cursor ahead of its data.
;;;;   * A batch-id already in courier_batches is a no-op (re-uploaded
;;;;     or double-listed object); the cursor still advances past it.
;;;;   * Two DIFFERENT batches carrying the same (twin, axis, observed-at)
;;;;     are absorbed: the re-assertion is a no-op (first write wins).
;;;;     Snapshot-style producers overlap batches routinely — run 1 proved
;;;;     it (2026-07-12) — so a harmless re-send must never poison the
;;;;     queue overnight. Deltas are the documented preference; re-sends
;;;;     are tolerated. The loud-abort posture stays for decode failures.

(defpackage :lovemotion.batch
  (:use :cl)
  (:export #:drain-twin-batches
           #:courier-batch-run
           #:courier-batch-run/retry
           #:assert-lane
           #:ship-enabled-p))

(in-package :lovemotion.batch)

(defun universal->pg (universal-time)
  "Universal-time -> a timestamptz literal Postgres can cast, UTC."
  (multiple-value-bind (sec min hour day month year)
      (decode-universal-time universal-time 0)
    (format nil "~4,'0d-~2,'0d-~2,'0d ~2,'0d:~2,'0d:~2,'0d+00"
            year month day hour min sec)))

;;; ---------------------------------------------------------------------
;;; Cursor + idempotency ledger (call inside with-db)
;;; ---------------------------------------------------------------------

(defun twin-cursor ()
  "Last twins/v1/ key processed, or NIL if none yet (first run, or the
row doesn't exist yet)."
  (let ((row (first (postmodern:query
                     "SELECT last_key FROM courier_cursor WHERE prefix = $1"
                     (lovemotion.transport:twins-prefix)))))
    (when (and row (not (eq (first row) :null)))
      (first row))))

(defun advance-twin-cursor (key)
  (postmodern:query
   "INSERT INTO courier_cursor (prefix, last_key) VALUES ($1, $2)
    ON CONFLICT (prefix) DO UPDATE
      SET last_key = EXCLUDED.last_key, updated_at = now()"
   (lovemotion.transport:twins-prefix) key :none))

(defun batch-processed-p (batch-id)
  (postmodern:query
   "SELECT 1 FROM courier_batches WHERE batch_id = $1" batch-id))

(defun record-batch (batch key)
  (postmodern:query
   "INSERT INTO courier_batches (batch_id, object_key, generated_at)
    VALUES ($1, $2, $3::timestamptz)"
   (getf batch :batch-id) key
   (universal->pg (getf batch :generated-at)) :none))

;;; ---------------------------------------------------------------------
;;; Ingest — one decoded batch through the DB seams
;;; ---------------------------------------------------------------------

(defun persist-batch (batch)
  (dolist (twin (getf batch :twins))
    (lovemotion.db:store-twin (lovemotion:twin-id twin))
    (loop for av being the hash-values
            of (lovemotion:twin-axis-values twin)
          using (hash-key axis-id)
          do (lovemotion.db:record-axis-value
              (lovemotion:twin-id twin) axis-id
              (lovemotion:axis-value-value av)
              :confidence (lovemotion:axis-value-confidence av)
              :provenance (lovemotion:axis-value-provenance av)
              :observed-at (universal->pg
                            (lovemotion:axis-value-observed-at av))))))

;;; ---------------------------------------------------------------------
;;; The drain and the entrypoint
;;; ---------------------------------------------------------------------

(defun drain-twin-batches (transport)
  "Consumer half of COURIER.md: list keys strictly after the cursor,
oldest first; fetch, decode, persist, advance — one transaction per
batch. Returns the keys processed this call (including any skipped as
already-seen batch-ids; they still moved the cursor)."
  (lovemotion.db:with-db
    (let ((keys (lovemotion.transport:new-twin-batch-keys
                 transport (twin-cursor))))
      (dolist (key keys keys)
        (let ((batch (lovemotion.transport:fetch-twin-batch transport key)))
          (postmodern:with-transaction (batch-tx)
            (declare (ignorable batch-tx))
            (unless (batch-processed-p (getf batch :batch-id))
              (persist-batch batch)
              (record-batch batch key))
            (advance-twin-cursor key)))))))

;;; ---------------------------------------------------------------------
;;; The two guards
;;;
;;; These exist because the courier is one bucket with one shared key,
;;; and the key is shared with HeyU. Every dangerous mistake available
;;; here is a CROSSED WIRE rather than a bug: test twins drained into the
;;; production pool, or production twins matched and shipped from a run
;;; nobody meant to ship. Both are caught by asking two questions that
;;; only this file can ask, because only the batch sees both the lane and
;;; the database.
;;; ---------------------------------------------------------------------

(defun lab-db-p (name)
  "Name-SUFFIX check, same convention as `lovemotion.lab:assert-lab-db'
so that `prod_labs' is refused too."
  (let ((n (length name)))
    (and (> n 4) (string= "_lab" (subseq name (- n 4))))))

(defun assert-lane ()
  "Refuse a crossed lane. The test lane may only ever read and write a
`_lab' database, and the production lane may never touch one.

This is the guard that makes a shared test lane safe to run on a
schedule. Without it, one wrong line in an environment file drains
HeyU's invented test twins straight into the production pool — which is
not a crash, not a corruption, and not visible in any log: it is simply
fake people silently becoming eligible for real introductions. The
check is cheap and the failure it prevents is unrecoverable, because
`twins' foreign keys are NO ACTION by design (you cannot forget a
person while still holding matches about them).

Returns (values lane db-name)."
  (let* ((lane (lovemotion.transport:lane))
         (db (or (uiop:getenv "LM_DB_NAME") "lovemotion_v0"))
         (lab (lab-db-p db)))
    (cond
      ((and (string= lane "test") (not lab))
       (error "CROSSED LANE: lane ~s against database ~s. The test lane ~
               writes invented people, so it may only ever touch a `_lab' ~
               database. Set LM_DB_NAME=lovemotion_lab, or set ~
               LM_COURIER_LANE=v1 if you really meant production."
              lane db))
      ((and (string= lane "v1") lab)
       (error "CROSSED LANE: production lane ~s against lab database ~s. ~
               Matches shipped to matches/v1/ are resolved to REAL users ~
               by HeyU, so they must never be computed from a lab pool. ~
               Set LM_COURIER_LANE=test, or point LM_DB_NAME at production."
              lane db)))
    (values lane db)))

(defun ship-enabled-p ()
  "Whether this process may WRITE to the bucket. Default NO.

The ship kill-switch (CLAUDE.md, deferred 2026-12-05, built 2026-12-06).
Draining, matching and persisting are safe, inspectable and reversible;
shipping is the single irreversible step, because the moment an object
lands under matches/ the other side may have already read it. So it is
the one step that requires a positive act.

Defaulting to NO means a re-armed timer with no LM_COURIER_SHIP in its
environment DRAINS AND MATCHES BUT SHIPS NOTHING. That is a deliberate
choice of failure direction: a forgotten variable costs a night's
shipment, where the opposite default costs an unintended one. If you
ever re-arm the production timer, /etc/lovemotion/batch.env needs
LM_COURIER_SHIP=1 or it will run quietly and send nothing."
  (let ((v (uiop:getenv "LM_COURIER_SHIP")))
    (and v (member v '("1" "yes" "true" "on") :test #'string-equal) t)))

(defun courier-batch-run
    (&key (transport (lovemotion.transport:make-spaces-transport-from-env))
          force-run (ship :from-env))
  "The whole off-hours batch, on the active lane: drain twins/<lane>/,
and if anything new arrived (or FORCE-RUN), run matching from the DB
and ship the payload to matches/<lane>/.

SHIP defaults to :FROM-ENV, which consults LM_COURIER_SHIP and is NO
unless explicitly set — see `ship-enabled-p'. Pass :ship t to force it
or :ship nil to forbid it. When shipping is off the run still drains,
matches and persists, and the payload comes back in the result so it
can be inspected; it simply goes nowhere.

Returns (:lane l :database d :drained keys :payload payload-or-nil
:shipped-key key-or-nil :shipped boolean)."
  (multiple-value-bind (lane db) (assert-lane)
    (let* ((shipping (if (eq ship :from-env) (ship-enabled-p) (and ship t)))
           (drained (drain-twin-batches transport)))
      (if (or drained force-run)
          (let ((payload (lovemotion.db:run-matching-from-db)))
            (list :lane lane :database db
                  :drained drained
                  :payload payload
                  :shipped shipping
                  :shipped-key (when shipping
                                 (lovemotion.transport:ship-matches
                                  transport payload))))
          (list :lane lane :database db
                :drained nil :payload nil
                :shipped shipping :shipped-key nil)))))

(defun courier-batch-run/retry (&key (attempts 3) (sleep-seconds 60))
  "COURIER-BATCH-RUN with retries, for the unattended timer path.
A transient courier failure (Spaces outage mid-listing killed the
2026-11-16 16:35Z tick) should not cost a whole night at nightly
cadence. Retrying the WHOLE run is safe: the drain is idempotent
(cursor + courier_batches ledger), and a retry after a quiet drain
skips the run. A failure that survives ATTEMPTS tries still aborts
loudly with the condition's backtrace — the poison-batch posture is
unchanged, just not triggered by one bad HTTP response."
  (loop for attempt from 1 to attempts do
    (handler-case (return (courier-batch-run))
      (error (e)
        (format *error-output*
                "courier-batch-run: attempt ~d/~d failed: ~a~%"
                attempt attempts e)
        (finish-output *error-output*)
        (when (= attempt attempts)
          (error e))
        (sleep sleep-seconds)))))
