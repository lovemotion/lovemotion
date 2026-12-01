;;;; harness.lisp — the clean room (Next Action #5, started 2026-11-30).
;;;;
;;;; Run the engine over real twin data and LOOK at the answer, with
;;;; shipping made impossible rather than merely avoided:
;;;;   * this system does not depend on lovemotion/transport — there is
;;;;     no code path from here to the courier bucket;
;;;;   * the DB is read in one REPEATABLE READ READ ONLY transaction —
;;;;     no runs row, no run_twins snapshot, no match_results, no cursor
;;;;     movement; prod history stays clean;
;;;;   * per-axis scores appear in the report. That is the point: the
;;;;     boundary rule ("findings only") governs what ships to HeyU, and
;;;;     nothing here ships. The report itself must never be pasted
;;;;     across the boundary.
;;;;
;;;; Entry points:
;;;;   (harness-run)                          — live pool, read-only
;;;;   (harness-run :from #p"batch.msgpack")  — a twins/v1 batch file
;;;;     (a saved courier object, or HeyU's `mix heyu.matchbench --write`)
;;;; Options: :top (pairs in the detail section, NIL = all), :threshold
;;;; (the reveal bar to count against), :config (file mode defaults to
;;;; *default-config*; DB mode loads the config table like a real run),
;;;; :stream. Returns the payload. Shell wrapper: deploy/harness-run.sh.

(defpackage :lovemotion.harness
  (:use :cl)
  (:export #:harness-run
           #:harness-run-cli))

(in-package :lovemotion.harness)

;;; ---------------------------------------------------------------------
;;; Pool sources
;;; ---------------------------------------------------------------------

(defun pool-from-db ()
  "The live pool exactly as a real run would see it (latest-per-axis as
of now, config table merged over defaults), read-only. Returns
(values twins config as-of)."
  (lovemotion.db:with-db
    (postmodern:with-transaction (ro :repeatable-read-ro)
      (declare (ignorable ro))
      (let ((as-of (postmodern:query "SELECT now()::text" :single)))
        (values (lovemotion.db:fetch-twins-as-of as-of)
                (lovemotion.db:load-config)
                as-of)))))

(defun read-file-bytes (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((buffer (make-array (file-length in)
                              :element-type '(unsigned-byte 8))))
      (read-sequence buffer in)
      buffer)))

(defun pool-from-file (path)
  "Twins from a twins/v1 MessagePack batch file."
  (getf (lovemotion.courier:bytes->twins (read-file-bytes path)) :twins))

;;; ---------------------------------------------------------------------
;;; Diagnostics the payload doesn't carry
;;; ---------------------------------------------------------------------

(defparameter *dealbreaker-names*
  #("family-plans" "pet-vs-allergy" "substance-vs-boundary" "sexual-limits")
  "Mirrors the order of lovemotion::*dealbreakers*. Diagnostic labels
only; the engine's list is the truth.")

(defparameter *bench-cast-labels*
  '(("f13360f0" . "adam")          ("f77ac7a3" . "beth")
    ("87ed439e" . "beth_far")      ("17eba224" . "evan")
    ("062b7b34" . "beth_opposite") ("1c408d3d" . "beth_unsure")
    ("1c9e74c8" . "beth_avoidant") ("36e3cb59" . "adam_allergic")
    ("a2911f3a" . "beth_cat")      ("3cf44df1" . "adam_explodes")
    ("8dfa31b1" . "beth_explodes") ("3f0f8282" . "beth_lowwork")
    ("54d76910" . "beth_drinks")   ("5de2dc4f" . "thin_1")
    ("bce92cfe" . "thin_2")        ("a6950856" . "adam_anxious")
    ("c3c7b5df" . "beth_no_children")
    ("cf5d7c5b" . "cole")          ("dfc0de87" . "dana"))
  "HeyU matchbench cast: twin-id prefix -> the bench's name for that
invented person. The bench mints ids with its own key (never the real
salt), so these are stable while the cast is. Derived 2026-12-01 by
signature-matching the decoded batch against the roster in HeyU's
brief, and verified against the engine: the pet/children/substance
pairs veto exactly as the bench's expectations say. Cosmetic only —
labels never affect scoring, and the live pool has no labels at all.")

(defun twin-label (twin-id)
  "The bench's name for TWIN-ID, or the id itself for real twins."
  (or (cdr (assoc (if (> (length twin-id) 11) (subseq twin-id 3 11) twin-id)
                  *bench-cast-labels* :test #'string=))
      twin-id))

(defun veto-counts (pool)
  "How many pairs each dealbreaker rule killed. Reaches into engine
internals on purpose — this is the inspection tool, not an adapter.
Returns (values vetoed-pair-count per-rule-counts)."
  (let ((counts (make-array (length lovemotion::*dealbreakers*)
                            :initial-element 0))
        (vetoed 0))
    (loop for (a . rest) on pool
          do (dolist (b rest)
               (let ((hit nil))
                 (loop for pred in lovemotion::*dealbreakers*
                       for i from 0
                       when (funcall pred a b)
                         do (incf (aref counts i))
                            (setf hit t))
                 (when hit (incf vetoed)))))
    (values vetoed counts)))

(defun axis-coverage (twins)
  "((axis-id . observed-count) ...) over the whole pool, most-covered
first — how thin the inputs are, per axis."
  (let ((tally (make-hash-table)))
    (dolist (twin twins)
      (loop for axis-id being the hash-keys
              of (lovemotion:twin-axis-values twin)
            do (incf (gethash axis-id tally 0))))
    (sort (loop for axis-id being the hash-keys of tally
                  using (hash-value n)
                collect (cons axis-id n))
          #'> :key #'cdr)))

(defun median (sorted)
  (let ((n (length sorted)))
    (if (oddp n)
        (elt sorted (floor n 2))
        (/ (+ (elt sorted (1- (floor n 2)))
              (elt sorted (floor n 2)))
           2.0))))

;;; ---------------------------------------------------------------------
;;; The run + report
;;; ---------------------------------------------------------------------

(defun harness-run (&key from config (stream *standard-output*)
                         (top 40) (threshold 0.80))
  (multiple-value-bind (twins loaded-config as-of)
      (if from
          (pool-from-file from)
          (pool-from-db))
    (let* ((config (or config loaded-config lovemotion:*default-config*))
           (source (if from
                       (format nil "file ~a" from)
                       (format nil "live DB pool, read-only, as of ~a" as-of)))
           (payload (lovemotion:run-matching
                     twins :config config
                     :run-id (format nil "harness-~d"
                                     (get-universal-time))))
           (matches (getf payload :matches))
           (index (make-hash-table :test #'equal)))
      (dolist (twin twins)
        (setf (gethash (lovemotion:twin-id twin) index) twin))
      ;; --- summary -----------------------------------------------------
      (format stream "== LoveMotion clean-room harness ==~%source: ~a~%"
              source)
      (let ((gate (make-hash-table)))
        (dolist (twin twins)
          (incf (gethash (lovemotion:eligibility twin config) gate 0)))
        (format stream "pool: ~d twins (~{~(~a~) ~d~^, ~}) — :ineligible excluded~%"
                (length twins)
                (loop for state in '(:eligible :unassessed :ineligible)
                      append (list state (gethash state gate 0)))))
      (format stream "axis coverage: ~{~(~a~) ~d~^, ~}~%"
              (loop for (axis-id . n) in (axis-coverage twins)
                    append (list axis-id n)))
      (let* ((pool-size (getf payload :pool-size))
             (total-pairs (/ (* pool-size (1- pool-size)) 2)))
        (multiple-value-bind (vetoed counts)
            (veto-counts (remove-if (lambda (tw)
                                      (eq (lovemotion:eligibility tw config)
                                          :ineligible))
                          twins))
          (format stream
                  "pairs: ~d total | ~d vetoed (~{~a ~d~^, ~}) | ~d no shared axis | ~d matched~%"
                  total-pairs vetoed
                  (loop for name across *dealbreaker-names*
                        for n across counts
                        append (list name n))
                  (- total-pairs vetoed (length matches))
                  (length matches))))
      (when matches
        (let ((scores (sort (mapcar (lambda (m) (getf m :score)) matches)
                            #'<)))
          (format stream
                  "score: min ~,3f  median ~,3f  max ~,3f | >= ~,2f: ~d of ~d (~d%)~%"
                  (first scores) (median scores)
                  (first (last scores)) threshold
                  (count threshold scores :test #'<=)
                  (length scores)
                  (round (* 100 (/ (count threshold scores :test #'<=)
                                   (length scores))))))
        (let ((per-twin (make-hash-table :test #'equal)))
          (dolist (m matches)
            (incf (gethash (getf m :twin-a) per-twin 0))
            (incf (gethash (getf m :twin-b) per-twin 0)))
          (format stream "busiest twins: ~{~a ~d~^, ~}~%"
                  (loop for (id . n)
                          in (subseq (sort (loop for id being the hash-keys
                                                   of per-twin
                                                   using (hash-value n)
                                                 collect (cons id n))
                                           #'> :key #'cdr)
                                     0 (min 5 (hash-table-count per-twin)))
                        append (list (twin-label id) n)))))
      ;; --- per-pair detail ----------------------------------------------
      (format stream "~%-- pairs by score~@[ (top ~d; :top nil for all)~] --~%"
              (and top (< top (length matches)) top))
      (dolist (m (if top (subseq matches 0 (min top (length matches))) matches))
        (let ((a (gethash (getf m :twin-a) index))
              (b (gethash (getf m :twin-b) index)))
          (multiple-value-bind (score axis-scores)
              (lovemotion:score-pair a b config)
            (declare (ignorable score))
            (format stream "~,3f  ~a x ~a  axes ~d/7~%       [~{~(~a~) ~,2f~^  ~}]~%       findings: ~{~(~a~)(~(~a~))~^ ~}~%"
                    (getf m :score)
                    (twin-label (getf m :twin-a)) (twin-label (getf m :twin-b))
                    (length axis-scores)
                    (loop for (axis-id . s) in axis-scores
                          append (list axis-id s))
                    (loop for f in (getf m :findings)
                          append (list (getf f :code) (getf f :axis)))))))
      payload)))

(defun harness-run-cli ()
  "Entry for deploy/harness-run.sh; options arrive as env vars.
LM_HARNESS_FILE (empty = live DB), LM_HARNESS_TOP (integer or `all`)."
  (let ((file (uiop:getenv "LM_HARNESS_FILE"))
        (top (uiop:getenv "LM_HARNESS_TOP")))
    (harness-run
     :from (when (and file (string/= file "")) (parse-namestring file))
     :top (cond ((or (null top) (string= top "")) 40)
                ((string-equal top "all") nil)
                (t (parse-integer top))))
    (values)))
