# Fact-Check #031 — 2026-12-17 23:44 EST (refresh of Claim #004; filed via the Shield of Light direct intake endpoint)

**Claim:** "A Facebook post shares a genuine paper, “Oogiri-Master: Benchmarking Humor Understanding via Oogiri” by Murakami, Kamigaito, Takamura and Okumura, introducing a benchmark and dataset for evaluating humour understanding in LLMs, on which state-of-the-art models approach human performance."

**refreshOf:** 4

**Verdict: TRUE** — Confidence: High (~95%)

**Restatement:** An arXiv preprint (2512.21494, Dec 2025) by Murakami, Kamigaito, Takamura, and Okumura introduces Oogiri-Master and Oogiri-Corpus for evaluating LLM humour understanding on Japanese Oogiri, and its authors report that state-of-the-art models approach human performance on it.

## What changed
- Verdict unchanged — TRUE, the same as Claim #004.
- Confidence unchanged — High (~95%), the same as Claim #004.
- New material examined: the live arXiv record and full text were re-read for this refresh and match Claim #004 exactly — same identifier, title, authors, and abstract; the follow-on paper "Who Laughs with Whom?" (arXiv:2601.03103) still cites and extends Oogiri-Corpus (908 prompts, 82,536 responses). No correction, retraction, or revised version was found.
- Panel moved: Claim #004 predates the recorded panel in its file, so no panel agreement was on record for it. This refresh ran the panel: OpenRouter agreed (TRUE, 90%), Gemini disagreed (FALSE, 95%) on a mistaken alternate-paper argument — re-examined against the arXiv record and rejected, as detailed below — so panel agreement is 50% (1 of 2).

## Five-angle findings

1. **Original source:** The paper itself is on arXiv as arXiv:2512.21494, "Oogiri-Master: Benchmarking Humor Understanding via Oogiri," submitted 25 Dec 2025, authors Soichiro Murakami, Hidetaka Kamigaito, Hiroya Takamura, and Manabu Okumura — exactly the title, author list, and affiliations shown in the Facebook screenshot in Claim #004.
2. **Primary sources:** The arXiv record and full text confirm the abstract as screenshotted: each Oogiri prompt is paired with approximately 100 diverse candidate responses, rated independently by approximately 100 human judges without access to others' ratings; the authors analyse linguistic factors associated with funniness, benchmark a range of LLMs against human baselines, and report that state-of-the-art models approach human performance and that insight-augmented prompting improves performance. DOI: 10.48550/arXiv.2512.21494.
3. **Reputable secondary sources:** Independent indexes and follow-on work corroborate the paper rather than merely repeating the post: arXiv search, SciRate, and alphaXiv list the same paper, authors, and date, and the later paper by the same authors, "Who Laughs with Whom?" (arXiv:2601.03103), cites and extends Oogiri-Corpus (908 prompts, 82,536 responses). No source disputes the paper's existence or attribution.
4. **Contradictions:** None found against existence or presentation: no retraction, no corrected author list, no claim of a fabricated paper. The Gemini panellist's dissent (see "What other AIs think") was treated as an angle-4 challenge and re-examined: it asserted the relevant benchmark paper is a different work by different authors and that models perform significantly below humans — the live arXiv record for 2512.21494 shows the exact title and authors in the claim, and its abstract states the "approach human performance" finding in terms, so the challenge fails and the verdict stands. The remaining limits are of a different kind — this is a single, self-published preprint whose benchmark results have not been independently replicated.
5. **Precision:** The post itself adds no caption, exaggeration, or gloss — it presents the paper's first page unaltered, and the screenshot matches the original. The claim as restated in the library is precise about what is certified: the paper is genuine and accurately presented, and "approach human performance" is the authors' reported result.

## Strongest evidence against this verdict
The verdict certifies that the paper is real and accurately presented — it cannot certify that the paper's conclusions are correct. It is a non-peer-reviewed preprint, the benchmark and dataset are the authors' own, and no independent team has yet reproduced the headline result. If a reader takes the post as proof that "LLMs nearly match humans at humour," that stronger claim remains UNVERIFIABLE on current evidence.

## Caveats
arXiv listing is not peer review. Dates and metadata are as recorded by arXiv. The Facebook post carried no text claim of its own, so this check covers the claim the shared screenshot presents.

## What other AIs think
- Gemini (gemini-3.5-flash), blind — shown the claim only, never this node's verdict or evidence. Verdict: FALSE, confidence 95%. Decisive reason: it held that the claim misidentifies the paper's title and authors and that models perform significantly below human levels on humour benchmarks. **Disagrees with this node's verdict.** Treated as an angle-4 challenge and re-examined: the arXiv record for arXiv:2512.21494 gives exactly the title and the four authors named in the claim, and its abstract reports that state-of-the-art models approach human performance — the dissent rests on a different paper, so the verdict stands.
- OpenRouter (nvidia/nemotron-3-ultra-550b-a55b:free), blind — shown the claim only. Verdict: TRUE, confidence 90%. Decisive reason: the named paper by the named authors is a genuine publication introducing a Japanese humour-understanding benchmark based on Oogiri, and its results show state-of-the-art LLMs approaching human-level performance. **Agrees with this node's verdict.**
- Panel agreement: 50% (1 of 2 responding panellists matches the node's TRUE verdict).

## Sources
- The paper (arXiv abstract page) — https://arxiv.org/abs/2512.21494
- The paper (arXiv full text) — https://arxiv.org/html/2512.21494
- Follow-on paper citing Oogiri-Corpus — https://arxiv.org/pdf/2601.03103v2
- The Facebook post as filed — https://www.facebook.com/share/1ALVFnuMoE/
