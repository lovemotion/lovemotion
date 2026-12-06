;;;; cohort-diff.lisp — the tuning instrument (Danny, 2026-12-05).
;;;;
;;;; THE POINT: every ruling in the last week needed the same thing, and
;;;; it was assembled by hand every time — "if I change this, WHO MOVES?"
;;;; The coverage floor's blast radius (242,497 -> 83,648 matches, 65% of
;;;; all matches having been 1-2 axis pairs), attachment v1's (310 of
;;;; 1,726 introductions carrying an unannotated mid-band read), the k
;;;; sweep that proved shrinkage cannot bar a thin pair. All of it
;;;; measured once, by hand, and then only written into a commit message.
;;;;
;;;; This runs one cohort through TWO engine configurations and reports
;;;; the difference. It is not a test: nothing passes or fails, there is
;;;; nothing to re-bless, and the output is for arguing with.
;;;;
;;;; THE SECTION THAT MATTERS is "the bar": pairs that cross HeyU's
;;;; reveal threshold in either direction. A pair moving 0.74 -> 0.76 is
;;;; an introduction the change CREATES; 0.76 -> 0.74 is one it
;;;; PREVENTS. Mean scores drifting is interesting; introductions
;;;; appearing and disappearing is the product.
;;;;
;;;; Config knobs AND matrices can both be varied. Matrices are
;;;; defparameters rather than config, and matrix-for reads them at call
;;;; time, so an arm can rebind the active matrix with progv and ask
;;;; "what would v2 do?" before any of the four writes a real flip needs.
;;;; An override must use the SAME value ordering as the matrix it
;;;; replaces (*conflict-order* / *attachment-order*) — cells are looked
;;;; up through canonical-pair, which indexes by that order.
;;;;
;;;; CAVEAT on a diff run's payload: when an arm overrides a matrix, the
;;;; cell CONTENTS change but *matrix-versions* still stamps the live
;;;; version. That stamp is a lie in a diff run and does not matter,
;;;; because nothing here builds a payload for anybody — but do not copy
;;;; this trick into code that ships.
;;;;
;;;; Pure: invented twins, no DB, no network, no transport dependency.
;;;; Deterministic: one cohort from (size, seed), scored twice.
;;;; Run: deploy/cohort-diff.sh 600 1 k-2

(in-package :lovemotion.cohort)

;;; ---------------------------------------------------------------------
;;; Arms — one engine configuration to compare
;;; ---------------------------------------------------------------------

(defstruct (arm (:constructor %make-arm))
  label
  (config lovemotion:*default-config*)
  matrices)   ; plist (:conflict-style <alist> :attachment <alist>), or NIL

(defun tweak (config &rest overrides)
  "CONFIG with OVERRIDES applied. Never mutates the original."
  (let ((new (copy-list config)))
    (loop for (key value) on overrides by #'cddr
          do (setf (getf new key) value))
    new))

(defun make-arm (label &key (config lovemotion:*default-config*) matrices)
  (%make-arm :label label :config config :matrices matrices))

(defparameter *scenarios*
  nil
  "Named strawmen, so the common questions are one word instead of a
plist. Populated below; `(scenario-names)' lists them.")

(defun install-scenarios ()
  (setf *scenarios*
        (list
         (cons "baseline" (make-arm "baseline"))
         ;; Coverage pricing. k=0 is v0 behaviour bit-for-bit; 2.5 is the
         ;; value measured on 12-05 as the first that separates a perfect
         ;; two-axis pair from cole+dana — and which sinks cole+dana
         ;; below the bar, which is why the floor exists instead.
         (cons "k-0"    (make-arm "prior-weight 0.0 (shrinkage off)"
                                  :config (tweak lovemotion:*default-config*
                                                 :prior-weight 0.0)))
         (cons "k-2"    (make-arm "prior-weight 2.0"
                                  :config (tweak lovemotion:*default-config*
                                                 :prior-weight 2.0)))
         (cons "k-2.5"  (make-arm "prior-weight 2.5"
                                  :config (tweak lovemotion:*default-config*
                                                 :prior-weight 2.5)))
         ;; The coverage floor, one axis either side of Danny's ruling.
         (cons "floor-1" (make-arm "min-shared-axes 1 (the old no-evidence guard)"
                                   :config (tweak lovemotion:*default-config*
                                                  :min-shared-axes 1)))
         (cons "floor-2" (make-arm "min-shared-axes 2"
                                   :config (tweak lovemotion:*default-config*
                                                  :min-shared-axes 2)))
         (cons "floor-4" (make-arm "min-shared-axes 4"
                                   :config (tweak lovemotion:*default-config*
                                                  :min-shared-axes 4)))
         (cons "low-band-0.6"
               (make-arm "low-band-threshold 0.60"
                         :config (tweak lovemotion:*default-config*
                                        :low-band-threshold 0.60)))
         ;; Matrix contents, rolled back. Diffing against these shows
         ;; what the two live flips actually did to a population.
         (cons "conflict-v0"
               (make-arm "conflict-style matrix v0 (pre 12-01)"
                         :matrices (list :conflict-style
                                         lovemotion::*conflict-matrix-v0*)))
         ;; The other self-demonstrating arm: conflict v2 annotated three
         ;; mid-band cells and moved no score, so diffing against v1 must
         ;; report ANNOTATION-ONLY. If it ever reports a moved pair, the
         ;; 12-06 ruling has been broken.
         (cons "conflict-v1"
               (make-arm "conflict-style matrix v1 (pre 12-06, codes only)"
                         :matrices (list :conflict-style
                                         lovemotion::*conflict-matrix-v1*)))
         ;; The self-demonstrating one: attachment v1 moved NO score, so
         ;; this arm must report zero score movement and a pile of
         ;; finding-code deltas. If it ever reports a moved pair, the
         ;; "annotate, don't move scores" ruling has been broken.
         (cons "attachment-v0"
               (make-arm "attachment matrix v0 (pre 12-05, codes only)"
                         :matrices (list :attachment
                                         lovemotion::*attachment-matrix-v0*))))))

(install-scenarios)

(defun scenario-names ()
  (mapcar #'car *scenarios*))

(defun scenario (name)
  (or (cdr (assoc name *scenarios* :test #'string-equal))
      (error "Unknown scenario ~s. Known: ~{~a~^ ~}"
             name (scenario-names))))

;;; ---------------------------------------------------------------------
;;; Measuring one arm
;;; ---------------------------------------------------------------------

(defun measure (arm twins bar)
  "Run the engine over TWINS under ARM. Returns a plist. Does its own
pair walk rather than calling run-matching, because the fates of pairs
that DON'T match are half the answer and the payload does not carry
them."
  ;; Bind the engine's override seam, NOT the version-specific matrix
  ;; defparameters. Binding by version was a silent failure: after the
  ;; conflict v2 flip on 2026-12-06 this bound *conflict-matrix-v1* while
  ;; matrix-for read v2, so every conflict override did nothing and the
  ;; diff cheerfully reported "no change". Binding the active-matrix seam
  ;; survives every future flip.
  (let ((lovemotion::*matrix-overrides* (arm-matrices arm)))
    (progn
      (let* ((config (arm-config arm))
             (floor-value (or (lovemotion::cfg config :min-shared-axes) 1))
             (matches (make-hash-table :test #'equal))
             (codes (make-hash-table :test #'eq))
             (fates (make-hash-table :test #'eq))
             (per-twin (make-hash-table :test #'equal))
             (scores '())
             (over-bar 0)
             (ejected 0)
             (pool '()))
        (dolist (tw twins)
          (if (eq (lovemotion:eligibility tw config) :ineligible)
              (incf ejected)
              (push tw pool)))
        (setf pool (nreverse pool))
        (loop for (a . rest) on pool
              do (dolist (b rest)
                   (if (not (lovemotion::pair-compatible-p a b))
                       (incf (gethash :vetoed fates 0))
                       (multiple-value-bind (score axis-scores)
                           (lovemotion:score-pair a b config)
                         (cond
                           ((zerop (length axis-scores))
                            (incf (gethash :no-shared-axis fates 0)))
                           ((< (length axis-scores) floor-value)
                            (incf (gethash :below-floor fates 0)))
                           (t
                            (incf (gethash :matched fates 0))
                            (push score scores)
                            (when (>= score bar) (incf over-bar))
                            (let* ((ida (lovemotion:twin-id a))
                                   (idb (lovemotion:twin-id b))
                                   (key (if (string> ida idb)
                                            (cons idb ida)
                                            (cons ida idb)))
                                   (findings (lovemotion::generate-findings
                                              a b axis-scores config)))
                              (dolist (f findings)
                                (incf (gethash (getf f :code) codes 0)))
                              (incf (gethash (car key) per-twin 0))
                              (incf (gethash (cdr key) per-twin 0))
                              (setf (gethash key matches)
                                    (cons score
                                          (sort (mapcar (lambda (f)
                                                          (getf f :code))
                                                        findings)
                                                #'string<
                                                :key #'symbol-name))))))))))
        (list :pool-size (length pool) :ejected ejected
              :fates fates :matches matches :codes codes
              :per-twin per-twin :over-bar over-bar
              :scores (sort scores #'<))))))

(defun mean (numbers)
  (if (null numbers) 0.0 (/ (reduce #'+ numbers) (float (length numbers)))))

(defun med (sorted)
  (let ((n (length sorted)))
    (cond ((zerop n) 0.0)
          ((oddp n) (elt sorted (floor n 2)))
          (t (/ (+ (elt sorted (1- (floor n 2))) (elt sorted (floor n 2)))
                2.0)))))

(defun config-delta (a b)
  "((key a-value b-value) ...) for every knob that differs."
  (let ((keys (remove-duplicates
               (append (loop for k in (arm-config a) by #'cddr collect k)
                       (loop for k in (arm-config b) by #'cddr collect k)))))
    (loop for k in keys
          for va = (lovemotion::cfg (arm-config a) k)
          for vb = (lovemotion::cfg (arm-config b) k)
          unless (equal va vb)
            collect (list k va vb))))

;;; ---------------------------------------------------------------------
;;; The report
;;; ---------------------------------------------------------------------

(defparameter *fate-order*
  '((:matched        . "matched")
    (:vetoed         . "vetoed (dealbreaker)")
    (:below-floor    . "below coverage floor")
    (:no-shared-axis . "no shared axis")))

(defun cohort-diff (&key (size 600) (seed 1)
                         (a (scenario "baseline")) b
                         (bar 0.75) (top 12)
                         (stream *standard-output*))
  "Run one cohort through arms A and B and report what moved. B is
required; A defaults to the live configuration. Returns a plist of the
headline numbers."
  (unless b (error "cohort-diff: :b is required (an arm, or (scenario ~s))"
                   "k-2"))
  (when (stringp a) (setf a (scenario a)))
  (when (stringp b) (setf b (scenario b)))
  (let* ((twins (lovemotion.cohort:make-cohort :size size :seed seed))
         (start (get-internal-real-time))
         (ma (measure a twins bar))
         (mb (measure b twins bar))
         (elapsed (/ (- (get-internal-real-time) start)
                     internal-time-units-per-second)))
    (format stream "~&== LoveMotion cohort diff ==~%")
    (format stream "~d invented twins, seed ~d | bar ~,2f | ~,1fs~%"
            size seed bar elapsed)
    (format stream "A: ~a~%B: ~a~%" (arm-label a) (arm-label b))
    (let ((deltas (config-delta a b)))
      (if deltas
          (dolist (d deltas)
            (format stream "config: ~(~a~) ~a -> ~a~%"
                    (first d) (second d) (third d)))
          (format stream "config: identical~%")))
    (let ((ovr (append (when (getf (arm-matrices a) :conflict-style)
                         '("A conflict-style"))
                       (when (getf (arm-matrices a) :attachment)
                         '("A attachment"))
                       (when (getf (arm-matrices b) :conflict-style)
                         '("B conflict-style"))
                       (when (getf (arm-matrices b) :attachment)
                         '("B attachment")))))
      (if ovr
          (format stream "matrices: overridden on ~{~a~^, ~}~%" ovr)
          (format stream "matrices: live on both arms~%")))

    ;; --- pool and fates ----------------------------------------------
    (format stream "~%-- pool --~%A ~d twins (~d ejected) | B ~d twins (~d ejected)~%"
            (getf ma :pool-size) (getf ma :ejected)
            (getf mb :pool-size) (getf mb :ejected))
    (format stream "~%-- pair fates --~%~22a ~9a ~9a ~9a~%"
            "" "A" "B" "delta")
    (dolist (entry *fate-order*)
      (let ((na (gethash (car entry) (getf ma :fates) 0))
            (nb (gethash (car entry) (getf mb :fates) 0)))
        (format stream "~22a ~9d ~9d ~9@d~%" (cdr entry) na nb (- nb na))))

    ;; --- the matched set ---------------------------------------------
    (let* ((ha (getf ma :matches))
           (hb (getf mb :matches))
           (gained '()) (lost '()) (moved '()) (unchanged 0)
           (code-set-changed '()))
      (maphash (lambda (key va)
                 (let ((vb (gethash key hb)))
                   (if (null vb)
                       (push (cons key (car va)) lost)
                       (progn
                         (if (= (car va) (car vb))
                             (incf unchanged)
                             (push (list key (car va) (car vb)) moved))
                         (unless (equal (cdr va) (cdr vb))
                           (push (list key (cdr va) (cdr vb))
                                 code-set-changed))))))
               ha)
      (maphash (lambda (key vb)
                 (unless (gethash key ha)
                   (push (cons key (car vb)) gained)))
               hb)
      (format stream "~%-- matches --~%gained ~d | lost ~d | in both ~d~%"
              (length gained) (length lost) (hash-table-count hb))
      (format stream "score: mean ~,4f -> ~,4f | median ~,4f -> ~,4f | max ~,4f -> ~,4f~%"
              (mean (getf ma :scores)) (mean (getf mb :scores))
              (med (getf ma :scores)) (med (getf mb :scores))
              (if (getf ma :scores) (first (last (getf ma :scores))) 0.0)
              (if (getf mb :scores) (first (last (getf mb :scores))) 0.0))
      (format stream "of the pairs in both: ~d changed score, ~d identical~%"
              (length moved) unchanged)
      ;; "Annotation-only" means the engine introduces exactly the same
      ;; people at exactly the same scores and merely SAYS something
      ;; different. Unmoved scores alone are not enough — the floor
      ;; scenario moves no score while gaining 158,849 matches.
      (when (and (zerop (length moved))
                 (zerop (length gained))
                 (zerop (length lost))
                 (plusp unchanged))
        (format stream "  NO PAIR MOVED and the matched set is identical~%~
                          — this change is ANNOTATION-ONLY: same introductions,~%~
                            different words.~%"))

      ;; --- the bar: the section that matters -------------------------
      (let* ((newly (sort (loop for m in moved
                                when (and (< (second m) bar) (>= (third m) bar))
                                  collect m)
                          #'> :key #'third))
             (no-longer (sort (loop for m in moved
                                    when (and (>= (second m) bar)
                                              (< (third m) bar))
                                      collect m)
                              #'> :key #'second))
             ;; A pair can also cross by appearing or vanishing outright.
             (gained-over (count-if (lambda (g) (>= (cdr g) bar)) gained))
             (lost-over (count-if (lambda (l) (>= (cdr l) bar)) lost)))
        (format stream "~%-- the bar (~,2f) --~%A over bar ~d | B over bar ~d (~@d)~%"
                bar (getf ma :over-bar) (getf mb :over-bar)
                (- (getf mb :over-bar) (getf ma :over-bar)))
        (format stream "introductions this change CREATES:  ~d crossed up, ~d newly matched above the bar~%"
                (length newly) gained-over)
        (format stream "introductions this change PREVENTS: ~d crossed down, ~d no longer matched at all~%"
                (length no-longer) lost-over)
        (flet ((show (label rows)
                 (when rows
                   (format stream "~%  ~a (showing ~d of ~d)~%"
                           label (min top (length rows)) (length rows))
                   (dolist (m (subseq rows 0 (min top (length rows))))
                     (format stream "    ~,4f -> ~,4f  ~a x ~a~%"
                             (second m) (third m)
                             (car (first m)) (cdr (first m)))))))
          (show "crossed UP over the bar" newly)
          (show "crossed DOWN under the bar" no-longer)))

      ;; --- biggest movers --------------------------------------------
      (when moved
        (let ((sorted (sort (copy-list moved) #'>
                            :key (lambda (m) (abs (- (third m) (second m)))))))
          (format stream "~%-- biggest score movers --~%")
          (dolist (m (subseq sorted 0 (min top (length sorted))))
            (format stream "  ~,4f -> ~,4f  (~,4@f)  ~a x ~a~%"
                    (second m) (third m) (- (third m) (second m))
                    (car (first m)) (cdr (first m))))))

      ;; --- findings ---------------------------------------------------
      (format stream "~%-- shipped finding codes --~%~24a ~9a ~9a ~9a~%"
              "" "A" "B" "delta")
      (let* ((all (remove-duplicates
                   (append (loop for k being the hash-keys of (getf ma :codes)
                                 collect k)
                           (loop for k being the hash-keys of (getf mb :codes)
                                 collect k))))
             (rows (sort (loop for code in all
                               collect (list code
                                             (gethash code (getf ma :codes) 0)
                                             (gethash code (getf mb :codes) 0)))
                         #'> :key #'second)))
        (dolist (row rows)
          (format stream "~24a ~9d ~9d ~9@d~%"
                  (string-downcase (symbol-name (first row)))
                  (second row) (third row)
                  (- (third row) (second row))))
        (let ((only-a (loop for row in rows when (zerop (third row))
                              collect (first row)))
              (only-b (loop for row in rows when (zerop (second row))
                              collect (first row))))
          (when only-a
            (format stream "codes that STOP firing: ~{~(~a~)~^, ~}~%" only-a))
          (when only-b
            (format stream "codes that START firing: ~{~(~a~)~^, ~}~%" only-b))))
      (format stream "pairs whose finding-code SET changed: ~d~%"
              (length code-set-changed))
      (when code-set-changed
        (let ((shown (subseq code-set-changed 0 (min 5 (length code-set-changed)))))
          (dolist (row shown)
            (format stream "    ~a x ~a~%      A ~{~(~a~)~^ ~}~%      B ~{~(~a~)~^ ~}~%"
                    (car (first row)) (cdr (first row))
                    (second row) (third row)))))

      ;; --- per-twin ---------------------------------------------------
      (let* ((ids (remove-duplicates
                   (append (loop for k being the hash-keys of (getf ma :per-twin)
                                 collect k)
                           (loop for k being the hash-keys of (getf mb :per-twin)
                                 collect k))
                   :test #'string=))
             (rows (sort (loop for id in ids
                               for na = (gethash id (getf ma :per-twin) 0)
                               for nb = (gethash id (getf mb :per-twin) 0)
                               unless (= na nb) collect (list id na nb))
                         #'> :key (lambda (r) (abs (- (third r) (second r)))))))
        (format stream "~%-- twins whose match count changed: ~d of ~d --~%"
                (length rows) (length ids))
        (dolist (row (subseq rows 0 (min top (length rows))))
          (format stream "  ~a  ~d -> ~d (~@d)~%"
                  (first row) (second row) (third row)
                  (- (third row) (second row)))))

      (list :gained (length gained) :lost (length lost)
            :moved (length moved) :unchanged unchanged
            :over-bar-a (getf ma :over-bar) :over-bar-b (getf mb :over-bar)
            :code-set-changed (length code-set-changed)))))

(defun cohort-diff-cli ()
  "Entry for deploy/cohort-diff.sh. Options arrive as env vars:
LM_DIFF_SIZE, LM_DIFF_SEED, LM_DIFF_B (scenario name, required),
LM_DIFF_A (scenario name, default baseline), LM_DIFF_BAR, LM_DIFF_TOP."
  (flet ((env (name) (let ((v (uiop:getenv name)))
                       (when (and v (string/= v "")) v))))
    (let ((b (env "LM_DIFF_B")))
      (unless b
        (format *error-output*
                "~&cohort-diff: no scenario given.~%known scenarios: ~{~a~^ ~}~%"
                (scenario-names))
        (uiop:quit 2))
      (cohort-diff :size (if (env "LM_DIFF_SIZE")
                             (parse-integer (env "LM_DIFF_SIZE")) 600)
                   :seed (if (env "LM_DIFF_SEED")
                             (parse-integer (env "LM_DIFF_SEED")) 1)
                   :a (scenario (or (env "LM_DIFF_A") "baseline"))
                   :b (scenario b)
                   :bar (if (env "LM_DIFF_BAR")
                            (let ((*read-eval* nil))
                              (read-from-string (env "LM_DIFF_BAR")))
                            0.75)
                   :top (if (env "LM_DIFF_TOP")
                            (parse-integer (env "LM_DIFF_TOP")) 12))
      (values))))
