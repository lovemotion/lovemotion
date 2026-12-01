;;;; golden.lisp
;;;;
;;;; Golden test for the v0 pipeline. The payload below was produced by
;;;; (lovemotion:smoke-test) on 2026-07-02 and blessed as canonical.
;;;; Any behavior change in the engine must either preserve this payload
;;;; bit-for-bit or consciously re-bless it.
;;;;
;;;; Run: (asdf:test-system :lovemotion)
;;;;
;;;; No test framework on purpose: the contract is one `equal` over one
;;;; s-expression. Floats compare exactly — the pipeline is deterministic
;;;; and the literals below are SBCL's own round-trip printing.

(defpackage :lovemotion-test
  (:use :cl)
  (:export #:golden-test #:+golden-payload+ #:+golden-payload-mixed+
           #:+golden-payload-dealbreakers+ #:+golden-payload-slow-burn+))

(in-package :lovemotion-test)

(defparameter +golden-payload+
  '(:contract-version 1
    :run-id "run-local-0"
    :matrix-versions (:conflict-style 1 :attachment 0)
    :pool-size 2
    :matches
    ((:twin-a "tw_alpha" :twin-b "tw_bravo" :score 0.7472222
      :findings
      ((:axis :humor :code :maintenance :detail 0.5 :severity :watch)
       (:axis :attachment :code :maintenance :detail 0.65 :severity :watch)
       (:axis :conflict-style :code :asymmetric-pairing
        :detail (:direct-loud :calm-dissect) :severity :watch)))))
  "Blessed 2026-07-02; re-blessed 2026-12-01 for coverage pricing
\(:prior-weight 1.0) and conflict-matrix v1.
Pool: alpha, bravo (charlie gated on work ethic 0.20 < floor 0.40).
Composite 0.7472222 = (6.225 + 1.0 x 0.5) / (8.0 + 1.0): the same 6.225
of evidence over the same 8.0 of weight as the 2026-07-02 blessing,
now shrunk toward the 0.5 prior by one unit of pseudo-evidence. These
fixtures are 1.0-confidence and share all seven axes, so this is the
mildest the shrinkage ever gets — a ~0.03 haircut on a fully-evidenced
pair.
Findings are bit-for-bit unchanged: shrinkage moves the composite, not
the per-axis scores the findings rank on. The matrix bump is invisible
here — alpha x bravo is direct-loud x calm-dissect (0.80), a cell v1
does not touch.")

(defparameter +golden-payload-mixed+
  '(:contract-version 1
    :run-id "run-local-mixed-0"
    :matrix-versions (:conflict-style 1 :attachment 0)
    :pool-size 4
    :matches
    ((:twin-a "tw_foxtrot" :twin-b "tw_golf" :score 0.77692306
      :findings
      ((:axis :attachment :code :maintenance :detail 0.9 :severity :watch)
       (:axis :chronotype :code :maintenance :detail 0.9 :severity :watch)))
     (:twin-a "tw_delta" :twin-b "tw_echo" :score 0.7325581
      :findings
      ((:axis :humor :code :low-band :detail 0.25 :severity :attention)
       (:axis :conflict-style :code :maintenance :detail 0.6
        :severity :watch)))
     (:twin-a "tw_delta" :twin-b "tw_foxtrot" :score 0.725
      :findings
      ((:axis :chronotype :code :maintenance :detail 0.8 :severity :watch)
       (:axis :attachment :code :maintenance :detail 0.9 :severity :watch)))
     (:twin-a "tw_echo" :twin-b "tw_foxtrot" :score 0.7229508
      :findings
      ((:axis :chronotype :code :maintenance :detail 0.7 :severity :watch)
       (:axis :attachment :code :maintenance :detail 0.9 :severity :watch)))))
  "Blessed 2026-07-03; re-blessed 2026-07-12 (the pool product call:
the gate ejects :ineligible, admits :unassessed) and again 2026-12-01
for coverage pricing. THIS PAYLOAD IS THE REGRESSION TEST FOR THAT
CHANGE, because the thing the previous blessing documented as a known
defect is now visibly repaired:

  evidence weight   pair               was      now     rank
       5.45         delta x echo     0.7752   0.7326   4th -> 2nd
       2.25         foxtrot x golf   0.9000   0.7769   1st -> 1st
       2.05         echo x foxtrot   0.8317   0.7230   3rd -> 4th
       1.80         delta x foxtrot  0.8500   0.7250   2nd -> 3rd

Data-rich delta x echo (every axis shared, confidence-discounted to
5.45 of weight) used to be LAST, outscored by all three of foxtrot's
thin-overlap pairs; it now sits second, ahead of both. Each score is
(evidence + 0.5) / (weight + 1.0) over the same evidence as before.

Not fully repaired, and deliberately recorded as such: foxtrot x golf
still ranks first on 2.25 of weight, because its axes agree at 0.9 and
one unit of prior cannot overcome that. Coverage is now PRICED, not
decisive. Pushing further is a bigger lever (per-pair confidence in the
payload, or a coverage floor) and stays on the v2 pile.

Everything else is unchanged and still covered: an :unassessed
ADMISSION (foxtrot), a dealbreaker veto (golf vs both :yes twins, but
not vs foxtrot, whose family-plans is unobserved), a :low-band finding
outranking its own :maintenance finding on the same axis (humor 0.25),
and an :attention sorting before a :watch.")

(defparameter +golden-payload-dealbreakers+
  '(:contract-version 1
    :run-id "run-local-dealbreakers-0"
    :matrix-versions (:conflict-style 1 :attachment 0)
    :pool-size 4
    :matches
    ((:twin-a "tw_india" :twin-b "tw_kilo" :score 0.9111111
      :findings
      ((:axis :attachment :code :maintenance :detail 0.9 :severity :watch)
       (:axis :conflict-style :code :maintenance :detail 0.9
        :severity :watch)))
     (:twin-a "tw_hotel" :twin-b "tw_juliet" :score 0.9111111
      :findings
      ((:axis :attachment :code :maintenance :detail 0.9 :severity :watch)
       (:axis :conflict-style :code :maintenance :detail 0.9
        :severity :watch)))))
  "Blessed 2026-07-03; re-blessed 2026-12-01 for coverage pricing.
Stage-2 coverage: all four twins share identical scoring axes
\(surviving pairs composite to (7.7 + 0.5) / (8.0 + 1.0) = 0.9111111),
so the only signal is which pairs exist. Four of six pairs veto — hotel
x india and hotel x kilo and india x juliet on substance use exceeding
a stated boundary (three distinct rank configurations), juliet x kilo
on a sexual requirement hitting a hard limit. Missing dealbreaker data
never vetoes: hotel and india carry no sexual axes at all yet match
freely. Dealbreakers are orthogonal to scoring, so the veto set is
bit-for-bit unchanged by both 2026-12-01 edits.")

(defparameter +golden-payload-slow-burn+
  '(:contract-version 1
    :run-id "run-local-slow-burn-0"
    :matrix-versions (:conflict-style 1 :attachment 0)
    :pool-size 2
    :matches
    ((:twin-a "tw_lima" :twin-b "tw_mike" :score 0.8611111
      :findings
      ((:axis :conflict-style :code :quiet-cold-war
        :detail (:slow-burn :slow-burn) :severity :attention)
       (:axis :attachment :code :maintenance :detail 0.9
        :severity :watch)))))
  "Blessed 2026-12-01 with conflict-matrix v1. Pins the one cell v1
changed, slow-burn x slow-burn 0.20 -> 0.60 (Danny's ruling that the
HeyU bench is right about cole + dana).

The twins are identical on every axis, so the arithmetic is a direct
readout of that cell and nothing else:
  six axes at 1.0 (chronotype, home, ambition, humor, curiosity ... )
  + attachment secure x secure 0.90 x 1.5
  + conflict slow-burn x slow-burn 0.60 x 1.5
  = 7.25 evidence over 8.0 weight
  -> (7.25 + 1.0 x 0.5) / (8.0 + 1.0) = 0.8611111
Change the cell and this golden breaks with the new value in hand.

It also pins the half of the ruling that is NOT about the score: the
:quiet-cold-war finding is RETAINED at :attention and still sorts
ahead of the attachment :maintenance item. Two slow-burns are now
matchable, and the maintenance schedule still says out loud that
nobody in this pair will raise the hard thing first.")

(defun first-difference (a b &optional (path '()))
  "Walk two trees; return the path and differing leaves, or NIL if equal."
  (cond ((equal a b) nil)
        ((and (consp a) (consp b))
         (or (first-difference (car a) (car b) (cons :car path))
             (first-difference (cdr a) (cdr b) (cons :cdr path))))
        (t (list :path (reverse path) :expected a :got b))))

(defun check-golden (label payload blessed)
  (cond ((equal payload blessed)
         (format t "~&GOLDEN-TEST-OK (~a)~%" label)
         t)
        (t
         (format t "~&GOLDEN-TEST-FAILED (~a)~%first difference: ~s~%~
                    full payload:~%~s~%"
                 label (first-difference blessed payload) payload)
         nil)))

(defun golden-test ()
  ;; No short-circuit: report both verdicts even when the first fails.
  (let ((base (check-golden "base"
                            (lovemotion:run-matching lovemotion:*fixture-twins*)
                            +golden-payload+))
        (mixed (check-golden "mixed-confidence"
                             (lovemotion:run-matching
                              lovemotion:*fixture-twins-mixed*
                              :run-id "run-local-mixed-0")
                             +golden-payload-mixed+))
        (dealbreakers (check-golden "dealbreakers"
                                    (lovemotion:run-matching
                                     lovemotion:*fixture-twins-dealbreakers*
                                     :run-id "run-local-dealbreakers-0")
                                    +golden-payload-dealbreakers+))
        (slow-burn (check-golden "slow-burn"
                                 (lovemotion:run-matching
                                  lovemotion:*fixture-twins-slow-burn*
                                  :run-id "run-local-slow-burn-0")
                                 +golden-payload-slow-burn+)))
    (and base mixed dealbreakers slow-burn)))
