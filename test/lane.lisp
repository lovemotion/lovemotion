;;;; lane.lisp — the courier lane guards
;;;;
;;;; These are the checks that make a SHARED TEST LANE safe to run on a
;;;; schedule. The courier is one bucket with one key, and the key is
;;;; shared with HeyU, so every dangerous mistake available is a crossed
;;;; wire rather than a bug:
;;;;
;;;;   - test twins drained into the PRODUCTION pool. Not a crash, not a
;;;;     corruption, invisible in every log: invented people silently
;;;;     become eligible for real introductions. And unrecoverable,
;;;;     because `twins' foreign keys are NO ACTION by design.
;;;;   - production twins matched and shipped by a run nobody meant to
;;;;     ship, which HeyU resolves to real users and reveals.
;;;;
;;;; Pure: no network, no database, no credentials. Safe in CI and safe
;;;; on this box, which is the production droplet.

(defpackage :lovemotion.lane-test
  (:use :cl)
  (:export #:lane-test))

(in-package :lovemotion.lane-test)

(defvar *failures* 0)

(defun check (ok fmt &rest args)
  (if ok
      (format t "~&  ok    ~?~%" fmt args)
      (progn (incf *failures*)
             (format t "~&  FAIL  ~?~%" fmt args))))

(defmacro with-env ((&rest bindings) &body body)
  "Set environment variables around BODY and restore them after. Lane
state lives in the environment because that is where the timer puts it,
so the guards must be tested through the environment too."
  (let ((saved (gensym "SAVED")))
    `(let ((,saved (list ,@(loop for (name) in bindings
                                 collect `(cons ,name (uiop:getenv ,name))))))
       (unwind-protect
            (progn ,@(loop for (name value) in bindings
                           collect `(sb-posix:putenv
                                     (format nil "~a=~a" ,name (or ,value ""))))
                   ,@body)
         (dolist (pair ,saved)
           (sb-posix:putenv (format nil "~a=~a" (car pair) (or (cdr pair) ""))))))))

(defun errors-p (thunk)
  (handler-case (progn (funcall thunk) nil)
    (error () t)))

(defun lane-test ()
  (let ((*failures* 0))
    (format t "~&== courier lane guards ==~%")

    (format t "~%-- prefixes derive from one knob --~%")
    (with-env (("LM_COURIER_LANE" "v1"))
      (check (string= (lovemotion.transport:twins-prefix) "twins/v1/")
             "v1 twins prefix is ~a" (lovemotion.transport:twins-prefix))
      (check (string= (lovemotion.transport:matches-prefix) "matches/v1/")
             "v1 matches prefix is ~a" (lovemotion.transport:matches-prefix)))
    (with-env (("LM_COURIER_LANE" "test"))
      (check (string= (lovemotion.transport:twins-prefix) "twins/test/")
             "test twins prefix is ~a" (lovemotion.transport:twins-prefix))
      (check (string= (lovemotion.transport:matches-prefix) "matches/test/")
             "test matches prefix is ~a" (lovemotion.transport:matches-prefix)))
    ;; A missing variable must mean PRODUCTION, not test: real twins
    ;; quietly redirected into a test prefix is a silent outage.
    (with-env (("LM_COURIER_LANE" ""))
      (check (string= (lovemotion.transport:lane) "v1")
             "unset LM_COURIER_LANE defaults to v1, not test"))

    (format t "~%-- a lane name is allowlisted, never interpolated --~%")
    (dolist (bad '("v2" "prod" "../v1" "test/" "TEST" "v1 "))
      (with-env (("LM_COURIER_LANE" bad))
        (check (errors-p (lambda () (lovemotion.transport:lane)))
               "~s is refused" bad)))

    (format t "~%-- crossed lanes are refused --~%")
    (with-env (("LM_COURIER_LANE" "test") ("LM_DB_NAME" "lovemotion_v0"))
      (check (errors-p #'lovemotion.batch:assert-lane)
             "test lane against the PRODUCTION database is refused"))
    (with-env (("LM_COURIER_LANE" "v1") ("LM_DB_NAME" "lovemotion_lab"))
      (check (errors-p #'lovemotion.batch:assert-lane)
             "production lane against a LAB database is refused"))
    ;; Suffix check, not substring: the lab guard's own convention.
    (with-env (("LM_COURIER_LANE" "test") ("LM_DB_NAME" "prod_labs"))
      (check (errors-p #'lovemotion.batch:assert-lane)
             "test lane against `prod_labs' is refused (suffix, not substring)"))
    (with-env (("LM_COURIER_LANE" "test") ("LM_DB_NAME" "lovemotion_lab"))
      (check (not (errors-p #'lovemotion.batch:assert-lane))
             "test lane against lovemotion_lab is allowed"))
    (with-env (("LM_COURIER_LANE" "v1") ("LM_DB_NAME" "lovemotion_v0"))
      (check (not (errors-p #'lovemotion.batch:assert-lane))
             "production lane against lovemotion_v0 is allowed"))
    ;; The default must be safe too: no LM_DB_NAME means production.
    (with-env (("LM_COURIER_LANE" "test") ("LM_DB_NAME" ""))
      (check (errors-p #'lovemotion.batch:assert-lane)
             "test lane with LM_DB_NAME unset is refused (default is prod)"))

    (format t "~%-- the ship kill-switch defaults to OFF --~%")
    (with-env (("LM_COURIER_SHIP" ""))
      (check (not (lovemotion.batch:ship-enabled-p))
             "unset LM_COURIER_SHIP means do not ship"))
    (with-env (("LM_COURIER_SHIP" "0"))
      (check (not (lovemotion.batch:ship-enabled-p)) "0 means do not ship"))
    (dolist (off '("no" "false" "off" "" "nope" "2"))
      (with-env (("LM_COURIER_SHIP" off))
        (check (not (lovemotion.batch:ship-enabled-p))
               "~s does not enable shipping" off)))
    (dolist (on '("1" "yes" "true" "on" "YES" "True"))
      (with-env (("LM_COURIER_SHIP" on))
        (check (lovemotion.batch:ship-enabled-p)
               "~s enables shipping" on)))

    (format t "~%~[all lane guards held~:;~:*~d FAILED~]~%" *failures*)
    (zerop *failures*)))
