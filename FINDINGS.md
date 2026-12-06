# LoveMotion Finding Codes

Shared vocabulary between LoveMotion and HeyU. LoveMotion emits
machine-readable codes; **HeyU owns all prose**. The prose layer is
whatever chatbot HeyU is running — Scout as of 2026-12, replacing Lexi
and Atlas — and this contract deliberately does not name it: the
boundary is with HeyU, not with a component HeyU can retire. Nothing in this
document is user-facing copy — it defines what each code *means* so the
prose layer can be written and tested against stable semantics.

## Shape

Every finding is a plist:

```lisp
(:axis <axis-id> :code <code> :detail <code-specific> :severity <severity>)
```

Every match ships **at least 1 and at most 4** findings (`:min-findings`
/ `:max-findings` config). A blank maintenance schedule is a lie: all
relationships require work, so even the strongest match carries its two
relative-weakest axes as `:maintenance` items. Universal notes carry no
stigma — oil-change sticker, not recall notice.

Per-axis scores never cross the boundary. `:detail` is the only
score-adjacent data HeyU receives, and only where the code calls for it.

## Severity (exactly three levels)

| severity | meaning |
|----------|---------|
| `:watch` | Normal maintenance. Nothing is wrong; this is where routine attention goes. |
| `:attention` | A known friction pattern for this pairing. Worth deliberate practice early. |
| `:structural` | A well-documented failure dynamic for this combination. The match may still be strong overall; this dynamic needs active, ongoing management. |

Dedupe: one finding per axis, highest severity wins. Sort: severity
descending, then axis score ascending. Cap: 4.

## Universal codes (any axis)

| code | detail | fires when |
|------|--------|-----------|
| `:maintenance` | axis score (number) | Always: the two relative-weakest axes of the match, even when nothing is wrong. Severity `:watch`. |
| `:low-band` | axis score (number) | Axis scored below `:low-band-threshold` (0.50) in an otherwise-accepted match. Severity `:attention`. |

## Matrix-cell codes (pairing annotations)

These fire from specific value pairings, independent of score. `:detail`
is the pair of categorical values, e.g. `(:direct-loud :calm-dissect)`.

### `:conflict-style`

| code | pairing | severity | dynamic |
|------|---------|----------|---------|
| `:asymmetric-pairing` | direct-loud × calm-dissect | `:watch` | High-functioning but asymmetric: one processes hot, one processes cold. Works well until it doesn't; watch that neither style is being suppressed. |
| `:no-de-escalator` | direct-loud × direct-loud | `:watch` | Both partners process conflict hot and out loud, so nothing accumulates silently — but neither is the one who lowers the temperature. Disagreements resolve fast and at full volume, which works until a round overshoots and there is no brake in the pair. *(conflict v2, 2026-12-06)* |
| `:quiet-cold-war` | slow-burn × slow-burn | `:attention` | Two slow-burners: grievances accumulate silently on both sides with no forcing function to surface them. |
| `:surfacing-load` | slow-burn × calm-dissect | `:attention` | One partner raises things late; the other is willing to work through anything but cannot start until it surfaces. The asymmetry is that the dissecter must keep asking with no prompt, while silence reads to them as nothing being wrong. When it does surface, methodical processing can feel like cross-examination about something already privately decided. *(conflict v2, 2026-12-06)* |
| `:repair-mismatch` | avoid-explode × calm-dissect | `:attention` | The explosion lands on the partner least equipped to read it as urgency rather than disproportion, and their calm can register mid-explosion as indifference, which escalates. The harder half is afterward: one wants to go through what happened, the other wants it never raised again, so the pair has no shared way to close an incident. *(conflict v2, 2026-12-06)* |
| `:mutual-detonation` | avoid-explode × avoid-explode | `:structural` | Both parties avoid until they explode; escalations synchronize with no de-escalator in the pair. |

### `:attachment`

| code | pairing | severity | dynamic |
|------|---------|----------|---------|
| `:reassurance-load` | secure × anxious | `:watch` | The secure partner supplies most of the reassurance. A viable pairing — the secure partner's steadiness is what makes it work — but the supplying is real labour and goes unnoticed precisely because it works. *(attachment v1, 2026-12-05)* |
| `:closeness-asymmetry` | secure × avoidant | `:watch` | One partner's need for closeness meets the other's need for distance, and the secure partner does most of the bridging. Not a failure dynamic; an asymmetry that wants naming before it gets read as indifference. *(attachment v1, 2026-12-05)* |
| `:stabilizer-load` | secure × disorganized | `:attention` | The secure partner carries a persistent stabilizing load; sustainable only if acknowledged. |
| `:pursue-withdraw` | anxious × avoidant | `:structural` | The classic pursue–withdraw loop: anxiety triggers avoidance triggers anxiety. |
| `:intimacy-starved` | avoidant × avoidant | `:attention` | Mutually comfortable distance can quietly become no intimacy at all. |
| `:dual-disorganized` | disorganized × disorganized | `:structural` | Neither partner has a reliable regulation strategy; volatility compounds. |

### The mid band

Matrix annotations started life on the *bad* cells only. Everything
below `:low-band-threshold` (0.50) already emits the generic
`:low-band` at `:attention`, and the top cells (secure × secure,
calm-dissect × calm-dissect) have nothing to say. That left the middle
— cells the matrix has an opinion about, scoring too well for
`:low-band` to fire — emitting nothing but the generic `:maintenance`,
indistinguishable from a textbook-good pairing.

Attachment v1 (2026-12-05) closed that for `:attachment`; conflict v2
(2026-12-06) closed it for `:conflict-style`, annotating direct-loud ×
direct-loud (0.70), slow-burn × calm-dissect (0.60) and avoid-explode ×
calm-dissect (0.50). They were deliberately split — one matrix per
ordinal decision.

**Both live matrices are now annotation-complete**: no cell scores at
or above the low-band threshold while saying nothing, except the two
top cells that genuinely have nothing to say (calm-dissect × calm-
dissect, secure × secure). `test/coverage.lisp` asserts this on every
run, so a future matrix version cannot quietly reintroduce a mute cell.

One cost worth knowing, measured rather than assumed: `:max-findings`
is a hard cap of 4, so **adding an annotation displaces other
annotations at equal severity** — the sort cuts the highest-scoring
axis first. Conflict v2 displaced 93 attachment annotations at 1000
twins. That is the price of saying something, and it is paid
knowingly.

Within an axis, severity now tracks the cell score, which is the
property to preserve when adding codes: `:watch` for workable-but-not-
effortless, `:attention` for a known friction pattern, `:structural`
for a documented failure dynamic.

## Versioning

Matrix cells (and therefore which pairing codes exist) are versioned;
every payload stamps `:matrix-versions`. Adding or changing a code is a
new matrix version, never an edit to an existing one. HeyU should treat
unknown codes as forward-compatible: render generic maintenance prose
keyed on severity until the vocabulary catches up.

**That forward-compatibility is a property of HeyU's implementation,
not a law of the universe.** It is what makes adding a code safe
without a round trip, so it is worth re-checking whenever HeyU replaces
the prose layer — as happened 2026-12 when Scout replaced Lexi and
Atlas. A new implementation inherits the contract but not necessarily
the behaviour. Codes added after the last verified handover, and
therefore the ones a fresh prose layer is least likely to know:

| code | added | note |
|------|-------|------|
| `:quiet-cold-war` | conflict v1, 2026-12-01 | retained from v0, but its cell score moved 0.20 → 0.60, so it now fires on a pairing HeyU sees as *good* |
| `:reassurance-load` | attachment v1, 2026-12-05 | brand new |
| `:closeness-asymmetry` | attachment v1, 2026-12-05 | brand new |
| `:no-de-escalator` | conflict v2, 2026-12-06 | brand new; fires on a pairing HeyU sees as *good* (0.70) |
| `:surfacing-load` | conflict v2, 2026-12-06 | brand new; the most common of the three |
| `:repair-mismatch` | conflict v2, 2026-12-06 | brand new |

Also newly true as of attachment v1: the `:attachment` axis can now
carry a **categorical pair** as `:detail` (e.g. `(:secure :anxious)`)
where before it only ever carried a bare score. `:conflict-style`
already did this, so the shape is not new to the wire — but it is new
on that axis, and a decoder that special-cased attachment details as
numeric would be surprised.

Nothing is live while matching is paused, so this is a "before the pipe
reopens" item, not an outage.
