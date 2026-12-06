;;;; cast.lisp — the standing cast: 24 invented people (Danny, 2026-12-06).
;;;;
;;;; WHY THIS EXISTS, given there are already two populations:
;;;;
;;;;   test/bench.lisp   19 people built as two baselines plus one-field
;;;;                     variants. Perfect for isolating ONE axis, and a
;;;;                     regression scoreboard — but "beth_avoidant" is a
;;;;                     probe, not a person.
;;;;   src/cohort.lisp   hundreds of statistically-generated twins. Answers
;;;;                     "what does the engine do to a population", and is
;;;;                     deliberately anonymous.
;;;;
;;;; Missing was the middle: a SMALL, NAMED, COHERENT population you can
;;;; hold in your head and form hypotheses about. "Would Owen and Nadia
;;;; match?" is a question you can ask about this cast and not about the
;;;; other two. Each of the 24 is a whole invented person whose axis values
;;;; follow from a one-line character, so reading the roster teaches the
;;;; twin data model — which is the point, since the model is the hard part
;;;; to hold alongside three other projects.
;;;;
;;;; THESE ARE INVENTED PEOPLE. Not composites of anyone, not measured, not
;;;; evidence about real couples. They exist to ask whether the ENGINE's
;;;; ranking is sane. The names are labels for human readability and never
;;;; reach a payload as anything but the twin id.
;;;;
;;;; NOT TEST USERS. Nobody is being recruited, compensated, or invited:
;;;; these are rows, and this file ships nothing. The system that could
;;;; ship (lovemotion/transport) is not a dependency here, and the courier
;;;; timer is disabled.
;;;;
;;;; Sexual axes are deliberately absent, same as the cohort generator:
;;;; HeyU does not derive them and has never sent them, so generating them
;;;; would invent a data path that does not exist. The dealbreakers fixture
;;;; covers that veto.
;;;;
;;;; Pure: no DB, no network, no credentials. Deterministic: the cast is
;;;; literal data, so a run is reproducible by reading the file.
;;;; Run: deploy/cast-run.sh

(defpackage :lovemotion.cast
  (:use :cl)
  (:export #:*cast*
           #:*hypotheses*
           #:cast-twins
           #:cast-report
           #:cast-report-cli
           #:member-named
           #:twin-named))

(in-package :lovemotion.cast)

(defconstant +cast-epoch+ 3910000000
  "One fixed observed-at for the whole cast. The engine never reads it in
v0 scoring; the DB adapter orders by it. Fixed so runs are identical.")

(defstruct cast-member
  name        ; "Nadia" — a label, never scored
  blurb       ; one line that EXPLAINS the axis values below it
  tier        ; :core :partial :thin :gate — how much is known, roughly
  twin)       ; the lovemotion:twin the engine actually sees

(defun build-twin (id axes &key (confidence 0.80) confidences
                                (provenance :self-reported))
  "AXES is a flat plist of axis-id -> value. CONFIDENCE applies to every
axis unless CONFIDENCES overrides it per axis — real twins are never
uniformly confident, and confidence must never silently default to 1.0."
  (let ((tw (lovemotion:make-twin :id id)))
    (loop for (axis-id value) on axes by #'cddr
          do (setf (gethash axis-id (lovemotion:twin-axis-values tw))
                   (lovemotion:make-axis-value
                    :axis-id axis-id
                    :value value
                    :confidence (or (getf confidences axis-id) confidence)
                    :provenance provenance
                    :observed-at +cast-epoch+)))
    tw))

(defun person (name tier blurb &key axes (confidence 0.80) confidences
                                    (provenance :self-reported))
  (make-cast-member
   :name name :blurb blurb :tier tier
   :twin (build-twin (format nil "tw_cast_~(~a~)" name) axes
                     :confidence confidence
                     :confidences confidences
                     :provenance provenance)))

;;; ---------------------------------------------------------------------
;;; The cast
;;;
;;; Scored axes:       :chronotype :home-vs-outside :conflict-style
;;;                    :attachment :ambition :humor :curiosity
;;; Gate axis:         :work-ethic  (computed per run, never stored)
;;; Dealbreaker axes:  :family-plans :pet-allergy :must-have-pet
;;;                    :substance-use :substance-boundary
;;;
;;; Scalars run 0..1. Categoricals are from a fixed set. :humor is a tag
;;; set scored by Jaccard. See test/bench.lisp for the full model.
;;; ---------------------------------------------------------------------

(defparameter *cast*
  (list
   ;; --- core: well surveyed, the people most pairs involve --------------
   (person "Nadia" :core
           "Runs a bakery, up at 04:00. Takes disagreements apart calmly
            and wants children."
           :confidence 0.85
           :axes '(:chronotype 0.10 :home-vs-outside 0.35 :curiosity 0.75
                   :ambition 0.85 :conflict-style :calm-dissect
                   :attachment :secure :humor (:dry :warm)
                   :work-ethic 0.90
                   :family-plans :yes
                   :substance-use :none :substance-boundary :social-ok))
   (person "Tomas" :core
           "Music teacher who gigs late. Says the hard thing immediately
            and loudly; easy about kids either way."
           :confidence 0.82
           :axes '(:chronotype 0.88 :home-vs-outside 0.80 :curiosity 0.70
                   :ambition 0.50 :conflict-style :direct-loud
                   :attachment :secure :humor (:absurd :warm :loud)
                   :work-ethic 0.70
                   :family-plans :open
                   :substance-use :social :substance-boundary :no-limit))
   (person "Priya" :core
           "Materials researcher. Relentlessly curious, driven, and needs
            more reassurance than she asks for."
           :confidence 0.88
           :axes '(:chronotype 0.45 :home-vs-outside 0.50 :curiosity 0.95
                   :ambition 0.90 :conflict-style :calm-dissect
                   :attachment :anxious :humor (:dry :wordplay)
                   :work-ethic 0.95
                   :family-plans :yes
                   :substance-use :social :substance-boundary :social-ok))
   (person "Owen" :core
           "Carpenter, deeply homebound. Sits on a grievance for weeks and
            keeps his distance when close."
           :confidence 0.80
           :axes '(:chronotype 0.25 :home-vs-outside 0.12 :curiosity 0.50
                   :ambition 0.40 :conflict-style :slow-burn
                   :attachment :avoidant :humor (:deadpan :dry)
                   :work-ethic 0.75
                   :family-plans :open
                   :substance-use :social :substance-boundary :social-ok))
   (person "Lena" :core
           "ER nurse on nights. Direct to the point of blunt, steady
            underneath, dark humour."
           :confidence 0.84
           :axes '(:chronotype 0.90 :home-vs-outside 0.70 :curiosity 0.65
                   :ambition 0.55 :conflict-style :direct-loud
                   :attachment :secure :humor (:dark :loud :warm)
                   :work-ethic 0.85
                   :family-plans :open
                   :substance-use :social :substance-boundary :no-limit))
   (person "Marcus" :core
           "Accountant, quiet evenings in, quietly very ambitious. Works
            problems through methodically."
           :confidence 0.86
           :axes '(:chronotype 0.35 :home-vs-outside 0.25 :curiosity 0.55
                   :ambition 0.80 :conflict-style :calm-dissect
                   :attachment :secure :humor (:dry :self-deprecating)
                   :work-ethic 0.88
                   :family-plans :yes
                   :substance-use :none :substance-boundary :social-ok))
   (person "Greta" :core
           "Yoga instructor, entirely teetotal and will not live with
            drinking. Calm in conflict."
           :confidence 0.80
           :axes '(:chronotype 0.20 :home-vs-outside 0.45 :curiosity 0.60
                   :ambition 0.45 :conflict-style :calm-dissect
                   :attachment :secure :humor (:gentle :warm)
                   :work-ethic 0.70
                   :family-plans :open
                   :substance-use :none :substance-boundary :none-acceptable))
   (person "Dev" :core
           "Bartender, awake when the city is. Drinks regularly, argues
            hot, worries about where he stands."
           :confidence 0.78
           :axes '(:chronotype 0.92 :home-vs-outside 0.90 :curiosity 0.60
                   :ambition 0.45 :conflict-style :direct-loud
                   :attachment :anxious :humor (:loud :absurd)
                   :work-ethic 0.60
                   :family-plans :open
                   :substance-use :regular :substance-boundary :no-limit))
   (person "Rosa" :core
           "Veterinary tech. Will always have animals in the house. Lets
            things build before speaking."
           :confidence 0.82
           :axes '(:chronotype 0.40 :home-vs-outside 0.30 :curiosity 0.70
                   :ambition 0.50 :conflict-style :slow-burn
                   :attachment :secure :humor (:warm :gentle)
                   :work-ethic 0.80
                   :family-plans :yes
                   :must-have-pet t
                   :substance-use :social :substance-boundary :social-ok))
   (person "Hal" :core
           "Librarian, badly allergic to anything with fur. Slow to raise
            things, quick to assume the worst."
           :confidence 0.80
           :axes '(:chronotype 0.30 :home-vs-outside 0.20 :curiosity 0.65
                   :ambition 0.60 :conflict-style :slow-burn
                   :attachment :anxious :humor (:dry :deadpan)
                   :work-ethic 0.78
                   :family-plans :yes
                   :pet-allergy t
                   :substance-use :none :substance-boundary :social-ok))
   (person "Ines" :core
           "Documentary editor, certain she does not want children. Avoids
            friction until it detonates."
           :confidence 0.80
           :axes '(:chronotype 0.60 :home-vs-outside 0.55 :curiosity 0.85
                   :ambition 0.65 :conflict-style :avoid-explode
                   :attachment :avoidant :humor (:dark :biting)
                   :work-ethic 0.72
                   :family-plans :no
                   :substance-use :social :substance-boundary :social-ok))
   (person "Jonah" :core
           "Chef, long chaotic hours. No reliable way to settle himself,
            and bottles things up until he doesn't."
           :confidence 0.76
           :axes '(:chronotype 0.75 :home-vs-outside 0.75 :curiosity 0.60
                   :ambition 0.70 :conflict-style :avoid-explode
                   :attachment :disorganized :humor (:dark :absurd)
                   :work-ethic 0.65
                   :family-plans :open
                   :substance-use :social :substance-boundary :no-limit))
   (person "Kira" :core
           "Graphic designer, erratic hours and erratic closeness. Raises
            everything at volume, immediately."
           :confidence 0.74
           :axes '(:chronotype 0.65 :home-vs-outside 0.60 :curiosity 0.75
                   :ambition 0.55 :conflict-style :direct-loud
                   :attachment :disorganized :humor (:absurd :wry)
                   :work-ethic 0.62
                   :family-plans :open
                   :substance-use :social :substance-boundary :social-ok))

   ;; --- the gate: the only two people whose work ethic is load-bearing --
   (person "Benno" :gate
           "Would look like a fine match on every scored axis. Confidently
            assessed as not pulling his weight, which is what the gate is
            for."
           :confidence 0.85
           :confidences '(:work-ethic 0.90)
           :axes '(:chronotype 0.50 :home-vs-outside 0.50 :curiosity 0.70
                   :ambition 0.25 :conflict-style :calm-dissect
                   :attachment :secure :humor (:dry :warm)
                   :work-ethic 0.15
                   :family-plans :open
                   :substance-use :social :substance-boundary :social-ok))
   (person "Cleo" :gate
           "Same low work-ethic reading as Benno but barely evidenced. Must
            stay in the pool: :unassessed is never :ineligible, because the
            engine does not gate on noise."
           :confidence 0.70
           :confidences '(:work-ethic 0.40)
           :axes '(:chronotype 0.55 :home-vs-outside 0.65 :curiosity 0.80
                   :ambition 0.60 :conflict-style :direct-loud
                   :attachment :secure :humor (:absurd :warm)
                   :work-ethic 0.20
                   :family-plans :open
                   :substance-use :social :substance-boundary :social-ok))

   ;; --- partial: 3-5 axes, the realistic middle of a real pool ----------
   (person "Ravi" :partial
           "Known from four answers: a late-ish riser who lets things
            simmer and is steady when close."
           :confidence 0.65
           :axes '(:chronotype 0.70 :conflict-style :slow-burn
                   :attachment :secure :humor (:dry :wry)
                   :family-plans :open))
   (person "Suri" :partial
           "Out most evenings, endlessly curious, methodical in an argument
            and needs frequent reassurance."
           :confidence 0.70
           :axes '(:home-vs-outside 0.85 :curiosity 0.90
                   :conflict-style :calm-dissect :attachment :anxious
                   :family-plans :yes
                   :substance-use :social :substance-boundary :social-ok))
   (person "Pablo" :partial
           "Three answers in: early riser, driven, keeps his distance."
           :confidence 0.60
           :axes '(:chronotype 0.20 :ambition 0.75 :attachment :avoidant))
   (person "Winnie" :partial
           "Night owl who likes being out, raises things loudly, and reads
            silence as trouble."
           :confidence 0.72
           :axes '(:chronotype 0.80 :home-vs-outside 0.75 :curiosity 0.55
                   :conflict-style :direct-loud :attachment :anxious
                   :family-plans :open))
   (person "Fen" :partial
           "Three answers: a committed homebody, steady when close, and
            avoids conflict until it blows."
           :confidence 0.58
           :axes '(:home-vs-outside 0.15 :conflict-style :avoid-explode
                   :attachment :secure))

   ;; --- thin: under the coverage floor. These must match NOBODY ---------
   (person "Ada" :thin
           "Two answers, both confident, and she agrees with Bo almost
            exactly on both. The adversarial case for the coverage floor:
            perfect agreement on too little is still not a match."
           :confidence 0.90
           :axes '(:chronotype 0.50 :curiosity 0.72))
   (person "Bo" :thin
           "Ada's mirror. Two confident answers, near-identical to hers."
           :confidence 0.90
           :axes '(:chronotype 0.50 :curiosity 0.72))
   (person "Celine" :thin
           "One answer, about jokes. Nothing to match on."
           :confidence 0.85
           :axes '(:humor (:dry :warm)))
   (person "Dmitri" :thin
           "One answer, about mornings. The cold-start case."
           :confidence 0.80
           :axes '(:chronotype 0.30)))
  "24 invented people. Tiers are descriptive, not load-bearing.")

(defun member-named (name)
  (or (find name *cast* :key #'cast-member-name :test #'string-equal)
      (error "No cast member named ~s" name)))

(defun twin-named (name)
  (cast-member-twin (member-named name)))

(defun cast-twins ()
  (mapcar #'cast-member-twin *cast*))

(defun name-for (twin-id)
  (let ((m (find twin-id *cast*
                 :key (lambda (m) (lovemotion:twin-id (cast-member-twin m)))
                 :test #'string=)))
    (if m (cast-member-name m) twin-id)))

;;; ---------------------------------------------------------------------
;;; Hypotheses
;;;
;;; A hypothesis is a claim about this cast that you can be WRONG about.
;;; That is the difference between this and the bench: the bench's
;;; expectations are blessed verdicts that must not change, while these
;;; are things we believe and are checking. A surprise here is
;;; interesting, not necessarily a bug.
;;;
;;; Deliberately NOT in CI. It is a lab instrument; putting it in CI would
;;; make it one more thing to re-bless every time a ruling lands, which is
;;; the maintenance trap the properties/coverage layers exist to avoid.
;;; ---------------------------------------------------------------------

(defparameter *hypotheses*
  '((:ejected "Benno"
     "the work-ethic gate ejects a CONFIDENT low reading")
    (:in-pool "Cleo"
     "the same low reading, weakly evidenced, is :unassessed and stays in")
    (:no-match "Ada" "Bo"
     "perfect agreement on two axes at confidence 0.90 is still not a match")
    (:matches-nobody "Celine"
     "one axis cannot reach the coverage floor against anybody")
    (:matches-nobody "Dmitri"
     "the cold-start case: one answer, no introductions")
    (:veto "Hal" "Rosa"
     "pet allergy against must-have-pet vetoes, however well they score")
    (:veto "Dev" "Greta"
     "regular use exceeds a none-acceptable boundary")
    (:veto "Ines" "Nadia"
     "a hard no against a hard yes on children")
    (:code "Tomas" "Lena" :no-de-escalator
     "direct-loud x direct-loud: nothing festers, but nobody is the brake
      (NEW in conflict v2)")
    (:code "Owen" "Nadia" :surfacing-load
     "slow-burn x calm-dissect: one cannot start repair (NEW in conflict v2)")
    ;; Was "Ines x Greta" when first written, and that was a MIS-DESIGNED
    ;; hypothesis, not an engine bug: Ines drinks socially and Greta's
    ;; boundary is :none-acceptable, so the pair is vetoed at stage 2 and
    ;; never reaches scoring at all. A dealbreaker outranks every finding.
    ;; Lesson kept because it is the easy mistake here: to test a MATRIX
    ;; CELL you need a pair that survives the dealbreakers.
    (:code "Marcus" "Jonah" :repair-mismatch
     "avoid-explode x calm-dissect: no shared way to close an incident
      (NEW in conflict v2)")
    (:veto-count "Greta" 12
     "one strict boundary is the most consequential field in the cast —
      teetotal + :none-acceptable vetoes over half the pool, and no score
      anywhere can touch it")
    ;; First written as 6, which was a GUESS at a count rather than a claim
    ;; about mechanism; the engine said 8 and the engine was right. Numbers
    ;; in this file are measured, not predicted — the claim is the sentence.
    (:veto-count "Ines" 8
     "a hard :no on children costs her everyone who is a hard :yes")
    (:over-bar "Cleo" "Tomas"
     "an :unassessed twin can still be REVEALED: Cleo is well covered (7
      axes) and only her work-ethic is noise, so she is correctly matchable.
      This is the no-gating-on-noise rule paying out in a name — and it is
      NOT the 12-02 substantial?/2 caveat, which is about a twin who is
      weakly known THROUGHOUT. The cast has no such person; see the gap
      noted in CLAUDE.md.")
    (:code "Nadia" "Priya" :reassurance-load
     "secure x anxious: real labour, invisible because it works")
    (:code "Owen" "Hal" :quiet-cold-war
     "two slow-burners, nothing forcing anything to the surface")
    (:code "Jonah" "Kira" :dual-disorganized
     "neither has a reliable way to settle")
    (:code "Priya" "Owen" :pursue-withdraw
     "anxious x avoidant, the classic loop")))

(defun pair-key (a b) (if (string< a b) (cons a b) (cons b a)))

(defun check-hypotheses (payload pool-names ejected-names)
  "Returns (values held surprises), each a list of report strings."
  (let ((matches (make-hash-table :test #'equal))
        (held '()) (surprises '()))
    (dolist (m (getf payload :matches))
      (setf (gethash (pair-key (getf m :twin-a) (getf m :twin-b)) matches) m))
    (flet ((match-for (n1 n2)
             (gethash (pair-key (lovemotion:twin-id (twin-named n1))
                                (lovemotion:twin-id (twin-named n2)))
                      matches))
           (any-match-for (n)
             (let ((id (lovemotion:twin-id (twin-named n))))
               (find-if (lambda (m) (or (string= (getf m :twin-a) id)
                                        (string= (getf m :twin-b) id)))
                        (getf payload :matches))))
           (note (ok text)
             (if ok (push text held) (push text surprises))))
      (dolist (h *hypotheses*)
        (let ((kind (first h)))
          (ecase kind
            (:ejected
             (let ((name (second h)))
               (note (member name ejected-names :test #'string=)
                     (format nil "~a is ejected — ~a" name (third h)))))
            (:in-pool
             (let ((name (second h)))
               (note (member name pool-names :test #'string=)
                     (format nil "~a is in the pool — ~a" name (third h)))))
            (:no-match
             (destructuring-bind (name-a name-b claim) (cdr h)
               (note (null (match-for name-a name-b))
                     (format nil "~a x ~a do not match — ~a"
                             name-a name-b claim))))
            (:matches-nobody
             (let ((name (second h)))
               (note (null (any-match-for name))
                     (format nil "~a matches nobody — ~a" name (third h)))))
            (:veto
             (destructuring-bind (name-a name-b claim) (cdr h)
               (note (and (null (match-for name-a name-b))
                          (not (lovemotion::pair-compatible-p
                                (twin-named name-a) (twin-named name-b))))
                     (format nil "~a x ~a vetoed — ~a" name-a name-b claim))))
            (:veto-count
             (destructuring-bind (name expected claim) (cdr h)
               (let* ((tw (twin-named name))
                      (n (count-if-not
                          (lambda (m)
                            (let ((other (cast-member-twin m)))
                              (or (eq other tw)
                                  (lovemotion::pair-compatible-p tw other))))
                          *cast*)))
                 (note (= n expected)
                       (format nil "~a is vetoed against ~d~@[ (expected ~d)~] — ~a"
                               name n (and (/= n expected) expected) claim)))))
            (:over-bar
             (destructuring-bind (name-a name-b claim) (cdr h)
               (let ((m (match-for name-a name-b)))
                 (note (and m (>= (getf m :score) 0.75))
                       (format nil "~a x ~a clear the bar~@[ at ~,3f~] — ~a"
                               name-a name-b (and m (getf m :score)) claim)))))
            (:code
             (destructuring-bind (name-a name-b code claim) (cdr h)
               (let ((m (match-for name-a name-b)))
                 (note (and m (find code (getf m :findings)
                                    :key (lambda (f) (getf f :code))))
                       (format nil "~a x ~a carries ~(~a~) — ~a"
                               name-a name-b code claim)))))))))
    (values (nreverse held) (nreverse surprises))))

;;; ---------------------------------------------------------------------
;;; The report
;;; ---------------------------------------------------------------------

(defun axis-line (twin axis-id)
  (let ((av (lovemotion::axis twin axis-id)))
    (when av
      (format nil "~(~a~)=~a@~,2f" axis-id
              (let ((v (lovemotion:axis-value-value av)))
                (cond ((listp v) (format nil "(~{~(~a~)~^ ~})" v))
                      ((eq v t) "yes")
                      ((numberp v) (format nil "~,2f" v))
                      (t (format nil "~(~a~)" v))))
              (lovemotion:axis-value-confidence av)))))

(defparameter *scored-axes*
  '(:chronotype :home-vs-outside :conflict-style :attachment :ambition
    :humor :curiosity))

(defparameter *other-axes*
  '(:work-ethic :family-plans :pet-allergy :must-have-pet
    :substance-use :substance-boundary))

(defun cast-report (&key (stream *standard-output*)
                         (config lovemotion:*default-config*)
                         (bar 0.75) (roster t))
  "Run the engine over the standing cast and print what happened, in
names. Returns the payload."
  (let* ((twins (cast-twins))
         (payload (lovemotion:run-matching
                   twins :config config :run-id "cast-0"))
         (matches (getf payload :matches))
         (ejected '()) (pool '()))
    (dolist (m *cast*)
      (if (eq (lovemotion:eligibility (cast-member-twin m) config) :ineligible)
          (push (cast-member-name m) ejected)
          (push (cast-member-name m) pool)))
    (setf ejected (nreverse ejected) pool (nreverse pool))
    (format stream "~&== LoveMotion standing cast ==~%")
    (format stream "~d invented people | bar ~,2f | nothing ships: this system ~
                    has no transport dependency~%"
            (length *cast*) bar)

    ;; --- roster ------------------------------------------------------
    (when roster
      (format stream "~%-- roster (reading this is how the twin model sinks in) --~%")
      (dolist (m *cast*)
        (let* ((tw (cast-member-twin m))
               (elig (lovemotion:eligibility tw config))
               (scored (remove nil (mapcar (lambda (a) (axis-line tw a))
                                           *scored-axes*)))
               (other (remove nil (mapcar (lambda (a) (axis-line tw a))
                                          *other-axes*))))
          (format stream "~%~a (~(~a~), ~d/7 scored, ~(~a~))~%    ~a~%"
                  (cast-member-name m) (cast-member-tier m)
                  (length scored) elig
                  (substitute #\Space #\Newline
                              (string-trim " " (cast-member-blurb m))))
          (format stream "    scored: ~{~a~^  ~}~%" scored)
          (when other
            (format stream "    other:  ~{~a~^  ~}~%" other)))))

    ;; --- pair fates --------------------------------------------------
    (let* ((floor-value (or (lovemotion::cfg config :min-shared-axes) 1))
           (vetoed 0) (thin 0) (none 0))
      (loop for (a . rest) on (remove-if
                               (lambda (tw) (eq (lovemotion:eligibility tw config)
                                                :ineligible))
                               twins)
            do (dolist (b rest)
                 (if (not (lovemotion::pair-compatible-p a b))
                     (incf vetoed)
                     (multiple-value-bind (s ax) (lovemotion:score-pair a b config)
                       (declare (ignore s))
                       (cond ((zerop (length ax)) (incf none))
                             ((< (length ax) floor-value) (incf thin)))))))
      (format stream "~%-- pair fates --~%")
      (format stream "pool ~d of ~d (~d ejected: ~{~a~^, ~})~%"
              (getf payload :pool-size) (length *cast*)
              (length ejected) ejected)
      (format stream "matched ~d | vetoed ~d | below coverage floor ~d | no shared axis ~d~%"
              (length matches) vetoed thin none))

    ;; --- the matches, in names ---------------------------------------
    (format stream "~%-- matches, best first --~%")
    (dolist (m matches)
      (format stream "~,3f ~a  ~a x ~a~%        ~{~(~a~)/~(~a~)~^  ~}~%"
              (getf m :score)
              (if (>= (getf m :score) bar) "REVEAL" "hold  ")
              (name-for (getf m :twin-a)) (name-for (getf m :twin-b))
              (loop for f in (getf m :findings)
                    append (list (getf f :code) (getf f :severity)))))

    ;; --- codes seen --------------------------------------------------
    (let ((codes (make-hash-table :test #'eq)))
      (dolist (m matches)
        (dolist (f (getf m :findings))
          (incf (gethash (getf f :code) codes 0))))
      (format stream "~%-- finding codes in this cast --~%~{  ~a~%~}"
              (mapcar (lambda (row) (format nil "~5d  ~(~a~)" (cdr row) (car row)))
                      (sort (loop for k being the hash-keys of codes
                                    using (hash-value v)
                                  collect (cons k v))
                            #'> :key #'cdr))))

    ;; --- hypotheses --------------------------------------------------
    (multiple-value-bind (held surprises) (check-hypotheses payload pool ejected)
      (format stream "~%-- hypotheses --~%")
      (dolist (h held) (format stream "  ok        ~a~%" h))
      (dolist (s surprises) (format stream "  SURPRISE  ~a~%" s))
      (format stream "~%~d of ~d hypotheses held~%"
              (length held) (+ (length held) (length surprises)))
      (values payload (null surprises)))))

(defun cast-report-cli ()
  (multiple-value-bind (payload ok)
      (cast-report :roster (let ((v (uiop:getenv "LM_CAST_ROSTER")))
                             (not (and v (string= v "0")))))
    (declare (ignore payload))
    (unless ok (uiop:quit 1))))
