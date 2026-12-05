;;;; cohort.lisp — synthetic cohorts for the clean room.
;;;;
;;;; The bench (test/bench.lisp) asks "did the engine change its mind
;;;; about anybody?" over nineteen hand-built people. It cannot answer
;;;; "what does this engine DO to a population?" — whether good pairs
;;;; rise, whether thin pairs stay down, where the scores actually pile
;;;; up, which findings ever fire. That needs volume.
;;;;
;;;; So: invented people, by the hundred, deterministically.
;;;;
;;;; THESE PEOPLE DO NOT EXIST. Ids are minted `tw_lab_<seed>_<n>`, so a
;;;; lab twin is recognizable on sight and could never be mistaken for
;;;; one of HeyU's (`tw_` + HMAC). Nothing here depends on
;;;; lovemotion/transport, so nothing here can be shipped anywhere.
;;;;
;;;; Determinism: one explicit linear congruential generator, seeded per
;;;; cohort. A seed reproduces a cohort exactly, forever, on any SBCL —
;;;; no reliance on CL:RANDOM, whose state is implementation-defined. So
;;;; a surprising distribution can be handed to a future session as a
;;;; number, not a data file.
;;;;
;;;; Realism, and its limits: real people cluster. Seven independent
;;;; uniform draws would produce a cohort with almost no good pairs in
;;;; it and a score distribution shaped by nothing but the arithmetic.
;;;; So twins are drawn from ARCHETYPES — a latent type, then jitter —
;;;; which is a crude stand-in for the correlations real traits have.
;;;; It is enough to ask whether the engine ranks sensibly. It is NOT
;;;; evidence about real couples, and no tuning decision should rest on
;;;; the archetype centers below, which are invented, not measured.

(defpackage :lovemotion.cohort
  (:use :cl)
  (:export #:make-cohort
           #:cohort-report
           #:*archetypes*
           #:*coverage-mix*
           ;; cohort-diff.lisp — the tuning instrument
           #:cohort-diff
           #:cohort-diff-cli
           #:make-arm
           #:tweak
           #:scenario
           #:scenario-names
           #:*scenarios*))

(in-package :lovemotion.cohort)

;;; ---------------------------------------------------------------------
;;; Deterministic RNG — explicit, portable, boring
;;; ---------------------------------------------------------------------

(defstruct (rng (:constructor %make-rng (state)))
  (state 0 :type (unsigned-byte 64)))

(defun make-prng (seed)
  ;; Any nonzero start; the multiplier/increment are Knuth's MMIX LCG.
  (%make-rng (logand (+ (* (1+ seed) 6364136223846793005) 1442695040888963407)
                     #xFFFFFFFFFFFFFFFF)))

(defun next (rng)
  "Next 32 bits. High bits only — an LCG's low bits are notoriously
non-random, and the whole point here is a defensible distribution."
  (setf (rng-state rng)
        (logand (+ (* (rng-state rng) 6364136223846793005) 1442695040888963407)
                #xFFFFFFFFFFFFFFFF))
  (ldb (byte 32 32) (rng-state rng)))

(defun unit (rng)
  "Uniform in [0,1)."
  (/ (float (next rng) 1.0) 4294967296.0))

(defun between (rng lo hi)
  (+ lo (* (- hi lo) (unit rng))))

(defun bell (rng mean spread)
  "Sum of three uniforms — a cheap, bounded, bell-ish deviate. Clamped
to [0,1] because every scalar axis is defined there."
  (let ((v (+ mean (* spread (- (/ (+ (unit rng) (unit rng) (unit rng)) 3.0)
                                0.5)
                      2.0))))
    (max 0.0 (min 1.0 v))))

(defun pick (rng choices)
  "Weighted pick from ((value . weight) ...)."
  (let* ((total (reduce #'+ choices :key #'cdr))
         (roll (* total (unit rng))))
    (loop for (value . weight) in choices
          do (decf roll weight)
          when (<= roll 0) return value
          finally (return (car (first (last choices)))))))

(defun chance (rng p)
  (< (unit rng) p))

(defun sample (rng list n)
  "N distinct items from LIST, order-stable."
  (let ((pool (copy-list list)) (out '()))
    (dotimes (i (min n (length list)))
      (let ((j (mod (next rng) (length pool))))
        (push (nth j pool) out)
        (setf pool (append (subseq pool 0 j) (subseq pool (1+ j))))))
    (nreverse out)))

;;; ---------------------------------------------------------------------
;;; Archetypes — invented centers, NOT measured population data
;;; ---------------------------------------------------------------------

(defparameter *archetypes*
  '((:early-striver
     :chronotype 0.20 :home-vs-outside 0.45 :curiosity 0.75 :ambition 0.85
     :conflict ((:calm-dissect . 5) (:direct-loud . 2) (:slow-burn . 2)
                (:avoid-explode . 1))
     :attachment ((:secure . 6) (:anxious . 2) (:avoidant . 2))
     :humor (:dry :wry :warm :precise))
    (:night-owl-social
     :chronotype 0.85 :home-vs-outside 0.85 :curiosity 0.60 :ambition 0.50
     :conflict ((:direct-loud . 5) (:calm-dissect . 2) (:avoid-explode . 2)
                (:slow-burn . 1))
     :attachment ((:secure . 4) (:anxious . 3) (:avoidant . 2)
                  (:disorganized . 1))
     :humor (:absurd :dark :playful :loud))
    (:homebody-quiet
     :chronotype 0.40 :home-vs-outside 0.15 :curiosity 0.55 :ambition 0.40
     :conflict ((:slow-burn . 5) (:calm-dissect . 3) (:avoid-explode . 2))
     :attachment ((:avoidant . 4) (:secure . 4) (:anxious . 2))
     :humor (:dry :warm :gentle :deadpan))
    (:curious-wanderer
     :chronotype 0.60 :home-vs-outside 0.70 :curiosity 0.95 :ambition 0.60
     :conflict ((:calm-dissect . 5) (:direct-loud . 3) (:slow-burn . 2))
     :attachment ((:secure . 5) (:anxious . 3) (:avoidant . 2))
     :humor (:absurd :witty :playful :wordplay))
    (:steady-anchor
     :chronotype 0.30 :home-vs-outside 0.35 :curiosity 0.45 :ambition 0.55
     :conflict ((:calm-dissect . 6) (:slow-burn . 3) (:direct-loud . 1))
     :attachment ((:secure . 7) (:avoidant . 2) (:anxious . 1))
     :humor (:warm :gentle :dry :self-deprecating))
    (:volatile-intense
     :chronotype 0.70 :home-vs-outside 0.60 :curiosity 0.70 :ambition 0.70
     :conflict ((:avoid-explode . 4) (:direct-loud . 4) (:slow-burn . 2))
     :attachment ((:anxious . 4) (:disorganized . 3) (:avoidant . 2)
                  (:secure . 1))
     :humor (:dark :absurd :biting :loud)))
  "Six invented latent types. Scalar fields are CENTERS, jittered per
twin. Categorical fields are weighted distributions. Humor is a tag pool
to draw from. None of this is measured — it exists so that a cohort has
plausible internal structure instead of uniform noise.")

(defparameter *coverage-mix*
  '((:surveyed . 35)   ; all seven axes + dealbreakers, confident
    (:partial  . 35)   ; four or five axes, middling confidence
    (:thin     . 20)   ; one or two axes
    (:fresh    . 10))  ; barely known — the shape of the real July pool
  "How much is KNOWN about each twin. This, not the trait values, is
what the engine's coverage pricing actually responds to, so it is the
knob that matters most when reading a distribution.")

(defparameter *coverage-profiles*
  '((:surveyed :axes (6 . 7) :confidence (0.75 . 0.95) :dealbreakers 0.95)
    (:partial  :axes (3 . 5) :confidence (0.55 . 0.80) :dealbreakers 0.70)
    (:thin     :axes (1 . 2) :confidence (0.35 . 0.65) :dealbreakers 0.30)
    (:fresh    :axes (0 . 1) :confidence (0.15 . 0.40) :dealbreakers 0.10))
  "Per tier: how many of the seven scored axes are observed (an
inclusive RANGE — a fixed count per tier produces an implausibly lumpy
cohort, with nobody known on 3, 4 or 6 axes), the confidence band they
arrive at, and the chance each dealbreaker axis is known at all.

Missing dealbreaker data never vetoes, which is why a thin twin is
permissive, not safe. A :fresh twin may land on ZERO scored axes, which
exercises the no-evidence guard: it shares nothing, so it is not a
match with anybody rather than a match with no findings.")

(defparameter *scored-axes*
  '(:chronotype :home-vs-outside :curiosity :ambition
    :conflict-style :attachment :humor))

;;; ---------------------------------------------------------------------
;;; One twin
;;; ---------------------------------------------------------------------

(defun put (twin axis-id value confidence provenance)
  (setf (gethash axis-id (lovemotion:twin-axis-values twin))
        (lovemotion:make-axis-value
         :axis-id axis-id :value value
         :confidence (float confidence 1.0)
         :provenance provenance
         :observed-at (get-universal-time))))

(defun make-lab-twin (rng id archetype tier)
  (let* ((arch (cdr (assoc archetype *archetypes*)))
         (profile (cdr (assoc tier *coverage-profiles*)))
         (axis-range (getf profile :axes))
         (n-axes (+ (car axis-range)
                    (mod (next rng) (1+ (- (cdr axis-range)
                                           (car axis-range))))))
         (band (getf profile :confidence))
         (db-chance (getf profile :dealbreakers))
         (twin (lovemotion:make-twin :id id))
         ;; Which of the seven this twin happens to be known on. Always
         ;; a random subset: HeyU's coverage is driven by what somebody
         ;; answered, not by which axes matter.
         (known (sample rng *scored-axes* n-axes)))
    (flet ((conf () (between rng (car band) (cdr band))))
      (dolist (axis-id known)
        (case axis-id
          ((:chronotype :home-vs-outside :curiosity :ambition)
           (put twin axis-id (bell rng (getf arch axis-id) 0.35)
                (conf) :inferred))
          (:conflict-style
           (put twin axis-id (pick rng (getf arch :conflict))
                (conf) :inferred))
          (:attachment
           (put twin axis-id (pick rng (getf arch :attachment))
                (conf) :inferred))
          (:humor
           (put twin axis-id (sample rng (getf arch :humor)
                                     (if (chance rng 0.5) 2 3))
                (conf) :inferred))))
      ;; Work ethic — the gate axis. :observed, because the whole
      ;; involuntary-channels thesis is that it is inferred from
      ;; behavior rather than asked. A small slice is genuinely low AND
      ;; confidently known, which is the only way anyone is ever
      ;; ejected; a slice is known too weakly to act on (:unassessed).
      (when (chance rng db-chance)
        (put twin :work-ethic
             (if (chance rng 0.10) (between rng 0.05 0.38)
                 (between rng 0.45 0.95))
             (if (chance rng 0.25) (between rng 0.40 0.69) ; -> :unassessed
                 (between rng 0.70 0.95))
             :observed))
      ;; Dealbreaker axes. Each is known independently — partial
      ;; knowledge is the normal case, and missing never vetoes.
      (when (chance rng db-chance)
        (put twin :family-plans
             (pick rng '((:yes . 45) (:no . 30) (:open . 25)))
             (conf) :self-reported))
      (when (chance rng db-chance)
        (put twin :pet-allergy (chance rng 0.12) (conf) :self-reported))
      (when (chance rng db-chance)
        (put twin :must-have-pet (chance rng 0.25) (conf) :self-reported))
      (when (chance rng db-chance)
        (put twin :substance-use
             (pick rng '((:none . 20) (:social . 60) (:regular . 20)))
             (conf) :self-reported))
      (when (chance rng db-chance)
        (put twin :substance-boundary
             (pick rng '((:none-acceptable . 15) (:social-ok . 60)
                         (:no-limit . 25)))
             (conf) :self-reported))
      ;; :sexual-requirements / :sexual-limits are deliberately absent.
      ;; HeyU does not derive them and has never sent them; generating
      ;; them would be inventing a data path that does not exist.
      twin)))

(defun make-cohort (&key (size 200) (seed 1)
                         (mix *coverage-mix*)
                         (archetypes (mapcar #'first *archetypes*)))
  "SIZE invented twins, reproducible from SEED alone. Returns the list."
  (let ((rng (make-prng seed))
        (tiers (mapcar (lambda (c) (cons (car c) (cdr c))) mix)))
    (loop for i from 1 to size
          collect (make-lab-twin
                   rng
                   (format nil "tw_lab_~4,'0d_~4,'0d" seed i)
                   (nth (mod (next rng) (length archetypes)) archetypes)
                   (pick rng tiers)))))

;;; ---------------------------------------------------------------------
;;; Reading a population
;;; ---------------------------------------------------------------------

(defun percentile (sorted p)
  (if (null sorted)
      0.0
      (elt sorted (min (1- (length sorted))
                       (floor (* p (length sorted)))))))

(defun histogram (stream scores lo hi step)
  (let* ((buckets (ceiling (- hi lo) step))
         (counts (make-array buckets :initial-element 0))
         (peak 0))
    (dolist (s scores)
      (let ((b (min (1- buckets) (max 0 (floor (- s lo) step)))))
        (incf (aref counts b))))
    (setf peak (reduce #'max counts))
    (dotimes (b buckets)
      (let ((n (aref counts b)))
        (format stream "  ~,2f-~,2f ~5d ~a~%"
                (+ lo (* b step)) (+ lo (* (1+ b) step)) n
                (make-string (if (zerop peak) 0
                                 (round (* 48 (/ n peak))))
                             :initial-element #\#))))))

(defun cohort-report (&key (size 200) (seed 1) (stream *standard-output*)
                           (config lovemotion:*default-config*)
                           (bar 0.75) (top 10))
  "Generate a cohort, run the engine over it, and describe what came
out. Nothing is written anywhere and nothing is shipped."
  (let* ((twins (make-cohort :size size :seed seed))
         (start (get-internal-real-time))
         (payload (lovemotion:run-matching
                   twins :config config
                   :run-id (format nil "lab-~d-~d" seed size)))
         (elapsed (/ (- (get-internal-real-time) start)
                     internal-time-units-per-second))
         (matches (getf payload :matches))
         (scores (sort (mapcar (lambda (m) (getf m :score)) matches) #'<)))
    (format stream "~&== LoveMotion lab cohort ==~%")
    (format stream "~d invented twins, seed ~d | k ~a, bar ~,2f | ~,1fs~%~%"
            size seed (lovemotion::cfg config :prior-weight) bar elapsed)

    ;; Who is in the pool at all.
    (let ((gate (make-hash-table)))
      (dolist (tw twins)
        (incf (gethash (lovemotion:eligibility tw config) gate 0)))
      (format stream "gate: ~{~(~a~) ~d~^, ~}~%"
              (loop for s in '(:eligible :unassessed :ineligible)
                    append (list s (gethash s gate 0)))))

    ;; How much is known.
    (let ((counts (make-hash-table)))
      (dolist (tw twins)
        (let ((n 0))
          (dolist (a *scored-axes*)
            (when (lovemotion::axis tw a) (incf n)))
          (incf (gethash n counts 0))))
      (format stream "scored axes known per twin: ~{~d:~d~^  ~}~%"
              (loop for n from 0 to 7 append (list n (gethash n counts 0)))))

    ;; Pair fates, itemized. The floor's cost belongs on its own line:
    ;; it is the difference between "we don't think so" and "we don't
    ;; know enough to say", and those are not the same answer.
    (let* ((pool (remove-if (lambda (tw)
                              (eq (lovemotion:eligibility tw config)
                                  :ineligible))
                            twins))
           (pool-size (length pool))
           (total (/ (* pool-size (1- pool-size)) 2))
           (floor-min (or (lovemotion::cfg config :min-shared-axes) 1))
           (vetoed 0) (no-evidence 0) (below-floor 0))
      (loop for (a . rest) on pool
            do (dolist (b rest)
                 (if (not (lovemotion::pair-compatible-p a b))
                     (incf vetoed)
                     (let ((n (length (nth-value 1 (lovemotion:score-pair
                                                    a b config)))))
                       (cond ((zerop n) (incf no-evidence))
                             ((< n floor-min) (incf below-floor)))))))
      (format stream "~%pairs: ~d possible from a pool of ~d~%" total pool-size)
      (flet ((line (label n)
               (format stream "  ~28a ~8d  ~5,1f%~%" label n
                       (if (zerop total) 0.0 (* 100.0 (/ n total))))))
        (line "matched" (length matches))
        (line "vetoed (dealbreaker)" vetoed)
        (line (format nil "below coverage floor (<~d)" floor-min) below-floor)
        (line "no shared axis at all" no-evidence)))

    (when scores
      (format stream "~%score: min ~,3f  p25 ~,3f  median ~,3f  p75 ~,3f  p95 ~,3f  max ~,3f~%"
              (first scores) (percentile scores 0.25) (percentile scores 0.50)
              (percentile scores 0.75) (percentile scores 0.95)
              (first (last scores)))
      (let ((over (count bar scores :test #'<=)))
        (format stream "over the ~,2f bar: ~d of ~d (~,1f%)~%"
                bar over (length scores)
                (* 100.0 (/ over (length scores)))))
      (format stream "~%distribution~%")
      (histogram stream scores 0.0 1.0 0.05)

      ;; THE coverage question: do data-rich pairs outrank thin ones?
      ;; Before :prior-weight this ran backwards — one shared axis beat
      ;; seven — which is the whole reason k exists.
      ;; MEAN is the wrong statistic for this and reads as reassuring
      ;; noise: a pair known on seven axes has seven chances to carry a
      ;; bad one, so its mean sits mid-range however well coverage is
      ;; priced. The question is whether a THIN pair can reach the top
      ;; — so report the max and how many clear the bar, per count.
      (format stream "~%score by shared-axis count — the coverage check~%")
      (format stream "  axes   pairs    mean     max   over bar~%")
      (let ((index (make-hash-table :test #'equal)))
        (dolist (tw twins) (setf (gethash (lovemotion:twin-id tw) index) tw))
        (let ((sums (make-array 8 :initial-element 0.0))
              (maxes (make-array 8 :initial-element 0.0))
              (over (make-array 8 :initial-element 0))
              (ns (make-array 8 :initial-element 0)))
          (dolist (m matches)
            (multiple-value-bind (s axis-scores)
                (lovemotion:score-pair (gethash (getf m :twin-a) index)
                                       (gethash (getf m :twin-b) index)
                                       config)
              (declare (ignore s))
              (let ((k (length axis-scores))
                    (score (getf m :score)))
                (incf (aref sums k) score)
                (incf (aref ns k))
                (when (>= score bar) (incf (aref over k)))
                (setf (aref maxes k) (max (aref maxes k) score)))))
          (loop for k from 1 to 7
                when (plusp (aref ns k))
                  do (format stream "  ~4d ~7d   ~,3f   ~,3f   ~6d~%"
                             k (aref ns k) (/ (aref sums k) (aref ns k))
                             (aref maxes k) (aref over k)))
          ;; The property :prior-weight exists to guarantee. At k=1.0 a
          ;; single axis cannot exceed (w+k*prior)/(w+k) = 0.744 even at
          ;; perfect agreement and 0.95 confidence, so no one-axis pair
          ;; should ever clear a 0.75 bar. If this line ever fires, k is
          ;; too low for the bar.
          (when (plusp (aref over 1))
            (format stream "~%  !! ~d single-axis pair~:p cleared the ~,2f bar~%~
                              !! coverage pricing is too weak for this bar~%"
                    (aref over 1) bar)))))

    ;; Which findings ever fire. A code that never fires is either
    ;; unreachable or describes something this population does not do.
    (let ((codes (make-hash-table)))
      (dolist (m matches)
        (dolist (f (getf m :findings))
          (incf (gethash (getf f :code) codes 0))))
      (format stream "~%findings fired~%")
      (dolist (entry (sort (loop for c being the hash-keys of codes
                                   using (hash-value n)
                                 collect (cons c n))
                           #'> :key #'cdr))
        (format stream "  ~(~24a~) ~d~%" (car entry) (cdr entry))))

    (when (and top matches)
      (format stream "~%top ~d pairs~%" top)
      (dolist (m (subseq matches 0 (min top (length matches))))
        (format stream "  ~,3f  ~a x ~a  ~{~(~a~)~^ ~}~%"
                (getf m :score) (getf m :twin-a) (getf m :twin-b)
                (mapcar (lambda (f) (getf f :code)) (getf m :findings)))))
    payload))
