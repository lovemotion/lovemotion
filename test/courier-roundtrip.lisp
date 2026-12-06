;;;; courier-roundtrip.lisp — golden payload through MessagePack and back.
;;;;
;;;; Run: (asdf:test-system :lovemotion/courier)
;;;;
;;;; Deliberately asserts field-by-field against the blessed golden
;;;; values rather than comparing to the output of payload->wire — the
;;;; converter must not be its own oracle.

(defpackage :lovemotion.courier-test
  (:use :cl)
  (:export #:courier-roundtrip-test))

(in-package :lovemotion.courier-test)

(defvar *failures*)

(defun check (label got expected)
  (unless (equalp got expected)
    (push (format nil "~a: expected ~s, got ~s" label expected got)
          *failures*)))

(defun courier-roundtrip-test ()
  (let* ((*failures* '())
         (payload (lovemotion:run-matching lovemotion:*fixture-twins*))
         (wire (lovemotion.courier:bytes->payload
                (lovemotion.courier:payload->bytes payload)))
         (match (aref (gethash "matches" wire) 0))
         (findings (gethash "findings" match))
         (worst (aref findings 0))
         (annotated (aref findings 2)))
    (check "contract-version" (gethash "contract-version" wire) 1)
    (check "run-id" (gethash "run-id" wire) "run-local-0")
    (check "pool-size" (gethash "pool-size" wire) 2)
    ;; conflict-style v2 active since 2026-12-06 (three mid-band cell
    ;; annotations, no score moved; v1 had moved slow-burn x slow-burn on
    ;; 2026-12-01); attachment v1 since 2026-12-05 (two mid-band cell
    ;; annotations). This pin is why the courier test is part of the
    ;; re-blessing checklist: on 2026-12-05 it was found still holding
    ;; pre-12-01 constants, having failed unnoticed because nothing had
    ;; been pushed since July. Grep ALL of test/ when re-blessing.
    (check "matrix-versions/conflict-style"
           (gethash "conflict-style" (gethash "matrix-versions" wire)) 2)
    (check "matrix-versions/attachment"
           (gethash "attachment" (gethash "matrix-versions" wire)) 1)
    (check "matches count" (length (gethash "matches" wire)) 1)
    (check "twin-a" (gethash "twin-a" match) "tw_alpha")
    (check "twin-b" (gethash "twin-b" match) "tw_bravo")
    ;; float32 must round-trip the blessed score exactly. Tracks the
    ;; BASE golden in test/golden.lisp: 0.778125 before coverage
    ;; pricing, 0.7472222 since :prior-weight 1.0 (2026-12-01). Both
    ;; this and the matrix version above were missed in that
    ;; re-blessing, which left this test red for four days — the same
    ;; class of miss as the seed file. When re-blessing a golden,
    ;; grep the whole test/ directory for the old constants.
    (check "score" (gethash "score" match) 0.7472222)
    (check "findings count" (length findings) 3)
    (check "weakest axis" (gethash "axis" worst) "humor")
    (check "weakest code" (gethash "code" worst) "maintenance")
    (check "weakest detail" (gethash "detail" worst) 0.5)
    (check "weakest severity" (gethash "severity" worst) "watch")
    (check "annotated code" (gethash "code" annotated) "asymmetric-pairing")
    (check "annotated detail" (gethash "detail" annotated)
           #("direct-loud" "calm-dissect"))
    ;; attachment v1's mid-band annotation, across the wire. alpha is
    ;; secure and bravo anxious, so this is the cell added 2026-12-05;
    ;; before it, this finding was a generic :maintenance carrying a
    ;; bare score. A categorical PAIR as :detail where a number used to
    ;; be is the shape change HeyU's decoder has to tolerate.
    (let ((attachment (aref findings 1)))
      (check "attachment axis" (gethash "axis" attachment) "attachment")
      (check "attachment code" (gethash "code" attachment) "reassurance-load")
      (check "attachment detail" (gethash "detail" attachment)
             #("secure" "anxious"))
      (check "attachment severity" (gethash "severity" attachment) "watch"))
    (cond ((null *failures*)
           (format t "~&COURIER-ROUNDTRIP-OK (~d bytes)~%"
                   (length (lovemotion.courier:payload->bytes payload)))
           t)
          (t
           (format t "~&COURIER-ROUNDTRIP-FAILED~%~{  ~a~%~}" *failures*)
           nil))))
