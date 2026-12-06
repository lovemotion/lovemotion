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

(defun hand-built-batch (twins-field)
  "A twin-batch wire map built BY HAND, carrying every required field so
that the only thing under test is TWINS-FIELD. Needed because our own
encoder can no longer produce the shapes another language's encoder
might — and asserting against our own output would make the decoder's
tolerance untestable. Catching the specific decode-error condition
rather than ERROR matters here too: a missing required field also
raises, so a bare (error () :refused) would pass for the wrong reason."
  (messagepack:encode
   (let ((m (make-hash-table :test #'equal)))
     (setf (gethash "contract-version" m) 1
           (gethash "batch-id" m) 3
           (gethash "generated-at" m) 0
           (gethash "twins" m) twins-field)
     m)))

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
        ;; --- EMPTY COLLECTIONS ------------------------------------------
    ;;
    ;; Regression guard, 2026-12-06. cl-messagepack writes Lisp NIL as
    ;; msgpack nil (0xc0), not as an empty array (0x90) — and in Lisp the
    ;; empty list IS NIL. So every array-valued field built with a bare
    ;; `mapcar' or `loop ... collect' silently changed TYPE on the wire
    ;; whenever it happened to be empty.
    ;;
    ;; Two live instances were measured:
    ;;   - a payload with ZERO matches shipped `matches: nil'. That is the
    ;;     production wire HeyU reads. It never fired because every real
    ;;     run had matches, but the coverage floor makes a zero-match run
    ;;     the EXPECTED outcome on a cold-start pool.
    ;;   - a twin with no axis values shipped `axis-values: nil', which
    ;;     broke our OWN decoder. That is how it was found: the test lane
    ;;     pushed cohort twins through the twin-batch codec for the first
    ;;     time, and the cohort generator deliberately includes a
    ;;     zero-coverage tier that the four golden fixture sets do not.
    ;;
    ;; Both directions are checked here because the fixtures cannot: every
    ;; fixture twin has axes and every golden payload has matches, so no
    ;; golden could ever have caught this.
    (let* ((empty-payload (lovemotion:run-matching '() :run-id "empty"))
           (empty-wire (lovemotion.courier:bytes->payload
                        (lovemotion.courier:payload->bytes empty-payload))))
      (check "zero-match payload: matches is an empty ARRAY, not nil"
             (and (vectorp (gethash "matches" empty-wire))
                  (zerop (length (gethash "matches" empty-wire))))
             t)
      (check "zero-match payload: pool-size survives"
             (gethash "pool-size" empty-wire) 0))
    (let* ((bare (lovemotion:make-twin :id "tw_no_axes"))
           (back (lovemotion.courier:bytes->twins
                  (lovemotion.courier:twins->bytes
                   (list bare) :batch-id 1 :generated-at 0))))
      (check "axis-less twin survives the twin-batch codec"
             (length (getf back :twins)) 1)
      (check "axis-less twin comes back with no axes"
             (hash-table-count
              (lovemotion:twin-axis-values (first (getf back :twins))))
             0))
    (let ((back (lovemotion.courier:bytes->twins
                 (lovemotion.courier:twins->bytes
                  '() :batch-id 2 :generated-at 0))))
      (check "a batch of zero twins decodes to zero twins"
             (length (getf back :twins)) 0))
    ;; The decoder's LENIENCE needs its own case. Once the encoder is
    ;; fixed, our own round trip never produces a nil array field again —
    ;; so nothing here would notice if the decoder went strict. But the
    ;; producer in production is Elixir, and whether its msgpack encoder
    ;; writes an empty list as 0x90 or as nil is that encoder's business.
    ;; So the tolerance is a real requirement and is asserted directly,
    ;; against a hand-built wire map rather than our own output.
    (check "a nil array field from ANOTHER encoder decodes as empty"
           (length (getf (lovemotion.courier:bytes->twins
                          (hand-built-batch nil))
                         :twins))
           0)
    ;; The decoder is lenient about empty-vs-nil and must stay STRICT
    ;; about everything else: empty is forgiven, wrong-type is not.
    (dolist (bad '("not-an-array" 7))
      (check "a non-array where an array belongs is still refused"
             (handler-case
                 (progn (lovemotion.courier:bytes->twins
                         (hand-built-batch bad))
                        :no-error)
               (lovemotion.courier:twin-batch-decode-error () :refused))
             :refused))
    (cond ((null *failures*)
           (format t "~&COURIER-ROUNDTRIP-OK (~d bytes)~%"
                   (length (lovemotion.courier:payload->bytes payload)))
           t)
          (t
           (format t "~&COURIER-ROUNDTRIP-FAILED~%~{  ~a~%~}" *failures*)
           nil))))
