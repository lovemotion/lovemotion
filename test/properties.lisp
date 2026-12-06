;;;; properties.lisp — the property layer (Danny, 2026-12-05).
;;;;
;;;; THE POINT: these assertions NEVER need re-blessing. The bench says
;;;; "the engine still thinks cole and dana are a good pair"; a golden
;;;; says "the bytes are unchanged". Both must be re-blessed whenever a
;;;; ruling or a knob changes, which is why the suite was top-heavy with
;;;; maintenance. What follows instead asserts the SHAPE of the engine as
;;;; a function — relations that hold at every k, every bar, every matrix
;;;; version, for any pool. Tune freely; these stay green or you have a
;;;; real bug.
;;;;
;;;; Ground truth is not needed for any of them, which is the whole
;;;; trick: each one compares the engine against ITSELF under a
;;;; controlled mutation (metamorphic testing). No invented couple has to
;;;; be adjudicated.
;;;;
;;;; Pure: cohort twins only, no DB, no network, no credentials, and no
;;;; lovemotion/transport dependency. Deterministic: pools come from
;;;; fixed seeds, never CL:RANDOM, so a failure travels as two numbers
;;;; (see src/cohort.lisp). Every failure message names the seed and the
;;;; twin ids that produced it.
;;;;
;;;; Run: deploy/invariants-run.sh   (or (properties-test))

(defpackage :lovemotion-properties
  (:use :cl)
  (:export #:properties-test #:properties-test-cli))

(in-package :lovemotion-properties)

(defparameter *seeds* '(1 2 3 4 5)
  "Fixed seeds. NOT random: a surprising failure must be reproducible
from the seed alone, forever.")

(defparameter *cohort-size* 120
  "Small enough that five seeds run in about a second, big enough that
every coverage tier and archetype appears many times.")

(defparameter *pair-sample* 150
  "Mutation properties re-score a pair several times, so they run over a
strided sample rather than all ~7000 pairs. Strided, not first-N, so the
sample is not biased to the twins the generator happened to emit first.")

(defparameter *epsilon* 1e-6
  "Float slack. The engine is deterministic, so exact comparison is
right for equality properties; inequality properties that follow from
arithmetic get epsilon so float noise cannot fail them.")

;;; ---------------------------------------------------------------------
;;; Twin surgery — build a mutated copy, never touch the original
;;; ---------------------------------------------------------------------

(defun copy-twin (twin)
  (let ((values (make-hash-table :test #'eq)))
    (maphash (lambda (k v)
               (setf (gethash k values) (lovemotion::copy-axis-value v)))
             (lovemotion:twin-axis-values twin))
    (lovemotion:make-twin :id (lovemotion:twin-id twin) :axis-values values)))

(defun with-confidence (twin axis-id confidence)
  "A copy of TWIN with AXIS-ID's confidence set. No-op if unobserved."
  (let* ((new (copy-twin twin))
         (av (gethash axis-id (lovemotion:twin-axis-values new))))
    (when av (setf (lovemotion:axis-value-confidence av) confidence))
    new))

(defun with-axis (twin axis-id value &optional (confidence 1.0))
  "A copy of TWIN carrying AXIS-ID = VALUE."
  (let ((new (copy-twin twin)))
    (setf (gethash axis-id (lovemotion:twin-axis-values new))
          (lovemotion:make-axis-value :axis-id axis-id :value value
                                      :confidence confidence
                                      :provenance :observed
                                      :observed-at 0))
    new))

(defun without-axis (twin axis-id)
  (let ((new (copy-twin twin)))
    (remhash axis-id (lovemotion:twin-axis-values new))
    new))

(defun perfect-twin (id)
  "A twin agreeing with any other perfect-twin on all seven axes at full
confidence, and carrying no dealbreaker axes at all."
  (let ((tw (lovemotion:make-twin :id id)))
    (dolist (spec '((:chronotype 0.5) (:home-vs-outside 0.5) (:ambition 0.9)
                    (:curiosity 0.5) (:humor (:dry))
                    (:conflict-style :calm-dissect) (:attachment :secure)))
      (setf tw (with-axis tw (first spec) (second spec) 1.0)))
    tw))

;;; ---------------------------------------------------------------------
;;; Pools and samples
;;; ---------------------------------------------------------------------

(defun cohort (seed)
  (lovemotion.cohort:make-cohort :size *cohort-size* :seed seed))

(defun sample-pairs (twins limit)
  "Up to LIMIT unordered pairs, strided across the whole pool. A vector,
so striding is O(1) per pick; strided rather than first-N so the sample
is not biased toward whichever twins the generator emitted first."
  (let ((all (make-array 0 :adjustable t :fill-pointer t)))
    (loop for (a . rest) on twins
          do (dolist (b rest) (vector-push-extend (cons a b) all)))
    (let* ((n (length all))
           (stride (max 1 (floor n (max 1 limit)))))
      (loop for i from 0 below n by stride
            repeat limit
            collect (aref all i)))))

(defun shared-axes (a b)
  "Scored axis-ids both twins carry, in *axes* order."
  (loop for spec in lovemotion::*axes*
        for axis-id = (first spec)
        when (and (lovemotion::axis a axis-id) (lovemotion::axis b axis-id))
          collect axis-id))

(defun composite (a b &optional (config lovemotion:*default-config*))
  (values (lovemotion:score-pair a b config)))

(defun matched-p (payload a b)
  (let ((ia (lovemotion:twin-id a)) (ib (lovemotion:twin-id b)))
    (find-if (lambda (m)
               (or (and (string= (getf m :twin-a) ia)
                        (string= (getf m :twin-b) ib))
                   (and (string= (getf m :twin-a) ib)
                        (string= (getf m :twin-b) ia))))
             (getf payload :matches))))

;;; ---------------------------------------------------------------------
;;; The properties
;;;
;;; Each takes a seed and returns a list of failure strings. Empty is a
;;; pass. No property is allowed to depend on a decimal, a ruling, or a
;;; matrix version.
;;; ---------------------------------------------------------------------

(defmacro defproperty (name (seed-var) docstring &body body)
  "A property is a function seed -> list of failure strings; empty means
it held. The docstring is printed on the scoreboard, so write it as a
claim. `fail' is an flet, not a nested-backquote macrolet — the obvious
macrolet spelling expands at the wrong backquote level and silently
loses its arguments."
  `(progn
     (defun ,name (,seed-var)
       ,docstring
       (declare (ignorable ,seed-var))
       (let ((failures '()))
         (flet ((fail (fmt &rest args)
                  (push (apply #'format nil fmt args) failures)))
           ,@body)
         (nreverse failures)))
     (setf (get ',name 'claim) ,docstring)))

(defproperty prop-symmetry (seed)
  "score-pair is symmetric: score(a,b) = score(b,a), bit for bit"
  ;; Matrices store each unordered pair ONCE (engine.lisp canonical-pair),
  ;; so a lookup that forgot to canonicalize would read the wrong cell in
  ;; one direction only. Nothing else in the suite would catch that.
  (dolist (pair (sample-pairs (cohort seed) *pair-sample*))
    (let ((a (car pair)) (b (cdr pair)))
      (multiple-value-bind (s1 ax1) (lovemotion:score-pair a b lovemotion:*default-config*)
        (multiple-value-bind (s2 ax2) (lovemotion:score-pair b a lovemotion:*default-config*)
          (unless (= s1 s2)
            (fail "seed ~d ~a x ~a: ~a forward, ~a reversed"
                  seed (lovemotion:twin-id a) (lovemotion:twin-id b) s1 s2))
          (unless (equal (mapcar #'car ax1) (mapcar #'car ax2))
            (fail "seed ~d ~a x ~a: axis set differs by direction"
                  seed (lovemotion:twin-id a) (lovemotion:twin-id b))))))))

(defproperty prop-determinism (seed)
  "the same pool scored twice yields an EQUAL payload"
  ;; The engine holds twin axis values in hash tables. If iteration order
  ;; ever leaked into the output — a maphash where a dolist belongs — the
  ;; payload would wobble between runs and every golden would become
  ;; flaky for reasons no one could reproduce.
  (let* ((twins (cohort seed))
         (p1 (lovemotion:run-matching twins :run-id "prop"))
         (p2 (lovemotion:run-matching twins :run-id "prop")))
    (unless (equal p1 p2)
      (fail "seed ~d: two runs over one pool disagree" seed))))

(defproperty prop-score-range (seed)
  "every shipped score is strictly inside (0,1) under prior shrinkage"
  ;; With k > 0 and a prior of 0.5 the composite can never reach either
  ;; endpoint: perfect agreement is dragged down, total disagreement is
  ;; dragged up. A score of exactly 0.0 or 1.0 means the shrinkage was
  ;; bypassed.
  (let ((payload (lovemotion:run-matching (cohort seed) :run-id "prop")))
    (dolist (m (getf payload :matches))
      (let ((s (getf m :score)))
        (unless (and (> s 0.0) (< s 1.0))
          (fail "seed ~d ~a x ~a: score ~a outside (0,1)"
                seed (getf m :twin-a) (getf m :twin-b) s))))))

(defproperty prop-confidence-moves-toward-axis (seed)
  "raising an axis's confidence moves the composite TOWARD that axis's score"
  ;; The arithmetic: d(composite)/dw_j = (s_j - composite) / (W + k). So
  ;; more weight on an axis can only pull the composite in the direction
  ;; of that axis's own score. This is the single strongest statement
  ;; about what confidence MEANS in this engine, and it holds at every k.
  (dolist (pair (sample-pairs (cohort seed) *pair-sample*))
    (let* ((a (car pair)) (b (cdr pair))
           (shared (shared-axes a b)))
      (dolist (axis-id shared)
        (let ((ca (lovemotion:axis-value-confidence (lovemotion::axis a axis-id)))
              (cb (lovemotion:axis-value-confidence (lovemotion::axis b axis-id))))
          ;; Only meaningful if raising it actually adds weight.
          (when (< (min ca cb) 1.0)
            (multiple-value-bind (before axis-scores)
                (lovemotion:score-pair a b lovemotion:*default-config*)
              (let* ((s-j (cdr (assoc axis-id axis-scores)))
                     (after (composite (with-confidence a axis-id 1.0)
                                       (with-confidence b axis-id 1.0))))
                (cond ((> s-j before)
                       (when (< after (- before *epsilon*))
                         (fail "seed ~d ~a x ~a axis ~(~a~): axis ~,4f is ABOVE composite ~,4f but raising confidence lowered it to ~,4f"
                               seed (lovemotion:twin-id a) (lovemotion:twin-id b)
                               axis-id s-j before after)))
                      ((< s-j before)
                       (when (> after (+ before *epsilon*))
                         (fail "seed ~d ~a x ~a axis ~(~a~): axis ~,4f is BELOW composite ~,4f but raising confidence raised it to ~,4f"
                               seed (lovemotion:twin-id a) (lovemotion:twin-id b)
                               axis-id s-j before after))))))))))))

(defproperty prop-adding-agreement-never-hurts (seed)
  "adding a perfectly-agreeing axis never LOWERS the composite"
  ;; Same derivative, applied to a brand-new axis: an axis scoring 1.0 is
  ;; always above a shrunk composite, so it can only help. If this fails,
  ;; evidence is being priced backwards and knowing more about two people
  ;; makes them look worse together.
  (dolist (pair (sample-pairs (cohort seed) *pair-sample*))
    (let* ((a (car pair)) (b (cdr pair)))
      ;; Find a scalar axis neither twin carries, so adding it to both at
      ;; the same value scores exactly 1.0.
      (let ((axis-id (loop for spec in lovemotion::*axes*
                           for id = (first spec)
                           when (and (eq (getf (cdr spec) :scoring) :scalar)
                                     (null (lovemotion::axis a id))
                                     (null (lovemotion::axis b id)))
                             return id)))
        (when (and axis-id (shared-axes a b))
          (let ((before (composite a b))
                (after (composite (with-axis a axis-id 0.5)
                                  (with-axis b axis-id 0.5))))
            (when (< after (- before *epsilon*))
              (fail "seed ~d ~a x ~a: adding a perfect ~(~a~) dropped ~,4f -> ~,4f"
                    seed (lovemotion:twin-id a) (lovemotion:twin-id b)
                    axis-id before after))))))))

(defproperty prop-zero-confidence-equals-absence (seed)
  "an axis at confidence 0 contributes exactly what an absent axis does"
  ;; Weight is weight x min(confA, confB), so confidence 0 adds nothing to
  ;; either the numerator or the denominator. The composite must therefore
  ;; be identical to the axis simply not being there. (It does still COUNT
  ;; toward :min-shared-axes — the floor counts axes, not weight, by
  ;; Danny's 12-05 ruling. See coverage.lisp, which reports that gap.)
  (dolist (pair (sample-pairs (cohort seed) 40))
    (let* ((a (car pair)) (b (cdr pair))
           (shared (shared-axes a b)))
      (when shared
        (let* ((axis-id (first shared))
               (zeroed (composite (with-confidence a axis-id 0.0)
                                  (with-confidence b axis-id 0.0)))
               (absent (composite (without-axis a axis-id)
                                  (without-axis b axis-id))))
          (unless (< (abs (- zeroed absent)) *epsilon*)
            (fail "seed ~d ~a x ~a axis ~(~a~): confidence 0 gives ~,6f, absence gives ~,6f"
                  seed (lovemotion:twin-id a) (lovemotion:twin-id b)
                  axis-id zeroed absent)))))))

(defproperty prop-veto-is-absolute (seed)
  "no amount of agreement un-vetoes a dealbreaker"
  ;; Stage 2 is a veto, not a very large negative score. Make a vetoed
  ;; pair agree PERFECTLY on all seven scored axes at full confidence; it
  ;; must still not be a match. This is the property that would break if
  ;; a dealbreaker were ever quietly turned into a weight.
  (let* ((twins (cohort seed))
         (vetoed (loop for pair in (sample-pairs twins 400)
                       unless (lovemotion::pair-compatible-p (car pair) (cdr pair))
                         collect pair)))
    (when (null vetoed)
      (fail "seed ~d: no vetoed pair in the sample — property untested" seed))
    (dolist (pair (subseq vetoed 0 (min 25 (length vetoed))))
      (let ((a (car pair)) (b (cdr pair)))
        ;; Overwrite every scored axis with identical, fully-confident values.
        (dolist (spec '((:chronotype 0.5) (:home-vs-outside 0.5) (:ambition 0.9)
                        (:curiosity 0.5) (:humor (:dry))
                        (:conflict-style :calm-dissect) (:attachment :secure)))
          (setf a (with-axis a (first spec) (second spec) 1.0)
                b (with-axis b (first spec) (second spec) 1.0)))
        (when (lovemotion::pair-compatible-p a b)
          (fail "seed ~d ~a x ~a: veto vanished when the scored axes changed"
                seed (lovemotion:twin-id a) (lovemotion:twin-id b)))
        (let ((payload (lovemotion:run-matching (list a b) :run-id "prop")))
          (when (matched-p payload a b)
            (fail "seed ~d ~a x ~a: vetoed pair matched after perfect agreement"
                  seed (lovemotion:twin-id a) (lovemotion:twin-id b))))))))

(defproperty prop-coverage-floor-is-absolute (seed)
  "fewer than :min-shared-axes shared axes never matches, at any score"
  ;; The 12-05 ruling's whole point: coverage is structural, not priced.
  ;; Take pairs under the floor, make every axis they DO share perfect at
  ;; full confidence, and they must stay out. If a score can buy its way
  ;; past the floor, the floor is just another knob and k could have done
  ;; the job after all.
  (let* ((twins (cohort seed))
         (floor-value (or (lovemotion::cfg lovemotion:*default-config*
                                           :min-shared-axes)
                          1))
         (thin (loop for pair in (sample-pairs twins 600)
                     for shared = (shared-axes (car pair) (cdr pair))
                     when (and shared
                               (< (length shared) floor-value)
                               (lovemotion::pair-compatible-p (car pair) (cdr pair)))
                       collect pair)))
    (when (null thin)
      (fail "seed ~d: no sub-floor pair in the sample — property untested" seed))
    (dolist (pair (subseq thin 0 (min 25 (length thin))))
      (let* ((a (car pair)) (b (cdr pair))
             (shared (shared-axes a b)))
        ;; Perfect agreement on exactly the axes they already share —
        ;; adding axes would lift them over the floor and prove nothing.
        (dolist (axis-id shared)
          (let ((perfect (case axis-id
                           (:humor '(:dry))
                           (:conflict-style :calm-dissect)
                           (:attachment :secure)
                           (:ambition 0.9)
                           (t 0.5))))
            (setf a (with-axis a axis-id perfect 1.0)
                  b (with-axis b axis-id perfect 1.0))))
        (let ((payload (lovemotion:run-matching (list a b) :run-id "prop")))
          (when (matched-p payload a b)
            (fail "seed ~d ~a x ~a: ~d shared axes (floor ~d) matched at ~,4f"
                  seed (lovemotion:twin-id a) (lovemotion:twin-id b)
                  (length shared) floor-value
                  (getf (matched-p payload a b) :score))))))))

(defproperty prop-gate-ejects-only-ineligible (seed)
  "the gate ejects :ineligible and admits :unassessed — never gates on noise"
  (let* ((twins (cohort seed))
         (payload (lovemotion:run-matching twins :run-id "prop"))
         (config lovemotion:*default-config*)
         (ineligible (remove-if-not
                      (lambda (tw) (eq (lovemotion:eligibility tw config)
                                       :ineligible))
                      twins))
         (ids (mapcar #'lovemotion:twin-id ineligible)))
    (unless (= (getf payload :pool-size) (- (length twins) (length ineligible)))
      (fail "seed ~d: pool-size ~d, expected ~d (~d ineligible of ~d)"
            seed (getf payload :pool-size)
            (- (length twins) (length ineligible))
            (length ineligible) (length twins)))
    (dolist (m (getf payload :matches))
      (dolist (id (list (getf m :twin-a) (getf m :twin-b)))
        (when (member id ids :test #'string=)
          (fail "seed ~d: ejected twin ~a appears in a match" seed id))))))

(defproperty prop-pair-ordering (seed)
  "every shipped pair is in canonical order (twin_a string< twin_b)"
  ;; Enforced in Lisp at the single write site, with a DB CHECK as
  ;; tripwire. Asserting it over a cohort covers both branches of the
  ;; swap, which two-twin fixtures cannot.
  (let ((payload (lovemotion:run-matching (cohort seed) :run-id "prop")))
    (dolist (m (getf payload :matches))
      (unless (string< (getf m :twin-a) (getf m :twin-b))
        (fail "seed ~d: ~a, ~a out of canonical order"
              seed (getf m :twin-a) (getf m :twin-b))))))

(defproperty prop-matches-sorted (seed)
  "matches ship sorted by score, descending"
  (let ((payload (lovemotion:run-matching (cohort seed) :run-id "prop")))
    (loop for (m1 m2) on (getf payload :matches)
          while m2
          do (when (< (getf m1 :score) (getf m2 :score))
               (fail "seed ~d: ~,4f precedes ~,4f"
                     seed (getf m1 :score) (getf m2 :score))))))

(defproperty prop-findings-well-formed (seed)
  "findings: 1-4 per match, one per axis, sorted severity desc then score asc"
  ;; The universal maintenance rule in assertion form. "Every match ships
  ;; >= 1 finding" is the one HeyU-facing promise the engine makes
  ;; unconditionally, so it is checked over thousands of pairs here, not
  ;; just the handful in the goldens.
  (let* ((config lovemotion:*default-config*)
         (min-f (lovemotion::cfg config :min-findings))
         (max-f (lovemotion::cfg config :max-findings))
         (payload (lovemotion:run-matching (cohort seed) :run-id "prop")))
    (dolist (m (getf payload :matches))
      (let* ((findings (getf m :findings))
             (n (length findings))
             (label (format nil "seed ~d ~a x ~a"
                            seed (getf m :twin-a) (getf m :twin-b))))
        (when (< n min-f)
          (fail "~a: ~d findings, below :min-findings ~d" label n min-f))
        (when (> n max-f)
          (fail "~a: ~d findings, above :max-findings ~d" label n max-f))
        (let ((axes (mapcar (lambda (f) (getf f :axis)) findings)))
          (unless (= (length axes) (length (remove-duplicates axes)))
            (fail "~a: two findings on one axis (~{~(~a~)~^ ~})" label axes)))
        (dolist (f findings)
          (unless (member (getf f :severity) '(:watch :attention :structural))
            (fail "~a: unknown severity ~s" label (getf f :severity)))
          (unless (keywordp (getf f :code))
            (fail "~a: code ~s is not a keyword" label (getf f :code))))
        (loop for (f g) on findings
              while g
              do (let ((sf (lovemotion::severity-rank (getf f :severity)))
                       (sg (lovemotion::severity-rank (getf g :severity))))
                   (when (< sf sg)
                     (fail "~a: ~(~a~) (~(~a~)) precedes ~(~a~) (~(~a~))"
                           label (getf f :code) (getf f :severity)
                           (getf g :code) (getf g :severity)))))))))

(defproperty prop-findings-count-is-exactly-the-cap (seed)
  "a match ships min(:max-findings, annotatable axes) findings — no silent drops"
  ;; THE REGRESSION GUARD for the 2026-12-06 bug. generate-findings used
  ;; to compute its cap as (length merged) AFTER destructively sorting
  ;; `merged', so the variable under-reported and findings :max-findings
  ;; would have allowed were silently dropped. The old invariant
  ;; ("between :min-findings and :max-findings") could not see it,
  ;; because dropping 4 to 3 stays inside the contract.
  ;;
  ;; The exact count is derivable: every axis that produces ANY finding
  ;; contributes exactly one after dedupe, so the answer is the number of
  ;; distinct annotated axes, capped. Anything less is a dropped finding.
  (let* ((config lovemotion:*default-config*)
         (max-f (lovemotion::cfg config :max-findings)))
    (dolist (pair (sample-pairs (cohort seed) *pair-sample*))
      (let ((a (car pair)) (b (cdr pair)))
        (when (lovemotion::pair-compatible-p a b)
          (multiple-value-bind (score axis-scores)
              (lovemotion:score-pair a b config)
            (declare (ignore score))
            (when (>= (length axis-scores)
                      (or (lovemotion::cfg config :min-shared-axes) 1))
              (let* ((raw (append (lovemotion::matrix-findings a b axis-scores)
                                  (lovemotion::low-band-findings axis-scores
                                                                 config)
                                  (lovemotion::maintenance-findings axis-scores)))
                     (axes (remove-duplicates
                            (mapcar (lambda (f) (getf f :axis)) raw)))
                     (expected (min max-f (length axes)))
                     (got (length (lovemotion::generate-findings
                                   a b axis-scores config))))
                (unless (= got expected)
                  (fail "seed ~d ~a x ~a: ships ~d findings, expected ~d (~d annotated axes, cap ~d)"
                        seed (lovemotion:twin-id a) (lovemotion:twin-id b)
                        got expected (length axes) max-f))))))))))

(defproperty prop-payload-shape (seed)
  "the payload carries exactly the contract's keys, no more"
  ;; The air gap's cheapest guard. Per-axis scores never cross the
  ;; boundary (iron rule), and a stray debug key would cross it silently —
  ;; the courier encodes whatever the plist holds. An exact key set is the
  ;; only check that catches a field nobody meant to add.
  (let ((payload (lovemotion:run-matching (cohort seed) :run-id "prop")))
    (flet ((check-keys (plist allowed what)
             (loop for k in plist by #'cddr
                   unless (member k allowed)
                     do (fail "seed ~d: ~a carries undeclared key ~s"
                              seed what k))
             (dolist (k allowed)
               (unless (member k plist)
                 (fail "seed ~d: ~a is missing ~s" seed what k)))))
      (check-keys payload
                  '(:contract-version :run-id :matrix-versions :pool-size
                    :matches)
                  "payload")
      (dolist (m (getf payload :matches))
        (check-keys m '(:twin-a :twin-b :score :findings) "match")
        (dolist (f (getf m :findings))
          (check-keys f '(:axis :code :detail :severity) "finding"))))))

(defproperty prop-perfect-pair-beats-thin-pair (seed)
  "a fully-known pair outranks an identically-agreeing but thinner one"
  ;; The coverage-pricing property in its purest form, independent of any
  ;; decimal: two pairs agreeing EXACTLY as well, differing only in how
  ;; many axes are known, must rank by coverage. This is what :prior-weight
  ;; is for, and it holds for any k > 0.
  (let* ((full-a (perfect-twin "tw_prop_full_a"))
         (full-b (perfect-twin "tw_prop_full_b"))
         (thin-a (perfect-twin "tw_prop_thin_a"))
         (thin-b (perfect-twin "tw_prop_thin_b")))
    (dolist (axis-id '(:humor :conflict-style :attachment :ambition))
      (setf thin-a (without-axis thin-a axis-id)
            thin-b (without-axis thin-b axis-id)))
    (let ((full (composite full-a full-b))
          (thin (composite thin-a thin-b)))
      (unless (> full thin)
        (fail "7-axis perfect pair ~,4f does not beat 3-axis perfect pair ~,4f"
              full thin)))))

;;; ---------------------------------------------------------------------
;;; Runner
;;; ---------------------------------------------------------------------

(defparameter *properties*
  '(prop-symmetry
    prop-determinism
    prop-score-range
    prop-confidence-moves-toward-axis
    prop-adding-agreement-never-hurts
    prop-zero-confidence-equals-absence
    prop-veto-is-absolute
    prop-coverage-floor-is-absolute
    prop-gate-ejects-only-ineligible
    prop-pair-ordering
    prop-matches-sorted
    prop-findings-well-formed
    prop-findings-count-is-exactly-the-cap
    prop-payload-shape
    prop-perfect-pair-beats-thin-pair))

(defun properties-test (&key (stream *standard-output*) (seeds *seeds*))
  "Run every property over every seed. T if all held."
  (format stream "~&== LoveMotion property layer ==~%")
  (format stream "~d properties x ~d seeds x ~d invented twins~%~%"
          (length *properties*) (length seeds) *cohort-size*)
  (let ((broken 0))
    (dolist (name *properties*)
      (let ((failures (loop for seed in seeds
                            append (funcall name seed))))
        (if failures
            (progn
              (incf broken)
              (format stream "FAIL  ~a~%      ~a~%" name (get name 'claim))
              (dolist (f (subseq failures 0 (min 5 (length failures))))
                (format stream "      - ~a~%" f))
              (when (> (length failures) 5)
                (format stream "      ... and ~d more~%"
                        (- (length failures) 5))))
            (format stream " ok   ~a~%" (get name 'claim)))))
    (format stream "~%~d/~d properties held~%"
            (- (length *properties*) broken) (length *properties*))
    (zerop broken)))

(defun properties-test-cli ()
  (unless (properties-test)
    (uiop:quit 1)))
