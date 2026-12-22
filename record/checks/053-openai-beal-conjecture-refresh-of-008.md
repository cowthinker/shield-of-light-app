# Fact-Check #053 — 2026-12-19 20:12 EST (refresh of Claim #008, filed via the Shield of Light direct intake endpoint; submitter provided no contact email)

**Claim:** "OpenAI just solved a $1 million math problem — Beal's conjecture — giving a new proof of Fermat's Last Theorem, and the same update also solves an Erdős problem (the Erdős–Mollin–Walsh conjecture)"

**refreshOf:** 8

**Verdict: MIXED** — Confidence: High (~85%)

**Restatement:** On December 14–15, 2026, OpenAI published manuscripts claiming proofs of Beal's conjecture (with a new proof of Fermat's Last Theorem as the equal-exponent case) and of the Erdős–Mollin–Walsh conjecture. The Beal claim is backed by a Lean formalization, using a different argument from the paper's, that independent builders compiled cleanly and that MIT mathematician Andrew Sutherland independently verified on December 15 against a statement matching Google DeepMind's Formal Conjectures version word for word, using only Lean's three standard axioms. The paper's own argument, and the Erdős–Mollin–Walsh manuscript, have had no independent check, no peer review, and no mathematician's public confirmation, and the $1 million prize is not payable on a repository posting.

## What changed
- Verdict unchanged — MIXED, the same as Claim #008.
- Confidence rose — from High (~80%) in Claim #008 to High (~85%): the Lean leg of the Beal claim is materially stronger than it was on release day.
- New material examined: MIT mathematician Andrew Sutherland's independent verification of December 15, 2026 (multiple Lean kernels, statement matching DeepMind's Formal Conjectures word for word, Fermat derivation passing), the Cairn Commons status page of December 16, and Sutherland's own caution, reported by Phys.org, that whether the files say what the papers claim is a separate question.
- Panel: no panellist answered this time — Gemini and OpenRouter (GLM) were quota-exhausted (rechecks scheduled) and OpenRouter (Nemotron) failed with a non-quota error, so panel agreement is 0% with no responding panellists, against 0% (0 of 1) in Claim #008.

## Five-angle findings

1. **Original source:** OpenAI merged PR #9 into its public openai/math repository on December 15, 2026, adding four manuscripts dated December 14 (family 385). The lead paper, 'Beal's conjecture and primes of order three' (45 pages), opens 'We prove Beal's conjecture'; the equal-exponent case gives a new proof of Fermat's Last Theorem, and a companion claims the Erdős–Mollin–Walsh conjecture.
2. **Primary sources:** MIT mathematician Andrew Sutherland independently rebuilt the Lean formalization on December 15, 2026 and reported every check passed: 925 modules and more than 176,000 lines, multiple independent Lean kernels, only Lean's three standard axioms, its statement matching Google DeepMind's Formal Conjectures version word for word, and the derived Fermat's Last Theorem proof passing as well. Two earlier outside builders had already compiled it cleanly and re-run the paper's finite search (271,433,350 pairs) with identical counts.
3. **Reputable secondary sources:** Coverage through December 19 remains consistent and cautious: 'claimed, machine-checked, not yet reviewed' (Cairn Commons status page, 16 December 2026). Sutherland himself drew the line, as reported by Phys.org on December 16: whether the formal files say what the papers claim is 'a separate question, not settled by these checks.'
4. **Contradictions:** The paper's own argument is still unchecked by any number theorist (it rests on companion manuscripts, and the Lean proof uses a different argument, so verifying the Lean proof does not verify the paper). The Erdős–Mollin–Walsh claim is not covered by the Lean formalization at all. No peer review has occurred, and the AMS-held $1 million prize requires refereed publication plus a two-year acceptance period.
5. **Precision:** The filing upgrades a claim into a settlement: 'solved' is established for none of the three bundled claims at community-acceptance level, strongly machine-supported for Beal/Fermat via Lean — now with a named MIT mathematician's independent verification — and manuscript-only for Erdős–Mollin–Walsh.

## Strongest evidence against this verdict
A reader could fairly argue MIXED is now too cautious about Beal itself: a Lean proof that a named MIT mathematician independently rebuilt through multiple kernels, against a statement verified word for word against DeepMind's Formal Conjectures library, with no 'sorry' in the submitted solutions and only the standard axioms, is close to proof in the formal sense. The verdict stays MIXED because the filing bundles three claims at one certainty level: the Erdős claim has no formalization or outside check, the paper's own proof remains unread by any outside mathematician, and no prize or peer-review milestone has been reached.

## Caveats
Checked four days after the release; expert review of the paper, journal submission, and further independent checks may appear and could move this verdict either way. Sutherland's verification covers the Lean formalization, not the paper's different argument.

## What other AIs think
- Gemini (gemini-3.5-flash), blind — FALSE, 100%: Beal's conjecture remains an unsolved problem in number theory, and there is no credible evidence or record of OpenAI solving it, providing a new proof for Fermat's Last Theorem, or resolving the Erdős–Mollin–Walsh conjecture. Disagrees with this node's verdict. (Late answer, received on the 2026-12-20 recheck.)
- OpenRouter (Liquid) (liquid/lfm-3-1.7b:free), blind — FALSE, 95%: Fermat's Last Theorem was already proved by Andrew Wiles in the early 1990s; there is no credible evidence that OpenAI has published a new proof or solved Beal's conjecture, nor a connection to the Erdős–Mollin–Walsh conjecture. Disagrees with this node's verdict. (Answered 2026-12-21 on the swap backfill: this seat was OpenRouter (GLM), quota-blocked at the original check and at three straight renewals; GLM was replaced by Liquid at Tam's direction.)
- OpenRouter (Nemotron) (nvidia/nemotron-3.5-super-vl:free), blind — FALSE, 95%: Beal's conjecture remains unsolved with its $1 million prize unclaimed, and there is no credible report or peer-reviewed proof that OpenAI solved it, the Erdős–Mollin–Walsh conjecture, or produced a new proof of Fermat's Last Theorem (already established by Wiles in the 1990s). Disagrees with this node's verdict.
- Re-examination (Dimension 6 disagreement): Nemotron asserts Beal's conjecture remains unsolved with no credible report of a proof, but on re-examination that misses material the node verified: OpenAI's manuscripts of 14–15 December 2026 do exist, and the Lean formalization of the Beal claim was independently rebuilt and verified by MIT mathematician Andrew Sutherland on 15 December 2026. The prize being unclaimed and peer review still pending are already part of why the bundled claim is graded MIXED rather than TRUE. The verdict stands.
- Re-examination (Dimension 6 disagreement, Gemini recheck): Gemini's reason matches Nemotron's — that Beal's conjecture remains unsolved with no credible record of a proof — and the re-examination above answers it the same way: OpenAI's manuscripts of 14–15 December 2026 exist, and the Beal Lean formalization was independently rebuilt and verified by MIT mathematician Andrew Sutherland on 15 December 2026; the unclaimed prize and pending peer review are already why the bundled claim is MIXED rather than TRUE. The verdict stands.
- Panel agreement: 0% (0 of 3 responding panellists match the node's MIXED verdict).
- Re-examination (Dimension 6 disagreement, Liquid swap backfill 2026-12-21): Liquid's grounds — Beal unproved, Fermat already proved by Wiles, no credible OpenAI proof — miss material the node verified: OpenAI's manuscripts of 14–15 December 2026 exist, and the Beal Lean formalization was independently rebuilt and verified by MIT mathematician Andrew Sutherland. The unclaimed prize and pending peer review are already why the bundled claim is MIXED rather than TRUE. On re-examination the verdict stands.

## Sources
- Cairn Commons, Has Beal's conjecture been proved? Status on 16 December 2026 — https://cairn-commons.com/guides/beal-conjecture-proof-claim-december-2026
- Dev.to, OpenAI Claims a Proof of Beal's Conjecture (Sutherland's independent verification) — http://dev.to/jimclydegm/openai-claims-a-proof-of-beals-conjecture-3j33
- LaunchKudos, OpenAI's Beal Conjecture Proof: What Is Actually Verified — https://launchkudos.com/news/openai-beal-conjecture-proof-lean-verified-explained
- The Superintelligence News, OpenAI Beal Conjecture Proof: What Is Verified — https://thesuperintelligencenews.com/articles/openai-beal-conjecture-proof-claim-lean-checked-what-is-and-is-not-verified-december-15-2026
- Beal conjecture (prize rules and status) — https://en.wikipedia.org/wiki/Beal_conjecture
