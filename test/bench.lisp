;;;; bench.lisp — the clean-room SCOREBOARD.
;;;;
;;;; WHAT THIS IS FOR
;;;; ----------------
;;;; This is how we test the matching engine. It runs here, on this box,
;;;; in about a second, over nineteen invented people. It needs no
;;;; database, no network, no credentials, and no other machine. It
;;;; cannot ship anything anywhere: this file depends only on the pure
;;;; engine, which has no I/O in it at all.
;;;;
;;;; It answers one question — "did the engine just change its mind
;;;; about anybody?" — and names the case if so.
;;;;
;;;; This scoreboard is OURS. It used to live on the HeyU box inside
;;;; `mix heyu.matchbench`, which meant every tuning question became
;;;; copy-the-engine-over / run-it-there / paste-results-back. The cast
;;;; is invented people with bench-key ids, so there was never a privacy
;;;; reason for the split — just a filing accident. Reconstructed here
;;;; 2026-12-04 from the decoded cast, scores verified to match HeyU's
;;;; copy pair-for-pair.
;;;;
;;;; GOING LIVE IS NOT WHAT THIS IS FOR. This bench exists so the engine
;;;; can be exercised, argued with and tuned for as long as that takes,
;;;; on invented people, with real people nowhere near it. Inviting
;;;; anybody is Danny's call alone and is not on any schedule.
;;;;
;;;;
;;;; WHAT A DIGITAL TWIN IS (the whole data model, in one place)
;;;; ----------------------------------------------------------
;;;; A twin is an opaque id plus a bag of axis values. That is all it is.
;;;; There is no name, age, gender, location, photo or free text in it,
;;;; anywhere, by design — HeyU derives it and mints the id; identity
;;;; lives in a third system this one holds no key into.
;;;;
;;;;   twin = id ("tw_...")  +  axis-values (axis-id -> axis-value)
;;;;
;;;;   axis-value = value       a number 0-1, a keyword, or a tag list
;;;;                confidence  0.0-1.0 — how sure HeyU is. NEVER 1.0
;;;;                            for a real twin. Discounts the axis's
;;;;                            weight as min(confA, confB), so the
;;;;                            engine leans on what it knows best.
;;;;                provenance  :observed | :self-reported | :inferred
;;;;                observed-at when it was seen (history is append-only
;;;;                            in the DB; the engine sees one snapshot)
;;;;
;;;; The SEVEN SCORED axes, each contributing one 0-1 sub-score:
;;;;   :chronotype       0-1 scalar   early bird <-> night owl
;;;;   :home-vs-outside  0-1 scalar   homebody <-> out every night
;;;;   :curiosity        0-1 scalar   incurious <-> endlessly curious
;;;;   :ambition         0-1 scalar   (below 0.30 the pair score halves)
;;;;   :conflict-style   keyword      :direct-loud :slow-burn
;;;;                                  :avoid-explode :calm-dissect
;;;;   :attachment       keyword      :secure :anxious :avoidant
;;;;                                  :disorganized
;;;;   :humor            tag list     overlap measured as Jaccard
;;;; Scalars score 1-|a-b|. The two keyword axes score from an immutable
;;;; versioned matrix and carry weight 1.5; the rest weigh 1.0.
;;;;
;;;; The DEALBREAKER axes, which are never scored and only ever veto:
;;;;   :family-plans        :yes :no :open   (hard yes x hard no only)
;;;;   :pet-allergy / :must-have-pet         (boolean, both directions)
;;;;   :substance-use       :none :social :regular
;;;;   :substance-boundary  :none-acceptable :social-ok :no-limit
;;;;   :sexual-requirements / :sexual-limits (opaque tags, set math only;
;;;;                                          HeyU never sends these yet)
;;;; Missing data on either side NEVER vetoes.
;;;;
;;;; And one GATE axis, read before any pairing happens:
;;;;   :work-ethic   below 0.40 at confidence >= 0.70 -> :ineligible,
;;;;                 ejected from the pool. Missing or unsure ->
;;;;                 :unassessed, which still matches. Never gate on
;;;;                 noise.
;;;;
;;;; That is the entire vocabulary. Thirteen axis ids, four value kinds.

(defpackage :lovemotion.bench
  (:use :cl)
  (:export #:bench-test
           #:bench-report
           #:*cast*
           #:*scoreboard*
           #:*heyu-reveal-model*))

(in-package :lovemotion.bench)

;;; ---------------------------------------------------------------------
;;; The reveal mirror — HeyU's gate, modeled on this side
;;; ---------------------------------------------------------------------
;;;
;;; LoveMotion scores pairs. It does NOT decide who gets introduced:
;;; HeyU applies its own bar on top, in Heyu.LoveMotion.Reveal. That
;;; coupling used to live only in Danny's head, which is exactly the
;;; thing we are trying to stop doing.
;;;
;;; So it lives here, declared, as a MIRROR. It is not authoritative —
;;; HeyU's copy is. When HeyU's rules change, change these numbers and
;;; say so in the commit. If a scoreboard verdict then flips, that is
;;; the point: it means the change moved somebody.

(defparameter *heyu-reveal-model*
  '(:min-score                   0.75
    :substantial-min-confidence  0.70
    :substantial-min-axes        4)
  "MIRROR of HeyU's reveal rules — authoritative copy is HeyU's.

:min-score 0.75 — Danny's ruling 2026-12-02, down from 0.80. Coverage
pricing (:prior-weight 1.0) costs every pair about 0.05, and the 0.80
bar had been calibrated against unshrunk scores, so holding it would
have made the system stricter than designed rather than more accurate.

:substantial-* — a MODEL of HeyU's substantial?/2, whose real
implementation we have not read. The guess: a twin must be known on at
least a few scored axes, at better than gate-grade confidence, before
it is introduced to anyone. This is the rule that holds beth_unsure
back: she scores 0.788, which clears 0.75 on our side, so if HeyU's
real predicate merely counts non-nil axes she would be introduced on
thirteen coin-flips. UNVERIFIED — the scoreboard marks that case so it
cannot be forgotten.")

(defun mirror (key) (getf *heyu-reveal-model* key))

(defun substantial-p (twin)
  "MIRROR of HeyU's substantial?/2 — see *heyu-reveal-model*. Counts
scored axes known at better than :substantial-min-confidence."
  (let ((scored (mapcar #'first lovemotion::*axes*))
        (n 0))
    (loop for av being the hash-values of (lovemotion:twin-axis-values twin)
          when (and (member (lovemotion:axis-value-axis-id av) scored)
                    (>= (lovemotion:axis-value-confidence av)
                        (mirror :substantial-min-confidence)))
            do (incf n))
    (>= n (mirror :substantial-min-axes))))

;;; ---------------------------------------------------------------------
;;; The cast — nineteen invented people
;;; ---------------------------------------------------------------------
;;;
;;; Two baselines, adam and beth, who are a good pair. Everyone else is
;;; one of them with EXACTLY ONE FIELD CHANGED, so that when a verdict
;;; moves you know precisely which engine behavior moved it. Plus cole
;;; and dana, a deliberately different good pair (two slow-burns, night
;;; owls, out all the time, no children, teetotal), and two near-empty
;;; twins to test thin coverage.
;;;
;;; These people are invented. The ids are bench ids and resolve to
;;; nobody. HeyU's copy of this cast mints ids with its own key, never
;;; the real salt, which is why a bench batch must never be written to
;;; the live twins/v1 prefix.

(defparameter +bench-observed-at+ 3900000000
  "Fixed timestamp — determinism. Not load-bearing for scoring.")

(defun av (axis-id value confidence provenance)
  (lovemotion:make-axis-value
   :axis-id axis-id :value value :confidence confidence
   :provenance provenance :observed-at +bench-observed-at+))

(defun bench-twin (name axes &key (confidence 0.85))
  "Build a twin from AXES, a flat plist of axis-id -> value. Work ethic
is :observed (an involuntary channel); everything else :inferred, which
is what HeyU's door survey actually produces. An axis whose value is
NIL is omitted — absent and present-but-nil are identical to the engine
(see axis-val), and omitting keeps the cast readable."
  (let ((twin (lovemotion:make-twin :id (format nil "tw_bench_~a" name))))
    (loop for (axis-id value) on axes by #'cddr
          when value
            do (setf (gethash axis-id (lovemotion:twin-axis-values twin))
                     (av axis-id value confidence
                         (if (eq axis-id :work-ethic) :observed :inferred))))
    twin))

(defparameter *adam*
  '(:work-ethic 0.80
    :chronotype 0.30 :home-vs-outside 0.50 :curiosity 0.80 :ambition 0.70
    :conflict-style :calm-dissect :attachment :secure
    :humor (:dry :playful)
    :family-plans :yes
    :substance-use :social :substance-boundary :social-ok)
  "Baseline. Early riser, balanced, curious, ambitious, talks things
through, securely attached, wants children, drinks socially.")

(defparameter *beth*
  '(:work-ethic 0.80
    :chronotype 0.35 :home-vs-outside 0.55 :curiosity 0.80 :ambition 0.65
    :conflict-style :calm-dissect :attachment :secure
    :humor (:dry :warm)
    :family-plans :yes
    :substance-use :social :substance-boundary :social-ok)
  "Baseline. Near-identical to adam but not a clone: humor overlaps
only partly, and three scalars differ slightly. adam x beth is the
reference good pair.")

(defparameter *cole*
  '(:work-ethic 0.80
    :chronotype 0.90 :home-vs-outside 0.90 :curiosity 0.70 :ambition 0.35
    :conflict-style :slow-burn :attachment :secure
    :humor (:absurd :dark)
    :family-plans :no
    :substance-use :none :substance-boundary :none-acceptable)
  "A good pair that looks nothing like adam and beth: night owl, out
every night, low ambition, goes quiet in a fight, no children,
teetotal. Deliberately vetoes against most of the cast — a self-
contained pair, which is the point.")

(defparameter *dana*
  '(:work-ethic 0.80
    :chronotype 0.85 :home-vs-outside 0.90 :curiosity 0.70 :ambition 0.40
    :conflict-style :slow-burn :attachment :secure
    :humor (:absurd :dry)
    :family-plans :no
    :substance-use :none :substance-boundary :none-acceptable)
  "cole's counterpart. Two slow-burns: the cell Danny ruled on
2026-12-01 (conflict-matrix v1, 0.20 -> 0.60).")

(defun variant (base &rest overrides)
  "BASE with OVERRIDES applied — the one-field-changed pattern."
  (let ((axes (copy-list base)))
    (loop for (axis-id value) on overrides by #'cddr
          do (setf (getf axes axis-id) value))
    axes))

(defparameter *cast*
  (list
   ;; --- the two reference good pairs -------------------------------
   (bench-twin "adam" *adam*)
   (bench-twin "beth" *beth*)
   (bench-twin "cole" *cole*)
   (bench-twin "dana" *dana*)
   ;; evan: adam with beth's sense of humor. A second plausible
   ;; partner for beth, to check the engine prefers the better fit.
   (bench-twin "evan" (variant *adam* :humor '(:dry :warm)))
   ;; --- one field changed, to exercise each veto -------------------
   (bench-twin "adam_allergic"    (variant *adam* :pet-allergy t))
   (bench-twin "beth_cat"         (variant *beth* :must-have-pet t))
   (bench-twin "beth_no_children" (variant *beth* :family-plans :no))
   (bench-twin "beth_drinks"      (variant *beth* :substance-use :regular))
   ;; --- one field changed, to exercise each matrix ------------------
   (bench-twin "adam_anxious"   (variant *adam* :attachment :anxious))
   (bench-twin "beth_avoidant"  (variant *beth* :attachment :avoidant))
   (bench-twin "adam_explodes"  (variant *adam* :conflict-style :avoid-explode))
   (bench-twin "beth_explodes"  (variant *beth* :conflict-style :avoid-explode))
   ;; --- one field changed, to exercise the gate ---------------------
   (bench-twin "beth_lowwork"   (variant *beth* :work-ethic 0.20))
   ;; --- scalars pushed apart ---------------------------------------
   (bench-twin "beth_opposite"  (variant *beth* :chronotype 0.65
                                               :home-vs-outside 0.45
                                               :curiosity 0.20
                                               :ambition 0.35))
   ;; --- confidence, not value: beth exactly, known only weakly -----
   (bench-twin "beth_unsure" *beth* :confidence 0.50)
   ;; --- beth again, byte for byte ----------------------------------
   ;; HeyU's cast calls this one beth_far and uses it to test a
   ;; DISTANCE filter. LoveMotion has no location axis and never will,
   ;; so on this side she is simply a clone, and her only job here is
   ;; to prove we score her identically to beth. Geography is HeyU's.
   (bench-twin "beth_far" *beth*)
   ;; --- almost nothing known ---------------------------------------
   (bench-twin "thin_1" '(:work-ethic 0.80 :conflict-style :calm-dissect))
   (bench-twin "thin_2" '(:work-ethic 0.80 :conflict-style :calm-dissect))
   ;; --- the adversarial two-axis pair ------------------------------
   ;; Known on exactly two LIGHT axes and identical on both, at the
   ;; highest confidence a real twin plausibly carries. This is the
   ;; worst case for coverage: perfect agreement on a little. It beat
   ;; cole+dana at every :prior-weight through 2.0, which is why the
   ;; floor exists and raising k did not work. Deliberately carries no
   ;; :work-ethic, so it is :unassessed and still pooled.
   (bench-twin "duo_a" '(:chronotype 0.50 :curiosity 0.70) :confidence 0.95)
   (bench-twin "duo_b" '(:chronotype 0.50 :curiosity 0.70) :confidence 0.95))
  "Nineteen invented people. Reconstructed 2026-12-04; scores verified
equal to HeyU's msgpack cast pair-for-pair.")

(defun find-twin (name)
  (let ((id (format nil "tw_bench_~a" name)))
    (or (find id *cast* :key #'lovemotion:twin-id :test #'string=)
        (error "No bench twin named ~a" name))))

;;; ---------------------------------------------------------------------
;;; Verdicts
;;; ---------------------------------------------------------------------

(defun verdict (name-a name-b &optional (config lovemotion:*default-config*))
  "What happens to this pair, end to end. Returns (values verdict score
detail), where verdict is one of:

  :ejected             a twin failed the eligibility gate; never pooled
  :veto                a dealbreaker fired; scored never, introduced never
  :no-evidence         no shared scored axis; not a match at all
  :below-coverage-floor  shares some axes, but fewer than
                       :min-shared-axes; not a match at any score
  :hold-low-score      scored, below HeyU's mirrored bar
  :hold-thin-evidence  clears the bar, but a twin is not `substantial?`
  :reveal              scored, clears the bar, both twins substantial"
  (let* ((a (find-twin name-a))
         (b (find-twin name-b))
         (ea (lovemotion:eligibility a config))
         (eb (lovemotion:eligibility b config)))
    (cond
      ((eq ea :ineligible) (values :ejected nil name-a))
      ((eq eb :ineligible) (values :ejected nil name-b))
      ((not (lovemotion::pair-compatible-p a b))
       (values :veto nil
               (loop for pred in lovemotion::*dealbreakers*
                     for label in '(:family-plans :pet :substance :sexual)
                     when (funcall pred a b) collect label)))
      (t
       (multiple-value-bind (score axis-scores) (lovemotion:score-pair a b config)
         (cond
           ((null axis-scores) (values :no-evidence nil nil))
           ((< (length axis-scores)
               (or (lovemotion::cfg config :min-shared-axes) 1))
            (values :below-coverage-floor score (length axis-scores)))
           ((< score (mirror :min-score))
            (values :hold-low-score score (length axis-scores)))
           ((not (and (substantial-p a) (substantial-p b)))
            (values :hold-thin-evidence score
                    (if (substantial-p a) name-b name-a)))
           (t (values :reveal score (length axis-scores)))))))))

;;; ---------------------------------------------------------------------
;;; The scoreboard
;;; ---------------------------------------------------------------------
;;;
;;; Each row: (pair-a pair-b expected "why this case exists").
;;; A row may be flagged :unruled — it asserts current behavior, but
;;; the behavior is a judgment call nobody has ruled on yet, so the
;;; report prints it as an open question instead of a silent pass.
;;;
;;; Expectations are VERDICTS, not decimals. Danny rules at the ordinal
;;; level; decimals live in config. So this file does not need
;;; re-blessing when a knob moves a score by 0.01 — only when a knob
;;; moves a PERSON, which is exactly when a human should look.

(defparameter *scoreboard*
  '(;; --- the pairs that should be introduced ----------------------
    ("adam" "beth" :reveal
     "The reference good pair. If this ever stops revealing, the engine
      is broken, not tuned.")
    ("cole" "dana" :reveal
     "Second good pair, nothing like the first: two slow-burns. Needs
      BOTH of Danny's 2026-12-01/02 rulings to pass — conflict-matrix
      v1 (0.20 -> 0.60) and the 0.75 bar. At the old 0.80 bar it
      scored 0.771 and was the single bench failure.")
    ("evan" "beth" :reveal
     "Humor overlap matters: evan is adam with beth's humor, and should
      score ABOVE adam x beth. Checks that the Jaccard axis still
      discriminates.")
    ("beth_far" "adam" :reveal
     "beth_far is beth byte-for-byte on every axis we carry. Must score
      exactly as adam x beth. HeyU uses her to test distance; we have
      no location axis, so this asserts the boundary holds.")

    ;; --- thin coverage must not impersonate a good match ----------
    ("thin_1" "thin_2" :below-coverage-floor
     "Two twins agreeing perfectly on their ONE shared axis. Before
      coverage pricing this scored 1.00 and topped the board; with
      :prior-weight 1.0 it fell to 0.724, below the bar but still a
      match; with :min-shared-axes 3 (2026-12-05) it is not a match at
      all. Three stages of the same argument.")
    ("thin_1" "beth" :below-coverage-floor
     "Same from the other side: one shared axis against a fully-known
      twin. Floor-rejected regardless of how well that one axis
      agrees, which is the point of a structural rule.")

    ("duo_a" "duo_b" :below-coverage-floor
     "THE case :min-shared-axes was raised for (Danny, 2026-12-05).
      Two axes, perfect agreement, confidence 0.95 — it scored 0.828
      at k=1.0 and cleared HeyU's bar on two axes. No :prior-weight
      can fix it: it outscores cole+dana at every k through 2.0, and
      k >= 2.5 separates them only by sinking cole+dana to 0.727,
      below the bar. If this ever reverts to a match, the floor has
      been lowered or bypassed.")

    ;; --- confidence, not value -------------------------------------
    ("adam" "beth_unsure" :hold-thin-evidence
     "beth_unsure IS beth, known only at confidence 0.50. She scores
      0.788 — she clears OUR bar, and is held back only by the
      mirrored substantial? rule. If HeyU's real predicate just counts
      non-nil axes, this pair is introduced on thirteen coin-flips.
      This row is the live reminder to verify that. See
      *heyu-reveal-model*.")

    ;; --- the four vetoes -------------------------------------------
    ("adam" "beth_no_children" :veto
     "Hard yes x hard no on :family-plans.")
    ("adam_allergic" "beth_cat" :veto
     "Pet allergy x must-have-pet. The cast's only pet clash — both
      directions are the same predicate.")
    ("adam" "beth_drinks" :veto
     "Regular use exceeds a :social-ok boundary.")
    ("cole" "beth" :veto
     "Two vetoes at once (children and substances), which is why cole
      and dana only match each other.")

    ;; --- the gate ---------------------------------------------------
    ("beth_lowwork" "adam" :ejected
     "Work ethic 0.20 at confidence 0.85 — a confident low read, so
      :ineligible and never pooled. NOTE: dormant in production, where
      HeyU derives no :work-ethic at all and nobody is ever ejected.
      The bench is the only place this path runs.")

    ;; --- the matrices ----------------------------------------------
    ("adam_explodes" "beth_explodes" :hold-low-score
     "Two avoid-explodes: the lowest conflict cell (0.15), carrying
      :mutual-detonation at :structural severity.")
    ("adam_anxious" "beth_avoidant" :hold-low-score
     "The classic pursue-withdraw trap (0.20). Must stay held even
      though the two are otherwise near-identical.")
    ("beth_opposite" "adam" :hold-low-score
     "Four scalars pushed apart, everything else identical. Checks the
      scalar axes can still sink a pair on their own.")

    ;; --- the mid-band attachment ruling (Danny, 2026-12-05) --------
    ;; Both of these were :unruled until 2026-12-05. The ruling:
    ;; the SCORES are right and these pairs should be introduced; the
    ;; defect was that the cells were MUTE. Attachment v1 annotates
    ;; them and moves no score, so both still reveal — but they now
    ;; say what they are. The finding codes are asserted in
    ;; CHECK-INVARIANTS, which is where this ruling actually bites.
    ("adam" "beth_avoidant" :reveal
     "Secure x avoidant, 0.60 cell, pair 0.765. Kept revealing because
      lowering it cannot be made to fit: the cell must fall to <= 0.50
      to hold this pair, against secure x disorganized at 0.45, which
      would say a secure partner paired with anxious, avoidant or
      disorganized is all much the same work. It also runs against the
      literature, where a secure partner buffers an insecure one. So
      it reveals, carrying :closeness-asymmetry.")
    ("adam_anxious" "beth" :reveal
     "Anxious x secure, 0.65 cell, pair 0.773. Same ruling, same
      arithmetic; carries :reassurance-load."))
  "The scoreboard. Ordinal expectations over named cases.")

;;; ---------------------------------------------------------------------
;;; Structural invariants — true of every match, not of one pair
;;; ---------------------------------------------------------------------

(defun check-invariants (payload)
  "Returns a list of failure strings; empty means all held."
  (let ((failures '())
        (matches (getf payload :matches)))
    (flet ((fail (fmt &rest args) (push (apply #'format nil fmt args) failures)))
      ;; Every match ships at least one finding, and never more than the
      ;; configured maximum. A blank maintenance schedule is a lie.
      (dolist (m matches)
        (let ((n (length (getf m :findings))))
          (when (zerop n)
            (fail "match ~a x ~a ships zero findings"
                  (getf m :twin-a) (getf m :twin-b)))
          (when (> n (lovemotion::cfg lovemotion:*default-config* :max-findings))
            (fail "match ~a x ~a ships ~d findings, over the cap"
                  (getf m :twin-a) (getf m :twin-b) n))))
      ;; Canonical pair ordering at the single write site.
      (dolist (m matches)
        (unless (string< (getf m :twin-a) (getf m :twin-b))
          (fail "pair out of canonical order: ~a, ~a"
                (getf m :twin-a) (getf m :twin-b))))
      ;; Sorted by score, descending.
      (loop for (m1 m2) on matches
            while m2
            do (when (< (getf m1 :score) (getf m2 :score))
                 (fail "matches not sorted by score")))
      ;; The ejected twin appears in no match at all.
      (let ((ejected "tw_bench_beth_lowwork"))
        (when (find-if (lambda (m) (or (string= (getf m :twin-a) ejected)
                                       (string= (getf m :twin-b) ejected)))
                       matches)
          (fail "~a was ejected by the gate but appears in a match" ejected)))
      ;; Specific findings must still fire on the pairs that earned them.
      (dolist (spec '(("tw_bench_adam_explodes" "tw_bench_beth_explodes"
                       :mutual-detonation)
                      ("tw_bench_adam_anxious" "tw_bench_beth_avoidant"
                       :pursue-withdraw)
                      ("tw_bench_cole" "tw_bench_dana" :quiet-cold-war)
                      ;; attachment v1's mid band (Danny, 2026-12-05).
                      ;; These two pairs are REVEALED, so the code is
                      ;; the only thing standing between HeyU and
                      ;; describing a real dynamic as routine upkeep.
                      ;; If either reverts to :maintenance, the
                      ;; annotation has been lost.
                      ("tw_bench_adam" "tw_bench_beth_avoidant"
                       :closeness-asymmetry)
                      ("tw_bench_adam_anxious" "tw_bench_beth"
                       :reassurance-load)))
        (destructuring-bind (id-a id-b code) spec
          (let ((m (find-if (lambda (m)
                              (and (member (getf m :twin-a) (list id-a id-b)
                                           :test #'string=)
                                   (member (getf m :twin-b) (list id-a id-b)
                                           :test #'string=)))
                            matches)))
            (cond ((null m) (fail "no match row for ~a x ~a" id-a id-b))
                  ((not (find code (getf m :findings)
                              :key (lambda (f) (getf f :code))))
                   (fail "~a x ~a lost its ~(~a~) finding" id-a id-b code)))))))
    (nreverse failures)))

;;; ---------------------------------------------------------------------
;;; Run it
;;; ---------------------------------------------------------------------

(defun expected-verdict (expected)
  (if (listp expected) (first expected) expected))

(defun unruled-p (expected)
  (and (listp expected) (member :unruled expected)))

(defun bench-report (&key (stream *standard-output*)
                          (config lovemotion:*default-config*))
  "Run the scoreboard. Returns T if every ruled expectation held.
Prints a line per case; failures and open questions are called out."
  (let ((passed 0) (failed '()) (unruled '()))
    (format stream "~&== LoveMotion bench ==~%")
    (format stream "cast ~d invented people | bar ~,2f (mirror of HeyU) | k ~a~%~%"
            (length *cast*) (mirror :min-score)
            (lovemotion::cfg config :prior-weight))
    (dolist (row *scoreboard*)
      (destructuring-bind (name-a name-b expected why) row
        (declare (ignorable why))
        (multiple-value-bind (got score detail) (verdict name-a name-b config)
          (let* ((want (expected-verdict expected))
                 (ok (eq got want)))
            (cond ((and ok (unruled-p expected))
                   (incf passed)
                   (push (list name-a name-b got score) unruled))
                  (ok (incf passed))
                  (t (push (list name-a name-b want got score detail) failed)))
            ;; One status string, computed here. A nested ~:[ consumes a
            ;; different number of arguments per branch, which silently
            ;; shifts every later directive on the failing line only —
            ;; i.e. exactly when you need to read it.
            (format stream "~a  ~22a x ~22a ~(~a~)~@[ ~,3f~]~@[  ~a~]~%"
                    (cond ((not ok) "FAIL")
                          ((unruled-p expected) "  ? ")
                          (t " ok "))
                    name-a name-b got score
                    (when (eq got :veto) detail))))))
    ;; Structural invariants over a full run of the whole cast.
    (let* ((payload (lovemotion:run-matching *cast* :config config
                                                    :run-id "bench"))
           (invariant-failures (check-invariants payload)))
      (format stream "~%pool ~d of ~d (one ejected by the gate) | ~d matches~%"
              (getf payload :pool-size) (length *cast*)
              (length (getf payload :matches)))
      (if invariant-failures
          (progn
            (format stream "~%INVARIANTS BROKEN:~%")
            (dolist (f invariant-failures) (format stream "  - ~a~%" f)))
          (format stream "invariants: all held~%"))
      (when unruled
        (format stream "~%~d open ordinal question~:p — current behavior asserted,~%~
                        nobody has ruled on it (see *scoreboard*):~%" (length unruled))
        (dolist (u unruled)
          (format stream "  ~a x ~a -> ~(~a~) at ~,3f~%"
                  (first u) (second u) (third u) (fourth u))))
      (when failed
        (format stream "~%~d FAILURE~:p:~%" (length failed))
        (dolist (f failed)
          (destructuring-bind (a b want got score detail) f
            (format stream "  ~a x ~a: expected ~(~a~), got ~(~a~)~@[ at ~,3f~]~@[ ~a~]~%"
                    a b want got score detail))))
      (format stream "~%~d/~d cases~@[, ~d invariant failure~:p~]~%"
              passed (length *scoreboard*)
              (and invariant-failures (length invariant-failures)))
      (and (null failed) (null invariant-failures)))))

(defun bench-test ()
  "CI entry point. T if the scoreboard and the invariants all hold."
  (bench-report))
