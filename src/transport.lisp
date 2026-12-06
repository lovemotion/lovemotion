;;;; transport.lisp — moving courier bytes (COURIER.md, action #4 second half).
;;;;
;;;; This file implements COURIER.md exactly; when that document changes,
;;;; this file changes with it. Two transports behind one protocol:
;;;;
;;;;   local-transport   — a directory. Real code, fully tested; also the
;;;;                       dev/debug transport (drop a batch file in, run).
;;;;   spaces-transport  — DigitalOcean Spaces via zs3 (S3-compatible).
;;;;                       A thin mapping onto the same protocol; goes
;;;;                       live the moment bucket + credentials exist.
;;;;
;;;; Everything above the protocol (key naming, cursor logic, ship/fetch)
;;;; is transport-agnostic and pure where possible, so the local tests
;;;; exercise the same code paths Spaces will run.

(defpackage :lovemotion.transport
  (:use :cl)
  (:export ;; protocol
           #:courier-put
           #:courier-get
           #:courier-list
           ;; transports
           #:make-local-transport
           #:make-spaces-transport
           #:make-spaces-transport-from-env
           ;; key logic (pure)
           #:lane
           #:*lane*
           #:*lanes*
           #:matches-prefix
           #:twins-prefix
           #:matches-key
           #:twin-batch-key
           #:keys-after
           ;; high level
           #:ship-matches
           #:new-twin-batch-keys
           #:fetch-twin-batch))

(in-package :lovemotion.transport)

;;; ---------------------------------------------------------------------
;;; Key logic — pure functions, no I/O. Lexicographic = chronological is
;;; the property the cursor handshake rides on; guard it here.
;;; ---------------------------------------------------------------------

;;; ---------------------------------------------------------------------
;;; The LANE
;;;
;;; One knob, two derived prefixes. Deliberately NOT two independent
;;; environment variables: with two you can set `twins/test/' against
;;; `matches/v1/' and spend an evening wondering why HeyU never sees
;;; anything. With one, a mismatched pair is unrepresentable.
;;;
;;; "v1"   — the production lane. Real twins from real HeyU users in,
;;;          real matches out, which HeyU resolves to real people.
;;; "test" — the shared test lane. Invented twins in, matches out, read
;;;          by HeyU's reader. Same bucket, same codec, same handshake,
;;;          same key format — a completely separate conversation.
;;;
;;; The allowlist is the point: a typo must not silently create a third
;;; lane that nobody is reading, and a lane name reaches a URL path, so
;;; it is never interpolated unchecked.
;;;
;;; Which lane may talk to which DATABASE is not decided here — that
;;; cross-check lives in `lovemotion.batch:assert-lane', because only
;;; the batch knows both halves.
;;; ---------------------------------------------------------------------

(defparameter *lanes* '("v1" "test")
  "The only lane names that exist. Adding one is a COURIER.md change
first: both sides must agree on a prefix before either writes to it.")

(defparameter *lane* nil
  "Overrides LM_COURIER_LANE when non-nil. For tests and the REPL;
every shipping path leaves this alone and sets the environment.")

(defun lane ()
  "The active lane, from *LANE* or LM_COURIER_LANE, defaulting to v1.
Defaults to production on purpose: a missing variable must not quietly
redirect real twins into a test prefix where nobody would look for
them. The test lane is always an explicit act."
  (let ((v (or *lane*
               (let ((e (uiop:getenv "LM_COURIER_LANE")))
                 (and e (plusp (length e)) e))
               "v1")))
    (unless (member v *lanes* :test #'string=)
      (error "LM_COURIER_LANE=~s is not a lane. Known lanes: ~{~s~^, ~}. ~
              A lane name becomes part of a bucket key, so it is checked ~
              against an allowlist rather than interpolated."
             v *lanes*))
    v))

(defun matches-prefix () (format nil "matches/~a/" (lane)))
(defun twins-prefix () (format nil "twins/~a/" (lane)))

(defun utc-stamp (universal-time)
  "Basic ISO-8601 UTC: 20260704T031500Z. Fixed width so keys sort."
  (multiple-value-bind (sec min hour day month year)
      (decode-universal-time universal-time 0)
    (format nil "~4,'0d~2,'0d~2,'0dT~2,'0d~2,'0d~2,'0dZ"
            year month day hour min sec)))

(defun id-slug (prefix id)
  "run-000042 / batch-000117; string ids (e.g. \"run-local-0\") pass
through — they already carry their own name."
  (etypecase id
    (integer (format nil "~a-~6,'0d" prefix id))
    (string id)))

(defun matches-key (run-id shipped-at)
  (format nil "~a~a-~a.msgpack"
          (matches-prefix) (utc-stamp shipped-at) (id-slug "run" run-id)))

(defun twin-batch-key (batch-id generated-at)
  (format nil "~a~a-~a.msgpack"
          (twins-prefix) (utc-stamp generated-at) (id-slug "batch" batch-id)))

(defun keys-after (keys cursor)
  "Keys strictly after CURSOR (nil = everything), lexicographic order —
the consumer-side half of the COURIER.md handshake."
  (sort (remove-if-not (lambda (key)
                         (or (null cursor) (string> key cursor)))
                       (coerce keys 'list))
        #'string<))

;;; ---------------------------------------------------------------------
;;; Protocol
;;; ---------------------------------------------------------------------

(defgeneric courier-put (transport key bytes)
  (:documentation "Store BYTES at KEY. One payload = one object; the put
is the entire publish — no markers, no manifests."))

(defgeneric courier-get (transport key)
  (:documentation "Fetch the octets at KEY."))

(defgeneric courier-list (transport prefix)
  (:documentation "All keys under PREFIX, as strings, order unspecified
(KEYS-AFTER owns ordering)."))

;;; ---------------------------------------------------------------------
;;; Local transport — a directory
;;; ---------------------------------------------------------------------

(defstruct (local-transport (:constructor %make-local-transport))
  root)   ; directory pathname

(defun make-local-transport (root)
  (%make-local-transport :root (uiop:ensure-directory-pathname root)))

(defun key-path (transport key)
  (merge-pathnames key (local-transport-root transport)))

(defmethod courier-put ((transport local-transport) key bytes)
  (let ((path (key-path transport key)))
    (ensure-directories-exist path)
    (with-open-file (out path :direction :output
                              :element-type '(unsigned-byte 8)
                              :if-exists :supersede)
      (write-sequence bytes out))
    key))

(defmethod courier-get ((transport local-transport) key)
  (with-open-file (in (key-path transport key)
                      :element-type '(unsigned-byte 8))
    (let ((bytes (make-array (file-length in)
                             :element-type '(unsigned-byte 8))))
      (read-sequence bytes in)
      bytes)))

(defmethod courier-list ((transport local-transport) prefix)
  (let ((root (local-transport-root transport)))
    (loop for path in (directory
                       (merge-pathnames "**/*.msgpack" root))
          for key = (uiop:unix-namestring (uiop:enough-pathname path root))
          when (uiop:string-prefix-p prefix key)
            collect key)))

;;; ---------------------------------------------------------------------
;;; Spaces transport — zs3 against the DO endpoint
;;;
;;; Untestable without bucket + credentials by design; kept to a thin,
;;; obviously-correct mapping for exactly that reason.
;;; ---------------------------------------------------------------------

(defstruct (spaces-transport (:constructor %make-spaces-transport)
                             (:print-object print-spaces-transport))
  bucket
  endpoint
  region
  credentials)   ; (access-key secret-key) — a zs3-acceptable credential

(defun print-spaces-transport (transport stream)
  "Never let the credentials reach a printed representation — an SBCL
backtrace put the live pair into journalctl once (2026-07-12)."
  (print-unreadable-object (transport stream :type t)
    (format stream "~a @ ~a"
            (spaces-transport-bucket transport)
            (spaces-transport-endpoint transport))))

(defun make-spaces-transport (&key bucket endpoint region access-key secret-key)
  (%make-spaces-transport :bucket bucket
                          :endpoint endpoint
                          :region region
                          :credentials (list access-key secret-key)))

(defun make-spaces-transport-from-env ()
  "Configuration enters through the environment (COURIER.md) — domain
code never sees it."
  (flet ((env (name)
           ;; BLANK is as bad as MISSING, and the bare (or (getenv) ...)
           ;; check only caught the latter. An empty LM_SPACES_SECRET
           ;; sails through here and surfaces much later as zs3's
           ;; "SignatureDoesNotMatch" followed by UNSUPPORTED-CREDENTIALS
           ;; — which says nothing about the actual cause. Measured on
           ;; 2026-12-06 03:35:49Z: a production batch failed exactly
           ;; that way while /etc/lovemotion/batch.env was mid-edit, and
           ;; the error named neither the file nor the variable.
           (let ((value (uiop:getenv name)))
             (when (or (null value) (zerop (length (string-trim " " value))))
               (error "~a is ~:[not set~;empty~] — see COURIER.md for the ~
                       required LM_SPACES_* environment. On the droplet ~
                       these come from /etc/lovemotion/batch.env via the ~
                       service unit; a blank line there fails here rather ~
                       than as a signature mismatch later."
                      name value))
             value)))
    (make-spaces-transport :bucket (env "LM_SPACES_BUCKET")
                           :endpoint (env "LM_SPACES_ENDPOINT")
                           :region (env "LM_SPACES_REGION")
                           :access-key (env "LM_SPACES_KEY")
                           :secret-key (env "LM_SPACES_SECRET"))))

(defmacro with-spaces ((transport) &body body)
  ;; Two zs3-vs-Spaces impedance mismatches live here, nowhere else:
  ;; - *use-ssl* defaults to NIL; DO 302-redirects plain HTTP, which
  ;;   zs3 can't follow. HTTPS is mandatory, not a preference.
  ;; - zs3 only puts the bucket in the request path when the endpoint
  ;;   is the matching AWS regional one; any other endpoint is assumed
  ;;   to already carry the bucket, virtual-host style. So the bucket
  ;;   must be baked into the endpoint or it never reaches the wire.
  `(let ((zs3:*credentials* (spaces-transport-credentials ,transport))
         (zs3:*s3-endpoint* (format nil "~a.~a"
                                    (spaces-transport-bucket ,transport)
                                    (spaces-transport-endpoint ,transport)))
         (zs3:*s3-region* (spaces-transport-region ,transport))
         (zs3:*use-ssl* t))
     ,@body))

(defun sha256-hex (bytes)
  (ironclad:byte-array-to-hex-string
   (ironclad:digest-sequence :sha256 bytes)))

(defmethod courier-put ((transport spaces-transport) key bytes)
  (with-spaces (transport)
    (zs3:put-vector bytes (spaces-transport-bucket transport) key
                    :content-type "application/msgpack"
                    :metadata (list (cons "payload-sha256"
                                          (sha256-hex bytes)))))
  key)

(defmethod courier-get ((transport spaces-transport) key)
  (with-spaces (transport)
    (zs3:get-vector (spaces-transport-bucket transport) key)))

(defmethod courier-list ((transport spaces-transport) prefix)
  (with-spaces (transport)
    (map 'list #'zs3:name
         (zs3:all-keys (spaces-transport-bucket transport)
                       :prefix prefix))))

;;; ---------------------------------------------------------------------
;;; High level — what the pipeline actually calls
;;; ---------------------------------------------------------------------

(defun ship-matches (transport payload
                     &key (shipped-at (get-universal-time)))
  "Serialize PAYLOAD and publish it under matches/v1/. Returns the key.
The payload is already PII-free and per-axis-score-free by construction;
transport is a dumb copy."
  (courier-put transport
               (matches-key (getf payload :run-id) shipped-at)
               (lovemotion.courier:payload->bytes payload)))

(defun new-twin-batch-keys (transport cursor)
  "Twin-batch keys strictly after CURSOR (the last key this consumer
processed; nil on first run), oldest first. The caller advances its
cursor only after a batch fully persists — idempotency by batch-id
covers the crash window in between."
  (keys-after (courier-list transport (twins-prefix)) cursor))

(defun fetch-twin-batch (transport key)
  "Fetch + decode one twin batch: (:contract-version _ :batch-id _
:generated-at _ :twins (...)). Decode failures signal
LOVEMOTION.COURIER:TWIN-BATCH-DECODE-ERROR."
  (lovemotion.courier:bytes->twins (courier-get transport key)))
