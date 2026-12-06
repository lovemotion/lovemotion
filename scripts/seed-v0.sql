-- LoveMotion v0 seed: axis registry, literature-seeded matrices
-- (approved 2026-07-01), and config knobs. Mirrors the in-code values in
-- src/engine.lisp; the adapter tripwires at run start if the active
-- versions here disagree with the engine's *matrix-versions*.

INSERT INTO axes (axis_id, scoring, weight) VALUES
    ('chronotype',      'scalar',       1.0),
    ('home-vs-outside', 'scalar',       1.0),
    ('conflict-style',  'matrix',       1.5),
    ('attachment',      'matrix',       1.5),
    ('ambition',        'scalar-floor', 1.0),
    ('humor',           'tag-set',      1.0),
    ('curiosity',       'scalar',       1.0);

INSERT INTO matrix_cells (axis_id, version, value_a, value_b, score, finding_code, severity) VALUES
    ('conflict-style', 0, 'direct-loud',   'direct-loud',   0.70, NULL, NULL),
    ('conflict-style', 0, 'direct-loud',   'slow-burn',     0.30, NULL, NULL),
    ('conflict-style', 0, 'direct-loud',   'avoid-explode', 0.40, NULL, NULL),
    ('conflict-style', 0, 'direct-loud',   'calm-dissect',  0.80, 'asymmetric-pairing', 'watch'),
    ('conflict-style', 0, 'slow-burn',     'slow-burn',     0.20, 'quiet-cold-war', 'attention'),
    ('conflict-style', 0, 'slow-burn',     'avoid-explode', 0.20, NULL, NULL),
    ('conflict-style', 0, 'slow-burn',     'calm-dissect',  0.60, NULL, NULL),
    ('conflict-style', 0, 'avoid-explode', 'avoid-explode', 0.15, 'mutual-detonation', 'structural'),
    ('conflict-style', 0, 'avoid-explode', 'calm-dissect',  0.50, NULL, NULL),
    ('conflict-style', 0, 'calm-dissect',  'calm-dissect',  0.90, NULL, NULL),

    ('attachment', 0, 'secure',       'secure',       0.90, NULL, NULL),
    ('attachment', 0, 'secure',       'anxious',      0.65, NULL, NULL),
    ('attachment', 0, 'secure',       'avoidant',     0.60, NULL, NULL),
    ('attachment', 0, 'secure',       'disorganized', 0.45, 'stabilizer-load', 'attention'),
    ('attachment', 0, 'anxious',      'anxious',      0.35, NULL, NULL),
    ('attachment', 0, 'anxious',      'avoidant',     0.20, 'pursue-withdraw', 'structural'),
    ('attachment', 0, 'anxious',      'disorganized', 0.20, NULL, NULL),
    ('attachment', 0, 'avoidant',     'avoidant',     0.30, 'intimacy-starved', 'attention'),
    ('attachment', 0, 'avoidant',     'disorganized', 0.25, NULL, NULL),
    ('attachment', 0, 'disorganized', 'disorganized', 0.15, 'dual-disorganized', 'structural'),

    -- attachment v1, active 2026-12-05 (Danny). EVERY SCORE IS
    -- IDENTICAL TO v0: this version annotates the two mid-band cells
    -- and moves nothing, so no match or reveal changes — only what
    -- HeyU is told about them. Above the 0.50 low-band threshold and
    -- carrying no code, secure x anxious and secure x avoidant had
    -- been emitting the same generic ':maintenance' a textbook
    -- secure x secure pair emits. v0 is retained above, never edited.
    ('attachment', 1, 'secure',       'secure',       0.90, NULL, NULL),
    ('attachment', 1, 'secure',       'anxious',      0.65, 'reassurance-load', 'watch'),
    ('attachment', 1, 'secure',       'avoidant',     0.60, 'closeness-asymmetry', 'watch'),
    ('attachment', 1, 'secure',       'disorganized', 0.45, 'stabilizer-load', 'attention'),
    ('attachment', 1, 'anxious',      'anxious',      0.35, NULL, NULL),
    ('attachment', 1, 'anxious',      'avoidant',     0.20, 'pursue-withdraw', 'structural'),
    ('attachment', 1, 'anxious',      'disorganized', 0.20, NULL, NULL),
    ('attachment', 1, 'avoidant',     'avoidant',     0.30, 'intimacy-starved', 'attention'),
    ('attachment', 1, 'avoidant',     'disorganized', 0.25, NULL, NULL),
    ('attachment', 1, 'disorganized', 'disorganized', 0.15, 'dual-disorganized', 'structural');

-- conflict-style v1 — ACTIVE since 2026-12-01. The v0 rows above are
-- retained verbatim: matrices are immutable by rule, so tuning is a NEW
-- version plus a pointer flip, never an edit. Exactly one cell differs
-- from v0: slow-burn x slow-burn 0.20 -> 0.60, Danny's ruling that the
-- HeyU bench is right that two slow-burns are a good pair (cole + dana)
-- against v0's reading of them as a standing quiet cold war. The
-- quiet-cold-war finding is deliberately KEPT at attention — the pair
-- is matchable now, and the maintenance schedule still says out loud
-- that neither of them will raise the hard thing first.
INSERT INTO matrix_cells (axis_id, version, value_a, value_b, score, finding_code, severity) VALUES
    ('conflict-style', 1, 'direct-loud',   'direct-loud',   0.70, NULL, NULL),
    ('conflict-style', 1, 'direct-loud',   'slow-burn',     0.30, NULL, NULL),
    ('conflict-style', 1, 'direct-loud',   'avoid-explode', 0.40, NULL, NULL),
    ('conflict-style', 1, 'direct-loud',   'calm-dissect',  0.80, 'asymmetric-pairing', 'watch'),
    ('conflict-style', 1, 'slow-burn',     'slow-burn',     0.60, 'quiet-cold-war', 'attention'),
    ('conflict-style', 1, 'slow-burn',     'avoid-explode', 0.20, NULL, NULL),
    ('conflict-style', 1, 'slow-burn',     'calm-dissect',  0.60, NULL, NULL),
    ('conflict-style', 1, 'avoid-explode', 'avoid-explode', 0.15, 'mutual-detonation', 'structural'),
    ('conflict-style', 1, 'avoid-explode', 'calm-dissect',  0.50, NULL, NULL),
    ('conflict-style', 1, 'calm-dissect',  'calm-dissect',  0.90, NULL, NULL);

-- conflict-style v2 — ACTIVE since 2026-12-06 (Danny ruled all three
-- cells as proposed). EVERY SCORE IS IDENTICAL TO v1: this version
-- closes the mute mid band in :conflict-style, the half attachment v1
-- deliberately left for its own ruling. The three cells scored at or
-- above low-band-threshold with no annotation, so they emitted only the
-- generic 'maintenance' a textbook-good pairing emits. v1 and v0 are
-- retained above, never edited. Measured annotation-only with
-- cohort-diff before the ruling: no pair moved, matched set identical,
-- 18,969 of 83,648 matches told something different at 1000 twins.
INSERT INTO matrix_cells (axis_id, version, value_a, value_b, score, finding_code, severity) VALUES
    ('conflict-style', 2, 'direct-loud',   'direct-loud',   0.70, 'no-de-escalator', 'watch'),
    ('conflict-style', 2, 'direct-loud',   'slow-burn',     0.30, NULL, NULL),
    ('conflict-style', 2, 'direct-loud',   'avoid-explode', 0.40, NULL, NULL),
    ('conflict-style', 2, 'direct-loud',   'calm-dissect',  0.80, 'asymmetric-pairing', 'watch'),
    ('conflict-style', 2, 'slow-burn',     'slow-burn',     0.60, 'quiet-cold-war', 'attention'),
    ('conflict-style', 2, 'slow-burn',     'avoid-explode', 0.20, NULL, NULL),
    ('conflict-style', 2, 'slow-burn',     'calm-dissect',  0.60, 'surfacing-load', 'attention'),
    ('conflict-style', 2, 'avoid-explode', 'avoid-explode', 0.15, 'mutual-detonation', 'structural'),
    ('conflict-style', 2, 'avoid-explode', 'calm-dissect',  0.50, 'repair-mismatch', 'attention'),
    ('conflict-style', 2, 'calm-dissect',  'calm-dissect',  0.90, NULL, NULL);

INSERT INTO config (key, value) VALUES
    ('schema-version',                 1),
    ('work-ethic-floor',               0.40),
    ('work-ethic-readmit',             0.45),
    ('gate-min-confidence',            0.70),
    ('ambition-floor',                 0.30),
    ('low-band-threshold',             0.50),
    ('min-findings',                   1),
    ('max-findings',                   4),
    -- Coverage pricing, live since 2026-12-01: the composite is shrunk
    -- toward 'prior' by 'prior-weight' units of pseudo-evidence, so thin
    -- or weakly-known evidence lowers the LEVEL and not just the mix.
    -- 1.0 was chosen for a property, not a bench row: at this value the
    -- arithmetic bars ANY single-axis pair from reaching 0.8 however
    -- perfect that axis is, where 0.5 lets one through above ~0.92.
    -- Coupled to HeyU's reveal bar (0.75) — moving one means revisiting
    -- the other. Here rather than only in *default-config* so k is
    -- tunable without an engine deploy, like every other knob.
    ('prior-weight',                   1.0),
    ('prior',                          0.5),
    -- Coverage FLOOR, live since 2026-12-05 (Danny): a pair must share
    -- at least this many scored axes to be a match at all, at any
    -- score. 1 is the original no-evidence guard; 3 bars the two-axis
    -- pairs that were clearing HeyU's 0.75 bar.
    --
    -- This is a structural rule, not a knob to feel out, because
    -- 'prior-weight' CANNOT express it: shrinkage prices total evidence
    -- weight, so perfect agreement on two axes outscores good agreement
    -- on seven at every k, and the k >= 2.5 that finally separates them
    -- also sinks the bench's second good pair below the bar. Coverage
    -- is therefore vetoed like a dealbreaker rather than priced.
    ('min-shared-axes',                3),
    -- Active matrix-version pointers: tuning = INSERT new version rows
    -- above + UPDATE these pointers (the one mutable thing here).
    ('conflict-style-active-version',  2),   -- v2, see the cells above
    ('attachment-active-version',      1);   -- v1, see the cells above
