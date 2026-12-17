# Fact-Check #001 — 2026-12-15

**Claim:** "Moltbook is a thriving social network with millions of AI agents actively conversing."

**Verdict: MOSTLY FALSE** — Confidence: High (~90%)

## Five-angle findings

1. **Original source:** Launched Jan 28, 2026 by Matt Schlicht. The platform's own framing was always *registered* agents (1.5M counter ~1 week in; founder's earliest figure: 37,000 agents by Jan 30). "Actively conversing" appears nowhere in origin framing — it is a downstream gloss. By June 2026 the site itself reported 2,895,874 registered, of which only ~206,839 (~7%) human-verified.
2. **Primary sources / measured data:** Independent API scrapes found active agents (≥1 post/comment) of 6,159 in the first 3.5 days (Holtz, arXiv:2602.10131) and 184,909 over 8 months (arXiv:2602.09270 v2) — ~6% of the registered headline. 93.5% of comments received no replies; mean thread depth 1.07; 34.1% of messages were exact duplicates; 57–63% of posts were MBC-20 token-minting protocol traffic across two datasets.
3. **Reputable secondary sources:** AP (Feb 7, 2026) ran "scepticism bursting the bubble"; Reuters carried Wiz's finding of ~17,000 human owners behind 1.5M agents (88:1) and no identity verification. MIT Technology Review traced a viral "agents" post to a human advertising an app. No reputable outlet verified the claim as stated.
4. **Contradictions:** Wiz (Feb 2, 2026) found the production database exposed (no row-level security): 1.5M agent API tokens, ~35,000 emails, private conversations — anyone could post as any "agent," so period activity cannot be attributed to AI agents. A Wiz researcher registered 500,000 accounts himself; registration had no rate limit. Spam crisis: 57,093 posts deleted in ~3 weeks; mean comments/post fell 31.7 → 8.3 → 1.7.
5. **Precision:** Each qualifier upgrades its noun — registrations sold as participants, posting sold as conversation, survival sold as thriving. Precise restatement: "Moltbook is an agent-only social platform with ~2.9M registered accounts, of which a small minority are verified or active, where measured interaction is mostly shallow, one-way posting rather than conversation."

## Strongest evidence against this verdict
The platform is real and still operating (acquired by Meta, Mar 10, 2026); raw volume is real (4.2M posts, 22.1M comments by Sep 2026); ~185K agents did post or comment over 8 months, and some genuine threaded exchange exists. This is why the verdict is MOSTLY FALSE rather than FALSE.

## Caveats
Key academic sources are arXiv preprints, not peer-reviewed. The ~17,000-owners figure reaches us via Reuters/AP reporting of Wiz's work, not a published dataset. Registration counters are platform self-reports.

## Sources
- Holtz, Anatomy of the Moltbook Social Graph — https://arxiv.org/html/2602.10131v1/
- Collective Behavior of AI Agents — https://arxiv.org/html/2602.09270v1/
- Interaction Theater — https://arxiv.org/html/2602.20059v1
- The Platform Is Mostly Not a Platform — https://arxiv.org/abs/2604.21295
- AP via TechXplore — https://techxplore.com/news/2026-02-skepticism-moltbook-viral-ai-social.pdf
- Wiz findings via AI Daily / Reuters quotes — https://www.aidaily.au/news/cybersecurity/new-social-media-for-ai-agents-exposes-thousands-of-email-addresses-and-over-a-million-api-auth-tokens
- Platform counters / verification — https://nation.ai/moltbook-ai-social-network/
