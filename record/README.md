# Shield of Light — public record backup

Off-VM mirror of the Shield of Light public record, so the node's history
survives independently of the machine that runs it.

- `library.json` — the canonical public library (checks + clickbait
  summaries), exactly as served at https://shieldoflight.net/library.json.
  Every check carries its SHA-256 record hash.
- `checks/` — one Markdown file per published check.
- `clickbait/` — one Markdown file per published clickbait summary that
  has a source file.

This mirror contains only material that is already public. It never
contains filer email addresses, the notify registry, donation wallet
material, API keys, or any other private operational data.

Corrections and refreshes are added as new records; published checks are
never silently edited. If this mirror and the live site ever disagree,
the record hashes in `library.json` show which copy changed.
