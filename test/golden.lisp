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
           #:+golden-payload-dealbreakers+))

(in-package :lovemotion-test)

(defparameter +golden-payload+
  '(:contract-version 1
    :run-id "run-local-0"
    :matrix-versions (:conflict-style 0 :attachment 0)
    :pool-size 2
    :matches
    ((:twin-a "tw_alpha" :twin-b "tw_bravo" :score 0.778125
      :findings
      ((:axis :humor :code :maintenance :detail 0.5 :severity :watch)
       (:axis :attachment :code :maintenance :detail 0.65 :severity :watch)
       (:axis :conflict-style :code :asymmetric-pairing
        :detail (:direct-loud :calm-dissect) :severity :watch)))))
  "Blessed 2026-07-02 from the v0 smoke-test.
Pool: alpha, bravo (charlie gated on work ethic 0.20 < floor 0.40).
Composite 0.778125 = 6.225 / 8.0 total weight.
Findings: humor 0.5 and attachment 0.65 are the two relative-weakest
axes (universal maintenance rule); direct-loud x calm-dissect carries
the :asymmetric-pairing cell annotation. All :watch — no low-band
(humor 0.5 is not < 0.50) and no :attention/:structural cells hit.")

(defparameter +golden-payload-mixed+
  '(:contract-version 1
    :run-id "run-local-mixed-0"
    :matrix-versions (:conflict-style 0 :attachment 0)
    :pool-size 4
    :matches
    ((:twin-a "tw_foxtrot" :twin-b "tw_golf" :score 0.8999999
      :findings
      ((:axis :attachment :code :maintenance :detail 0.9 :severity :watch)
       (:axis :chronotype :code :maintenance :detail 0.9 :severity :watch)))
     (:twin-a "tw_delta" :twin-b "tw_foxtrot" :score 0.85
      :findings
      ((:axis :chronotype :code :maintenance :detail 0.8 :severity :watch)
       (:axis :attachment :code :maintenance :detail 0.9 :severity :watch)))
     (:twin-a "tw_echo" :twin-b "tw_foxtrot" :score 0.8317073
      :findings
      ((:axis :chronotype :code :maintenance :detail 0.7 :severity :watch)
       (:axis :attachment :code :maintenance :detail 0.9 :severity :watch)))
     (:twin-a "tw_delta" :twin-b "tw_echo" :score 0.7752293
      :findings
      ((:axis :humor :code :low-band :detail 0.25 :severity :attention)
       (:axis :conflict-style :code :maintenance :detail 0.6
        :severity :watch)))))
  "Blessed 2026-07-03 from smoke-test-mixed; re-blessed 2026-07-12 for
the pool product call (the gate ejects :ineligible, admits :unassessed
— Danny, forced by run 1 where every real twin arrived unassessed).
Covers what the 1.0-confidence golden twins can't: confidence-discounted
weights (delta x echo 0.7752293 = 4.225 / 5.45, every axis weight
multiplied by min(confA, confB) — bit-for-bit unchanged from the
2026-07-03 blessing), an :unassessed ADMISSION (foxtrot: work ethic
0.20 under the floor but confidence 0.50 < gate-min-confidence — noise,
so it matches on partial data rather than being excluded), a
dealbreaker veto (golf: family-plans :no against both :yes twins, but
not against foxtrot, whose family-plans is unobserved — missing data
never vetoes), a :low-band finding outranking its own :maintenance
finding on the same axis (humor 0.25), an :attention finding sorting
before a :watch, and the sparse-coverage consequence made visible:
foxtrot's thin-overlap pairs OUTSCORE data-rich delta x echo because
the composite is a weighted mean over shared observed axes only —
coverage is not priced in (v2 pile: Life Force composite).")

(defparameter +golden-payload-dealbreakers+
  '(:contract-version 1
    :run-id "run-local-dealbreakers-0"
    :matrix-versions (:conflict-style 0 :attachment 0)
    :pool-size 4
    :matches
    ((:twin-a "tw_india" :twin-b "tw_kilo" :score 0.9625
      :findings
      ((:axis :attachment :code :maintenance :detail 0.9 :severity :watch)
       (:axis :conflict-style :code :maintenance :detail 0.9
        :severity :watch)))
     (:twin-a "tw_hotel" :twin-b "tw_juliet" :score 0.9625
      :findings
      ((:axis :attachment :code :maintenance :detail 0.9 :severity :watch)
       (:axis :conflict-style :code :maintenance :detail 0.9
        :severity :watch)))))
  "Blessed 2026-07-03. Stage-2 coverage: all four twins share identical
scoring axes (surviving pairs composite to 7.7/8 = 0.9625), so the only
signal is which pairs exist. Four of six pairs veto — hotel x india and
hotel x kilo and india x juliet on substance use exceeding a stated
boundary (three distinct rank configurations), juliet x kilo on a
sexual requirement hitting a hard limit. Missing dealbreaker data never
vetoes: hotel and india carry no sexual axes at all yet match freely.")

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
                                    +golden-payload-dealbreakers+)))
    (and base mixed dealbreakers)))
