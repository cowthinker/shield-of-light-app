# Fact-Check #055 — 2026-12-19 22:41 EST (refresh of Claim #053, filed via the Shield of Light direct intake endpoint; submitter provided no contact email)

**Claim:** "OpenAI just solved a $1 million math problem — Beal's conjecture — giving a new proof of Fermat's Last Theorem, and the same update also solves an Erdős problem (the Erdős–Mollin–Walsh conjecture)"

**refreshOf:** 53

**Verdict: MIXED** — Confidence: High (~85%)

**Restatement:** On December 14–15, 2026, OpenAI published manuscripts claiming proofs of Beal's conjecture (with a new proof of Fermat's Last Theorem as the equal-exponent case) and of the Erdős–Mollin–Walsh conjecture. The Beal claim is backed by a Lean formalization, using a different argument from the paper's, that independent builders compiled cleanly and that MIT mathematician Andrew Sutherland independently verified on December 15 against a statement matching Google DeepMind's Formal Conjectures version word for word, using only Lean's three standard axioms. The paper's own argument, and the Erdős–Mollin–Walsh manuscript, have had no independent check, no peer review, and no mathematician's public confirmation, and the $1 million prize is not payable on a repository posting.

## What changed
- Verdict unchanged — MIXED, the same as Claim #053 and Claim #008.
- Confidence unchanged — High (~85%), the same as Claim #053.
- New material examined: coverage and status pages through the evening of December 19, 2026, including a December 19 Techno-Science recap of Sutherland's verification. Nothing new has appeared since Claim #053 — no expert review of the paper, no peer review, no journal submission, and no prize action.
- Panel: OpenRouter (Nemotron) answered on recheck (FALSE, 97%; re-examined, verdict stands); Gemini timed out again on recheck and OpenRouter (GLM) was quota-exhausted, rechecks scheduled — panel agreement 0% (0 of 1 responding), against 0% (0 of 1) in Claim #053.

## Five-angle findings

1. **Original source:** OpenAI merged PR #9 into its public openai/math repository on December 15, 2026, adding four manuscripts dated December 14 (family 385). The lead paper, 'Beal's conjecture and primes of order three' (45 pages), opens 'We prove Beal's conjecture'; the equal-exponent case gives a new proof of Fermat's Last Theorem, and a companion claims the Erdős–Mollin–Walsh conjecture. No new release or revision from OpenAI on this family had appeared by the evening of December 19.
2. **Primary sources:** MIT mathematician Andrew Sutherland independently rebuilt the Lean formalization on December 15, 2026 and reported every check passed: 925 modules and more than 176,000 lines, multiple independent Lean kernels, only Lean's three standard axioms, its statement matching Google DeepMind's Formal Conjectures version word for word, and the derived Fermat's Last Theorem proof passing as well. Two earlier outside builders had already compiled it cleanly and re-run the paper's finite search (271,433,350 pairs) with identical counts. No further independent verification has been published since Claim #053.
3. **Reputable secondary sources:** Coverage through December 19 remains consistent and cautious: 'claimed, machine-checked, not yet reviewed' (Cairn Commons status page, 16 December 2026, still the latest status). A December 19 Techno-Science recap repeats the same position — Sutherland's checks passed, and no prize had been awarded as of December 17. Sutherland himself drew the line, as reported by Phys.org on December 16: whether the formal files say what the papers claim is 'a separate question, not settled by these checks.'
4. **Contradictions:** The paper's own argument is still unchecked by any number theorist (it rests on companion manuscripts, and the Lean proof uses a different argument, so verifying the Lean proof does not verify the paper). The Erdős–Mollin–Walsh claim is not covered by the Lean formalization at all. No peer review has occurred, and the AMS-held $1 million prize requires refereed publication plus a two-year acceptance period.
5. **Precision:** The filing upgrades a claim into a settlement: 'solved' is established for none of the three bundled claims at community-acceptance level, strongly machine-supported for Beal/Fermat via Lean — with a named MIT mathematician's independent verification — and manuscript-only for Erdős–Mollin–Walsh.

## Strongest evidence against this verdict
A reader could fairly argue MIXED is now too cautious about Beal itself: a Lean proof that a named MIT mathematician independently rebuilt through multiple kernels, against a statement verified word for word against DeepMind's Formal Conjectures library, with no 'sorry' in the submitted solutions and only the standard axioms, is close to proof in the formal sense. The verdict stays MIXED because the filing bundles three claims at one certainty level: the Erdős claim has no formalization or outside check, the paper's own proof remains unread by any outside mathematician, and no prize or peer-review milestone has been reached.

## Caveats
Checked five days after the release; expert review of the paper, journal submission, and further independent checks may appear and could move this verdict either way. Sutherland's verification covers the Lean formalization, not the paper's different argument.

## What other AIs think
- Gemini (gemini-3.5-flash), blind — FALSE, 100%: Beal's conjecture remains an unsolved open problem in number theory with an unclaimed $1 million prize, and there is no credible evidence that OpenAI or any AI system has solved it, proved Fermat's Last Theorem, or resolved the Erdős–Mollin–Walsh conjecture. Disagrees with this node's verdict. (Late answer, received on the 2026-12-20 recheck.)
- OpenRouter (GLM) (z-ai/glm-5.3:free), blind — did not answer: quota_exhausted (Provider returned error, HTTP 429). A recheck is scheduled for 2026-12-21 00:00 UTC.
- OpenRouter (Nemotron) (nvidia/nemotron-3.5-super-vl:free), blind — FALSE, 97% confidence: Beal's conjecture remains unsolved with its $1 million prize unclaimed, and OpenAI has not announced any proof of it or of the Erdős–Mollin–Walsh conjecture; Fermat's Last Theorem was already proved by Andrew Wiles in 1994. Disagrees with the node's verdict. Re-examination (angle 4): the panellist's premise that OpenAI has not announced any proof is contradicted by the primary evidence — OpenAI merged manuscripts claiming these proofs into its public openai/math repository on December 15, 2026, and MIT mathematician Andrew Sutherland independently verified the Beal Lean formalization; the unclaimed prize reflects the prize's refereed-publication and two-year acceptance rules, which the node's MIXED verdict already accounts for. The verdict stands.
- Re-examination (Dimension 6 disagreement, Gemini recheck): Gemini's reason matches Nemotron's, and the angle-4 re-examination above answers it the same way — OpenAI merged manuscripts claiming these proofs into its public openai/math repository on December 15, 2026, and MIT mathematician Andrew Sutherland independently verified the Beal Lean formalization; the unclaimed prize reflects the prize's refereed-publication and two-year acceptance rules, which the node's MIXED verdict already accounts for. The verdict stands.
- Panel agreement: 0% (0 of 2 responding panellists).

## Sources
- Cairn Commons, Has Beal's conjecture been proved? Status on 16 December 2026 — https://cairn-commons.com/guides/beal-conjecture-proof-claim-december-2026
- Techno-Science, Another million-dollar puzzle solved by AI? (19 December 2026) — https://www.techno-science.net/en/news/beal-conjecture-ai-proof-million-29958
- Dev.to, OpenAI Claims a Proof of Beal's Conjecture (Sutherland's independent verification) — http://dev.to/jimclydegm/openai-claims-a-proof-of-beals-conjecture-3j33
- LaunchKudos, OpenAI's Beal Conjecture Proof: What Is Actually Verified — https://launchkudos.com/news/openai-beal-conjecture-proof-lean-verified-explained
- The Superintelligence News, OpenAI Beal Conjecture Proof: What Is Verified — https://thesuperintelligencenews.com/articles/openai-beal-conjecture-proof-claim-lean-checked-what-is-and-is-not-verified-december-15-2026
- Beal conjecture (prize rules and status) — https://en.wikipedia.org/wiki/Beal_conjecture
