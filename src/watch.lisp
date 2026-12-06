;;;; watch.lisp — THE INTERNAL NIGHTLY RUN
;;;;
;;;; What this is for: matching exercised continuously over invented
;;;; people, with shipping structurally impossible. Not "a step toward"
;;;; anything — this IS the wanted state (CLAUDE.md, "Going Live Is Not A
;;;; Goal"). It replaces nothing and waits for nobody: it needs no twins
;;;; from HeyU, no database, no credentials and no network.
;;;;
;;;; WHY A TIMER HERE AND NOT THE COURIER ONE. `lovemotion-batch.timer' is
;;;; the SHIPPING path: it does nothing at all unless HeyU writes objects
;;;; to twins/v1/, and the moment they do, it matches against the
;;;; production DB and ships back. There is no setting of it that means
;;;; "matching runs, internally." This system is the matching path. Its
;;;; transitive closure is `lovemotion', `lovemotion/cohort' and
;;;; `lovemotion/cast' — no `lovemotion/transport', no `lovemotion/db',
;;;; so it cannot ship, cannot write to the bucket, and cannot notify a
;;;; human being. Re-verify that with the SYSTEM GRAPH, not by reading one
;;;; :depends-on line, if you ever add a dependency here.
;;;;
;;;; WHY A FRESH SEED EVERY NIGHT. The engine is a deterministic pure
;;;; function and the cast is fixed, so re-running the same inputs nightly
;;;; would produce identical bytes forever — a cron job that proves the
;;;; disk still spins. Instead the cohort seed is derived from the DATE, so
;;;; each night matches a thousand people who have never existed before.
;;;; That turns the timer from a regression canary into an EXPLORER of the
;;;; input space: the population assertions below either hold across a new
;;;; thousand or they do not, and over a month that is thirty independent
;;;; attempts to falsify them. A surprising night travels as one integer
;;;; (`deploy/cohort-report.sh 1000 <seed>' reproduces it exactly), which
;;;; is the whole reason cohort.lisp uses an explicit LCG and not
;;;; CL:RANDOM.
;;;;
;;;; THIS IS TEST LAYER 3, the one advised on 2026-12-05 and left unbuilt:
;;;; the cohort report's PROSE promoted to tripwires. The report says "mean
;;;; score rises monotonically with coverage" and "zero single-axis pairs
;;;; over the bar" — true when a human last read it. Here a machine checks
;;;; both, on a population nobody has seen, every night.
;;;;
;;;; Like the cast, deliberately NOT in CI: CI must be fast and must never
;;;; be flaky, and an explorer over fresh random populations is neither.
;;;; A failure here is an invitation to argue, which is why it writes a
;;;; report rather than just an exit code.

(defpackage :lovemotion.watch
  (:use :cl)
  (:export #:watch-run
           #:watch-run-cli
           #:seed-for-date
           #:*population-checks*))

(in-package :lovemotion.watch)

;;; ---------------------------------------------------------------------
;;; The seed: reproducible, and it travels as one number
;;; ---------------------------------------------------------------------

(defun seed-for-date (&optional (universal-time (get-universal-time)))
  "A seed derived from today's date in UTC. Same day -> same seed, so a
night's run is reproducible from the date alone; different day ->
different thousand people. Returns (values seed yyyy-mm-dd)."
  (multiple-value-bind (sec min hour day month year)
      (decode-universal-time universal-time 0)
    (declare (ignore sec min hour))
    (values (+ (* year 10000) (* month 100) day)
            (format nil "~4,'0d-~2,'0d-~2,'0d" year month day))))

;;; ---------------------------------------------------------------------
;;; Population assertions — layer 3
;;;
;;; Each check takes the measured facts and returns NIL if it holds, or a
;;; string saying what it found. Every one of these is a sentence the
;;; cohort report has printed in prose at some point; the point of this
;;; file is that a machine now reads them.
;;; ---------------------------------------------------------------------

(defstruct (facts (:conc-name f-))
  size seed pool-size pairs matched vetoed below-floor no-shared
  over-bar bar matches-by-axes mean-by-axes codes
  min-findings max-findings min-shared-axes
  single-axis-pairs single-axis-max)

(defparameter *population-checks*
  (list
   (cons "no single-axis pair can reach the bar"
         (lambda (f)
           ;; The reason k=1.0 was chosen: a property, not a bench row.
           ;; Two unit-weight axes agreeing perfectly cap at 0.8333, one
           ;; caps lower still. If this ever fails, k moved or the
           ;; composite changed shape.
           (when (plusp (f-single-axis-pairs f))
             (unless (< (f-single-axis-max f) (f-bar f))
               (format nil "~d single-axis pairs, max ~,4f, bar ~,2f"
                       (f-single-axis-pairs f) (f-single-axis-max f)
                       (f-bar f))))))

   (cons "better-covered pairs score better than thinly-covered ones"
         (lambda (f)
           ;; FIRST WRITTEN as strict adjacent-bucket monotonicity, and
           ;; that was WRONG — it failed on 2 of 3 seeds at 1000 twins.
           ;; Why: the 12-05 prose it came from ("1 axis 0.529 -> 7 axes
           ;; 0.589") is an ENDPOINT claim over the full 1-7 range,
           ;; measured before the coverage floor existed. With the floor
           ;; only buckets 3-7 survive — the narrow top of that range,
           ;; where adjacent means differ by 0.001-0.002, which is noise
           ;; at any sample size we can afford. So the defensible claim is
           ;; the TREND across the surviving range, not every step of it.
           ;; Measured margins (7 over 3): 0.0154, 0.0150, 0.0211.
           (let* ((pairs (sort (remove nil (copy-list (f-mean-by-axes f)))
                               #'< :key #'car))
                  (lo (first pairs))
                  (hi (first (last pairs))))
             (when (and lo hi (> (car hi) (car lo)))
               (unless (> (cdr hi) (cdr lo))
                 (format nil "~d axes means ~,4f but ~d axes means ~,4f — ~
                              more evidence is not reading better"
                         (car lo) (cdr lo) (car hi) (cdr hi)))))))

   (cons "no match exists below the coverage floor"
         (lambda (f)
           ;; The floor is a veto, not a score. Nothing buys past it.
           (let ((bad (remove-if (lambda (row) (>= (car row) (f-min-shared-axes f)))
                                 (f-matches-by-axes f))))
             (when bad
               (format nil "matches at ~{~d~^, ~} shared axes; floor is ~d"
                       (mapcar #'car bad) (f-min-shared-axes f))))))

   (cons "every match ships 1-4 findings (the FINDINGS.md wire contract)"
         (lambda (f)
           ;; PINNED TO THE CONTRACT, NOT TO THE CONFIG — and the first
           ;; version of this check got that wrong. It compared each
           ;; match against the live config's OWN :max-findings, which is
           ;; self-referential: raising the knob raises the bound, so the
           ;; check is tautologically satisfied. Mutation-tested and it
           ;; SURVIVED `:max-findings 40'.
           ;;
           ;; That matters here specifically because `config' is a live
           ;; DB table — :prior-weight and :prior already live in it, so a
           ;; knob can move in production without an engine deploy. The
           ;; 1-4 range is what FINDINGS.md promises HeyU and what Scout's
           ;; prose layer is built against, so THAT is the thing worth
           ;; asserting nightly.
           ;;
           ;; The exact-cap statement (shipped = min(cap, annotated axes),
           ;; the 12-06 findings-cap regression guard) lives in
           ;; test/properties.lisp, which never needs re-blessing. This is
           ;; the coarser wire-shape check, deliberately duplicated.
           (let ((lo 1) (hi 4))
             (when (or (plusp (getf (f-codes f) :under-min 0))
                       (plusp (getf (f-codes f) :over-max 0)))
               (format nil "~d matches under ~d findings, ~d over ~d"
                       (getf (f-codes f) :under-min 0) lo
                       (getf (f-codes f) :over-max 0) hi)))))

   (cons "bar-clear rate stays inside 2%-8% of matches"
         (lambda (f)
           ;; CALIBRATED AGAINST A STALE NUMBER at first: CLAUDE.md's
           ;; "~1.8-2.0% of matches clear the bar" is a PRE-COVERAGE-FLOOR
           ;; statistic. Measured on one cohort (1000, seed 1) at two
           ;; floors: floor 1 -> 242,497 matched, 4,181 over bar (1.72%);
           ;; floor 3 -> 83,648 matched, 3,556 over bar (4.25%). The
           ;; numerator barely moved; the DENOMINATOR fell 65%. The 625
           ;; difference is exactly the recorded "625 of 55,366" two-axis
           ;; pairs the floor removed, which is independent confirmation
           ;; that the two measurements are the same measurement.
           ;; Post-floor range over three seeds: 4.17%-5.17%. Band is wide
           ;; on purpose — this catches a knob that collapses or floods the
           ;; matched set, not ordinary drift.
           (when (plusp (f-matched f))
             (let ((rate (/ (f-over-bar f) (float (f-matched f)))))
               (unless (<= 0.02 rate 0.08)
                 (format nil "~d of ~d matches over the bar = ~,3f%"
                         (f-over-bar f) (f-matched f) (* 100 rate)))))))

   (cons "no dead finding vocabulary at population scale"
         (lambda (f)
           ;; Every code the engine can emit should actually fire over a
           ;; thousand people. A code that stops firing is either dead or
           ;; was just displaced by the :max-findings cap.
           (let ((fired (getf (f-codes f) :fired)))
             (when (< (length fired) 14)
               (format nil "only ~d distinct codes fired: ~(~a~)"
                       (length fired) fired)))))))

;;; ---------------------------------------------------------------------
;;; Measurement — one pass, counting what the checks need
;;; ---------------------------------------------------------------------

(defun measure (&key (size 1000) (seed 1) (bar 0.75)
                     (config lovemotion:*default-config*))
  (let* ((twins (lovemotion.cohort:make-cohort :size size :seed seed))
         (payload (lovemotion:run-matching
                   twins :config config
                   :run-id (format nil "watch-~d" seed)))
         (matches (getf payload :matches))
         (floor-value (or (lovemotion::cfg config :min-shared-axes) 1))
         (eligible (remove-if (lambda (tw)
                                (eq (lovemotion:eligibility tw config) :ineligible))
                              twins))
         (vetoed 0) (below 0) (no-shared 0) (pairs 0)
         (single 0) (single-max 0.0)
         (sum-by-axes (make-hash-table))
         (n-by-axes (make-hash-table))
         (codes (make-hash-table :test #'eq))
         (under 0) (over 0) (over-bar 0))
    ;; Pair walk: the fates of pairs that DON'T match are half the answer,
    ;; and run-matching only returns the ones that do.
    (loop for (a . rest) on eligible
          do (dolist (b rest)
               (incf pairs)
               (if (not (lovemotion::pair-compatible-p a b))
                   (incf vetoed)
                   (multiple-value-bind (score axes) (lovemotion:score-pair a b config)
                     (let ((n (length axes)))
                       (cond ((zerop n) (incf no-shared))
                             ((< n floor-value) (incf below)))
                       (when (= n 1)
                         (incf single)
                         (setf single-max (max single-max score)))
                       (when (>= n floor-value)
                         (incf (gethash n n-by-axes 0))
                         (incf (gethash n sum-by-axes 0) score)))))))
    ;; Matches: findings counts, codes, coverage of each matched pair.
    (dolist (m matches)
      (let ((n (length (getf m :findings))))
        ;; Contract bounds from FINDINGS.md, NOT (cfg config ...) — see
        ;; the wire-contract check in *population-checks* for why.
        (when (< n 1) (incf under))
        (when (> n 4) (incf over))
        (dolist (fi (getf m :findings))
          (incf (gethash (getf fi :code) codes 0))))
      (when (>= (getf m :score) bar) (incf over-bar)))
    ;; matches-by-axes: recompute per matched pair so the floor check is
    ;; about MATCHES, not about all pairs.
    (let ((matched-by-axes (make-hash-table))
          (by-id (make-hash-table :test #'equal)))
      ;; Index once. A FIND per match is O(matches x size) — 83M string
      ;; compares at 1000 twins, which is minutes, not seconds.
      (dolist (tw twins) (setf (gethash (lovemotion:twin-id tw) by-id) tw))
      (dolist (m matches)
        (let* ((ta (gethash (getf m :twin-a) by-id))
               (tb (gethash (getf m :twin-b) by-id)))
          (when (and ta tb)
            (multiple-value-bind (s axes) (lovemotion:score-pair ta tb config)
              (declare (ignore s))
              (incf (gethash (length axes) matched-by-axes 0))))))
      (make-facts
       :size size :seed seed :pool-size (getf payload :pool-size)
       :pairs pairs :matched (length matches) :vetoed vetoed
       :below-floor below :no-shared no-shared
       :over-bar over-bar :bar bar
       :min-shared-axes floor-value
       :min-findings (lovemotion::cfg config :min-findings)
       :max-findings (lovemotion::cfg config :max-findings)
       :single-axis-pairs single :single-axis-max single-max
       :matches-by-axes (sort (loop for k being the hash-keys of matched-by-axes
                                      using (hash-value v)
                                    collect (cons k v))
                              #'< :key #'car)
       :mean-by-axes (loop for k being the hash-keys of n-by-axes
                             using (hash-value n)
                           collect (cons k (/ (gethash k sum-by-axes 0) (float n))))
       :codes (list :fired (sort (loop for k being the hash-keys of codes collect k)
                                 #'string< :key #'symbol-name)
                    :counts (sort (loop for k being the hash-keys of codes
                                          using (hash-value v)
                                        collect (cons k v))
                                  #'> :key #'cdr)
                    :under-min under :over-max over)))))

;;; ---------------------------------------------------------------------
;;; The run
;;; ---------------------------------------------------------------------

(defun watch-run (&key size seed (bar 0.75) (stream *standard-output*)
                       (config lovemotion:*default-config*))
  "Run the internal nightly check. Returns T if everything held.
Prints a report either way — a failure here is something to argue with,
not just an exit code."
  (multiple-value-bind (date-seed date) (seed-for-date)
    (let* ((seed (or seed date-seed))
           (size (or size 1000))
           (start (get-internal-real-time)))
      (format stream "~&== LoveMotion internal watch ==~%")
      (format stream "~a | cohort ~d twins, seed ~d | bar ~,2f~%"
              date size seed bar)
      (format stream "reproduce this run exactly: deploy/cohort-report.sh ~d ~d~%"
              size seed)
      (format stream "nothing shipped, nothing could be: no transport, no DB, ~
                      no network in this system's closure~%")

      ;; --- the cast: fixed people, checked hypotheses ----------------
      (format stream "~%-- the standing cast (fixed, 24 people) --~%")
      (let ((cast-ok nil))
        (multiple-value-bind (payload ok)
            (lovemotion.cast:cast-report :stream (make-broadcast-stream)
                                         :config config :roster nil)
          (declare (ignore payload))
          (setf cast-ok ok)
          (if ok
              (format stream "all hypotheses held~%")
              (format stream "SURPRISED — run deploy/cast-run.sh to see which~%")))

        ;; --- the population: a thousand people nobody has seen -------
        (format stream "~%-- the population (fresh every night) --~%")
        (let* ((f (measure :size size :seed seed :bar bar :config config))
               (failures '()))
          (format stream "pool ~d of ~d | ~d pairs~%"
                  (f-pool-size f) size (f-pairs f))
          (format stream "matched ~d | vetoed ~d | below floor ~d | no shared axis ~d~%"
                  (f-matched f) (f-vetoed f) (f-below-floor f) (f-no-shared f))
          (format stream "over the bar ~d (~,2f% of matches)~%"
                  (f-over-bar f)
                  (if (plusp (f-matched f))
                      (* 100 (/ (f-over-bar f) (float (f-matched f))))
                      0))
          (format stream "mean score by shared axes: ~{~a~^  ~}~%"
                  (mapcar (lambda (row) (format nil "~d:~,3f" (car row) (cdr row)))
                          (sort (copy-list (f-mean-by-axes f)) #'< :key #'car)))
          (format stream "finding codes fired: ~d~%"
                  (length (getf (f-codes f) :fired)))

          (format stream "~%-- population checks --~%")
          (dolist (check *population-checks*)
            (let ((result (funcall (cdr check) f)))
              (if result
                  (progn (push (cons (car check) result) failures)
                         (format stream "  SURPRISE  ~a~%            -> ~a~%"
                                 (car check) result))
                  (format stream "  ok        ~a~%" (car check)))))

          (format stream "~%~d of ~d population checks held~%"
                  (- (length *population-checks*) (length failures))
                  (length *population-checks*))
          (format stream "~,1fs~%"
                  (/ (- (get-internal-real-time) start)
                     internal-time-units-per-second))
          (let ((ok (and cast-ok (null failures))))
            (format stream "~%~a~%"
                    (if ok
                        "ALL HELD — the engine did tonight what it did last night, to new people."
                        "SOMETHING MOVED — read the surprises above and argue with them."))
            ok))))))

(defun watch-run-cli ()
  (let* ((size (let ((v (uiop:getenv "LM_WATCH_SIZE")))
                 (and v (plusp (length v)) (parse-integer v :junk-allowed t))))
         (seed (let ((v (uiop:getenv "LM_WATCH_SEED")))
                 (and v (plusp (length v)) (parse-integer v :junk-allowed t)))))
    (unless (watch-run :size size :seed seed)
      (uiop:quit 1))))
