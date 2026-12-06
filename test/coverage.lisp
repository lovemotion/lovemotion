;;;; coverage.lisp — the coverage layer (Danny, 2026-12-05).
;;;;
;;;; THE POINT: the mute mid band (attachment v1, 2026-12-05) was found
;;;; by enumerating matrix cells BY HAND. Two cells the matrix had a real
;;;; opinion about were emitting the same generic :maintenance a
;;;; textbook-good pair emits, and nothing failed — because nothing was
;;;; looking. This file makes a machine look, every run.
;;;;
;;;; Like properties.lisp, nothing here needs re-blessing: these are
;;;; questions about whether the vocabulary and the matrices are
;;;; EXERCISED, not about what any score should be.
;;;;
;;;; Four questions:
;;;;   1. is every cell of every ACTIVE matrix reached by a real pair?
;;;;   2. does every finding code the engine can emit actually fire?
;;;;   3. is every code that fires documented in FINDINGS.md?  (drift)
;;;;   4. is every reject branch of the pipeline taken?
;;;;
;;;; Pools: a synthetic cohort plus all four fixture sets. Both are
;;;; needed — the cohort deliberately generates no sexual axes (HeyU has
;;;; never sent them, so inventing them would invent a data path), and
;;;; the dealbreakers fixture is the only place that veto is exercised.
;;;;
;;;; Pure: no DB, no network, no transport dependency.
;;;; Run: deploy/invariants-run.sh   (or (coverage-test))

(defpackage :lovemotion-coverage
  (:use :cl)
  (:export #:coverage-test #:coverage-test-cli))

(in-package :lovemotion-coverage)

(defparameter *cohort-size* 800
  "Big enough for the rare cells — disorganized x disorganized needs two
twins drawn from the one archetype that leans that way.")

(defparameter *cohort-seed* 1)

(defparameter *matrix-axes* '(:conflict-style :attachment))

(defparameter *severities* '(:watch :attention :structural)
  "Not finding codes. FINDINGS.md tabulates them in the same shape, so
they are subtracted when the documented-code set is parsed out.")

;;; ---------------------------------------------------------------------
;;; Deliberately mute cells
;;;
;;; A cell scoring at or above :low-band-threshold with no finding code
;;; says NOTHING to HeyU beyond the generic :maintenance every match
;;; carries. Sometimes that is right; sometimes it is the bug fixed on
;;; 2026-12-05. The difference has to be written down, so it is written
;;; down here, and any cell that is mute without appearing on one of
;;; these lists fails the suite.
;;; ---------------------------------------------------------------------

(defparameter *mute-by-design*
  '((:conflict-style :calm-dissect :calm-dissect)
    (:attachment     :secure       :secure))
  "The top cells. FINDINGS.md: these 'have nothing to say' — two
calm-dissecters and two secures are the textbook-good pairings, and the
generic maintenance schedule is the honest output. Silence here is a
decision, not an oversight.")

(defparameter *mute-open-ruling*
  '()
  "KNOWN-OPEN cells, awaiting an ordinal ruling: mute, at or above the
low band, and not yet decided. Printed as open questions on every run
rather than failing — the same convention the bench uses for :unruled
cases.

EMPTY as of 2026-12-06. It held the three :conflict-style cells
(direct-loud x direct-loud 0.70, slow-burn x calm-dissect 0.60,
avoid-explode x calm-dissect 0.50) until Danny ruled all three and
conflict v2 annotated them. Both live matrices are now
annotation-complete, so the only mute cells left are the two in
*mute-by-design* that genuinely have nothing to say. Add to this list,
never to *mute-by-design* by default, when a new matrix version
introduces a cell whose dynamic has not been named yet.")

;;; ---------------------------------------------------------------------
;;; Pools
;;; ---------------------------------------------------------------------

(defun pools ()
  "((label . twins) ...). Order is fixed so output is diffable."
  (list (cons (format nil "cohort ~d/seed ~d" *cohort-size* *cohort-seed*)
              (lovemotion.cohort:make-cohort :size *cohort-size*
                                             :seed *cohort-seed*))
        (cons "fixture base"         lovemotion:*fixture-twins*)
        (cons "fixture mixed"        lovemotion:*fixture-twins-mixed*)
        (cons "fixture dealbreakers" lovemotion:*fixture-twins-dealbreakers*)
        (cons "fixture slow-burn"    lovemotion:*fixture-twins-slow-burn*)))

(defun active-cells (axis-id)
  "The active matrix for AXIS-ID as ((value-a . value-b) . plist)."
  (multiple-value-bind (matrix order) (lovemotion::matrix-for axis-id)
    (declare (ignore order))
    matrix))

(defun cell-score (cell) (getf (cdr cell) :score))
(defun cell-code (cell) (getf (cdr cell) :finding))

(defun engine-codes ()
  "Every finding code this engine build can emit: the two universal
codes plus every annotation on an ACTIVE matrix cell. Derived from the
engine, never from the docs, so a code added to a matrix is covered the
moment it exists."
  (let ((codes (list :maintenance :low-band)))
    (dolist (axis-id *matrix-axes*)
      (dolist (cell (active-cells axis-id))
        (let ((code (cell-code cell)))
          (when code (pushnew code codes)))))
    (sort codes #'string< :key #'symbol-name)))

;;; ---------------------------------------------------------------------
;;; FINDINGS.md — the shared vocabulary, parsed
;;; ---------------------------------------------------------------------

(defun documented-codes ()
  "Codes declared in FINDINGS.md: the first cell of any table row that
is a single backticked keyword, minus the severity names (tabulated in
the same shape). Parsing the doc rather than trusting it is the point —
a code HeyU has never been told about must not reach the wire."
  (let ((path (asdf:system-relative-pathname "lovemotion" "FINDINGS.md"))
        (codes '()))
    (with-open-file (in path :if-does-not-exist nil)
      (unless in (return-from documented-codes :unreadable))
      (loop for line = (read-line in nil)
            while line
            do (let ((trimmed (string-trim " " line)))
                 (when (and (> (length trimmed) 0)
                            (char= (char trimmed 0) #\|))
                   (let* ((cells (loop with start = 0
                                       for pos = (position #\| trimmed
                                                           :start start)
                                       while pos
                                       collect (string-trim
                                                " "
                                                (subseq trimmed start pos))
                                       do (setf start (1+ pos))))
                          (first-cell (second cells)))
                     (when (and first-cell
                                (> (length first-cell) 3)
                                (char= (char first-cell 0) #\`)
                                (char= (char first-cell 1) #\:)
                                (char= (char first-cell
                                              (1- (length first-cell)))
                                       #\`))
                       (let ((name (subseq first-cell 2
                                           (1- (length first-cell)))))
                         (when (every (lambda (c)
                                        (or (alpha-char-p c) (char= c #\-)))
                                      name)
                           (pushnew (intern (string-upcase name) :keyword)
                                    codes)))))))))
    (set-difference codes *severities*)))

;;; ---------------------------------------------------------------------
;;; Walking the pools
;;; ---------------------------------------------------------------------

(defstruct tally
  (cells (make-hash-table :test #'equal))   ; (axis va . vb) -> count
  (codes (make-hash-table :test #'eq))      ; code -> count
  (branches (make-hash-table :test #'eq)))  ; branch -> count

(defun note (table key)
  (incf (gethash key table 0)))

(defun walk-pool (label twins tally)
  "Record cell reaches, shipped codes, and reject branches for one pool."
  (declare (ignorable label))
  (let* ((config lovemotion:*default-config*)
         (floor-value (or (lovemotion::cfg config :min-shared-axes) 1))
         (pool '()))
    ;; Stage 1 — the gate.
    (dolist (tw twins)
      (case (lovemotion:eligibility tw config)
        (:ineligible (note (tally-branches tally) :gate-eject))
        (t (push tw pool))))
    (setf pool (nreverse pool))
    ;; Stages 2-4, pair by pair.
    (loop for (a . rest) on pool
          do (dolist (b rest)
               (let ((vetoed nil))
                 ;; Which dealbreaker rule fired, by index.
                 (loop for pred in lovemotion::*dealbreakers*
                       for i from 0
                       when (funcall pred a b)
                         do (setf vetoed t)
                            (note (tally-branches tally)
                                  (nth i '(:veto-family-plans :veto-pet
                                           :veto-substance :veto-sexual))))
                 (unless vetoed
                   ;; Cell reaches are a property of SCORING, so they are
                   ;; recorded for every scored pair, matched or not.
                   (dolist (axis-id *matrix-axes*)
                     (let ((va (lovemotion::axis-val a axis-id))
                           (vb (lovemotion::axis-val b axis-id)))
                       (when (and va vb)
                         (multiple-value-bind (matrix order)
                             (lovemotion::matrix-for axis-id)
                           (declare (ignore matrix))
                           (let ((key (lovemotion::canonical-pair va vb order)))
                             (note (tally-cells tally)
                                   (list axis-id (car key) (cdr key))))))))
                   (multiple-value-bind (score axis-scores)
                       (lovemotion:score-pair a b config)
                     (declare (ignore score))
                     (cond ((zerop (length axis-scores))
                            (note (tally-branches tally) :reject-no-evidence))
                           ((< (length axis-scores) floor-value)
                            (note (tally-branches tally) :reject-coverage-floor))
                           (t
                            ;; Codes are counted as SHIPPED — after dedupe,
                            ;; sort and the :max-findings cap. A code that
                            ;; fires but is always crowded off the payload
                            ;; is still dead vocabulary as far as HeyU is
                            ;; concerned.
                            (dolist (f (lovemotion::generate-findings
                                        a b axis-scores config))
                              (note (tally-codes tally) (getf f :code)))))))))))
  tally)

;;; ---------------------------------------------------------------------
;;; The checks
;;; ---------------------------------------------------------------------

(defparameter *branches*
  '((:gate-eject            . "gate ejects an :ineligible twin")
    (:veto-family-plans     . "dealbreaker: family plans")
    (:veto-pet              . "dealbreaker: pet allergy vs must-have")
    (:veto-substance        . "dealbreaker: use exceeds boundary")
    (:veto-sexual           . "dealbreaker: requirement hits a hard limit")
    (:reject-coverage-floor . "coverage floor rejects a thin pair")
    (:reject-no-evidence    . "zero shared axes rejected")))

(defun coverage-test (&key (stream *standard-output*))
  "Run every coverage check. T if all held. Open rulings print but do
not fail."
  (format stream "~&== LoveMotion coverage layer ==~%")
  (let ((tally (make-tally))
        (failures '())
        (notes '()))
    (flet ((fail (fmt &rest args)
             (push (apply #'format nil fmt args) failures))
           (note-open (fmt &rest args)
             (push (apply #'format nil fmt args) notes)))

      (dolist (pool (pools))
        (walk-pool (car pool) (cdr pool) tally))
      (format stream "pools: ~{~a~^, ~}~%~%"
              (mapcar #'car (pools)))

      ;; --- 1. every active matrix cell reached -------------------------
      (let ((total 0) (reached 0))
        (dolist (axis-id *matrix-axes*)
          (dolist (cell (active-cells axis-id))
            (incf total)
            (let* ((key (list axis-id (car (car cell)) (cdr (car cell))))
                   (hits (gethash key (tally-cells tally) 0)))
              (if (plusp hits)
                  (incf reached)
                  (fail "~(~a~) cell ~(~a~) x ~(~a~) is never reached by any pair"
                        axis-id (car (car cell)) (cdr (car cell)))))))
        (format stream "matrix cells reached: ~d/~d~%" reached total))

      ;; --- 2. no dead vocabulary --------------------------------------
      (let* ((expected (engine-codes))
             (fired (loop for code being the hash-keys of (tally-codes tally)
                          collect code))
             (dead (set-difference expected fired)))
        (format stream "finding codes fired: ~d/~d~%"
                (- (length expected) (length dead)) (length expected))
        (dolist (code (sort (copy-list dead) #'string< :key #'symbol-name))
          (fail "code ~(~a~) exists in the engine but never ships — dead vocabulary"
                code))
        ;; --- 3. nothing undocumented on the wire ----------------------
        (let ((documented (documented-codes)))
          (if (eq documented :unreadable)
              (fail "FINDINGS.md could not be read — drift check skipped")
              (progn
                (format stream "codes declared in FINDINGS.md: ~d~%"
                        (length documented))
                (dolist (code (sort (copy-list fired) #'string<
                                    :key #'symbol-name))
                  (unless (member code documented)
                    (fail "code ~(~a~) ships but is NOT in FINDINGS.md — HeyU has never been told what it means"
                          code)))))))

      ;; --- 4. the mute-cell audit -------------------------------------
      (let ((threshold (lovemotion::cfg lovemotion:*default-config*
                                        :low-band-threshold))
            (mute 0))
        (dolist (axis-id *matrix-axes*)
          (dolist (cell (active-cells axis-id))
            (let ((va (car (car cell)))
                  (vb (cdr (car cell))))
              (when (and (null (cell-code cell))
                         (>= (cell-score cell) threshold))
                (incf mute)
                (let ((key (list axis-id va vb)))
                  (cond ((member key *mute-by-design* :test #'equal))
                        ((member key *mute-open-ruling* :test #'equal)
                         (note-open "~(~a~) ~(~a~) x ~(~a~) (~,2f) is mute — open ordinal ruling"
                                    axis-id va vb (cell-score cell)))
                        (t
                         (fail "~(~a~) ~(~a~) x ~(~a~) (~,2f) scores at or above the low band with NO finding code, and is on neither mute list — HeyU is told nothing but generic maintenance"
                               axis-id va vb (cell-score cell)))))))))
        (format stream "mute cells at/above the low band: ~d (~d by design, ~d open)~%"
                mute (length *mute-by-design*) (length *mute-open-ruling*)))

      ;; --- 5. every reject branch taken -------------------------------
      (let ((taken 0))
        (dolist (entry *branches*)
          (if (plusp (gethash (car entry) (tally-branches tally) 0))
              (incf taken)
              (fail "reject branch never taken: ~a" (cdr entry))))
        (format stream "reject branches exercised: ~d/~d~%"
                taken (length *branches*)))

      ;; --- report -----------------------------------------------------
      (format stream "~%-- branch counts --~%")
      (dolist (entry *branches*)
        (format stream "  ~6d  ~a~%"
                (gethash (car entry) (tally-branches tally) 0) (cdr entry)))
      (format stream "~%-- shipped finding codes, most common first --~%")
      (let ((rows (sort (loop for code being the hash-keys of (tally-codes tally)
                                using (hash-value n)
                              collect (cons code n))
                        #'> :key #'cdr)))
        (dolist (row rows)
          (format stream "  ~7d  ~(~a~)~%" (cdr row) (car row))))

      (when notes
        (format stream "~%-- open questions (not failures) --~%")
        (dolist (n (reverse notes)) (format stream "  ? ~a~%" n)))
      (if failures
          (progn
            (format stream "~%-- FAILURES --~%")
            (dolist (f (reverse failures)) (format stream "  - ~a~%" f))
            (format stream "~%~d coverage failure~:p~%" (length failures))
            nil)
          (progn
            (format stream "~%coverage: all checks held~@[, ~d open ruling~:p~]~%"
                    (and notes (length notes)))
            t)))))

(defun coverage-test-cli ()
  (unless (coverage-test)
    (uiop:quit 1)))
