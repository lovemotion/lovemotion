;;;; lab.lisp — synthetic cohorts through the real Postgres path.
;;;;
;;;; lovemotion/cohort runs a cohort purely in memory, which answers
;;;; questions about the ENGINE. This runs one through the adapter — the
;;;; append-only axis_values log, the as-of read, the runs table, the
;;;; frozen pool, stored results, replay — which answers questions about
;;;; the SYSTEM. Both are the clean room; neither can ship anything,
;;;; because neither depends on lovemotion/transport.
;;;;
;;;; SAFETY: this box is also the production droplet, and lovemotion_v0
;;;; is the live database the nightly courier batch feeds. Everything
;;;; here that writes calls ASSERT-LAB-DB first, which refuses unless
;;;; the connected database name contains "lab". A misread environment
;;;; variable therefore errors instead of putting invented people into
;;;; the real pool — where, if matching were ever switched back on, they
;;;; could be scored and shipped to HeyU as if they were somebody.
;;;;
;;;; Set up the database once with scripts/create-lab-db.sh.
;;;; Driven by deploy/lab-run.sh, which pins LM_DB_NAME for you.

(defpackage :lovemotion.lab
  (:use :cl)
  (:export #:assert-lab-db
           #:lab-load
           #:lab-run
           #:lab-truncate
           #:lab-cli))

(in-package :lovemotion.lab)

;;; ---------------------------------------------------------------------
;;; The guard
;;; ---------------------------------------------------------------------

(defparameter *lab-db-marker* "_lab"
  "A database is a lab database only if its name ENDS with this (or is
exactly \"lab\"). Deliberately a name check rather than a flag: a flag
can be passed by accident, a database called lovemotion_v0 cannot be
renamed by accident. A suffix rather than a substring, so that a name
like prod_labs — which merely contains it — is still refused.")

(defun current-db-name ()
  (first lovemotion.db:*db-spec*))

(defun lab-db-p (&optional (name (current-db-name)))
  (and (stringp name)
       (let ((n (string-downcase name)))
         (or (string= n "lab")
             (and (> (length n) (length *lab-db-marker*))
                  (string= *lab-db-marker* n
                           :start2 (- (length n)
                                      (length *lab-db-marker*))))))))

(defun assert-lab-db ()
  "Refuse to write anywhere but a lab database."
  (let ((name (current-db-name)))
    (unless (lab-db-p name)
      (error "REFUSING to write invented people into ~s.~@
              This is not a lab database (its name must contain ~s).~@
              If you meant the lab, run deploy/lab-run.sh, or set~@
              LM_DB_NAME=lovemotion_lab. If you meant production: no."
             name *lab-db-marker*))
    name))

;;; ---------------------------------------------------------------------
;;; Loading a cohort
;;; ---------------------------------------------------------------------

(defun store-cohort (twins)
  "Write TWINS into the lab database as ordinary observations — the same
seams the courier drain uses, so the rows are indistinguishable in shape
from real ones. observed_at is left to the DB's now()."
  (dolist (twin twins)
    (lovemotion.db:store-twin (lovemotion:twin-id twin))
    (loop for av being the hash-values of (lovemotion:twin-axis-values twin)
          do (lovemotion.db:record-axis-value
              (lovemotion:twin-id twin)
              (lovemotion:axis-value-axis-id av)
              (lovemotion:axis-value-value av)
              :confidence (lovemotion:axis-value-confidence av)
              :provenance (lovemotion:axis-value-provenance av)))))

(defun lab-truncate ()
  "Empty the lab database of people and results, keeping the registry
\(axes, matrix_cells, config). Guarded."
  (assert-lab-db)
  (lovemotion.db:with-db
    (postmodern:with-transaction (tx)
      (declare (ignorable tx))
      (postmodern:query
       "TRUNCATE match_results, run_twins, runs, axis_values, twins
        RESTART IDENTITY" :none)))
  (values))

(defun lab-load (&key (size 200) (seed 1) (reset t) (stream *standard-output*))
  "Generate a cohort and load it into the lab database. With :reset
\(the default) the lab is emptied first, so a seed always produces the
same pool rather than piling cohorts on top of each other."
  (let ((name (assert-lab-db)))
    (when reset (lab-truncate))
    (let ((twins (lovemotion.cohort:make-cohort :size size :seed seed)))
      (lovemotion.db:with-db
        (postmodern:with-transaction (tx)
          (declare (ignorable tx))
          (store-cohort twins)))
      (format stream "~&loaded ~d invented twins (seed ~d) into ~a~%"
              size seed name)
      (length twins))))

;;; ---------------------------------------------------------------------
;;; Running one through the adapter
;;; ---------------------------------------------------------------------

(defun lab-run (&key (stream *standard-output*) (verify t))
  "Run the full DB path over whatever is in the lab: create a run,
freeze the pool, score, persist. Then, with :verify, replay that run
from its own frozen inputs and assert bit-for-bit equality — the
reproducibility guarantee, exercised on a real pool instead of three
fixtures."
  (assert-lab-db)
  (let* ((payload (lovemotion.db:run-matching-from-db))
         (run-id (getf payload :run-id))
         (matches (getf payload :matches)))
    (format stream "~&run ~a | pool ~d | ~d matches~%"
            run-id (getf payload :pool-size) (length matches))
    (when matches
      (let ((scores (sort (mapcar (lambda (m) (getf m :score)) matches) #'<)))
        (format stream "score: min ~,3f  median ~,3f  max ~,3f~%"
                (first scores)
                (elt scores (floor (length scores) 2))
                (first (last scores)))))
    (when verify
      (let ((replayed (lovemotion.db:replay-run run-id)))
        (if (equal payload replayed)
            (format stream "replay: bit-for-bit identical~%")
            (progn
              (format stream "REPLAY MISMATCH — the run is not reproducible~%")
              (error "LAB-REPLAY-MISMATCH for run ~a" run-id)))))
    payload))

(defun lab-cli ()
  "Entry for deploy/lab-run.sh. LM_LAB_SIZE, LM_LAB_SEED, LM_LAB_KEEP."
  (let* ((size (parse-integer (or (uiop:getenv "LM_LAB_SIZE") "200")))
         (seed (parse-integer (or (uiop:getenv "LM_LAB_SEED") "1")))
         (keep (let ((k (uiop:getenv "LM_LAB_KEEP")))
                 (and k (string/= k "") (string/= k "0")))))
    (format t "~&== LoveMotion lab (database path) ==~%")
    (format t "database: ~a~%" (assert-lab-db))
    (lab-load :size size :seed seed :reset (not keep))
    (lab-run)
    (values)))
