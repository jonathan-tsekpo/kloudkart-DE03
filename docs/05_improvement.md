# Improvement Beyond the Brief (Deliverable 5)

> Adapt to the Evalu8 *improvement beyond the brief* template headings.

## What: a weekly data-health check (`data_health`)

The integrity checks from the diagnosis are saved in the database as one view. Every Monday, before reading the report, Adwoa runs:

```sql
SELECT * FROM data_health WHERE issue_count > 0;
```

It returns one line per problem type with a count, in about two seconds (measured: 1,998 ms on the full extract).

## Why it is worth it to Nana and Adwoa

The faults in this engagement went unnoticed for four years because nobody could see them, and Nana stopped trusting his numbers without knowing why. The diagnosis was a one-off; this makes it permanent and cheap. If a new problem appears — order lines arriving without a price, a category whose parent is deleted, stock that no longer matches its history — Adwoa sees the count change *before* the figure reaches a decision, not after. It needs no new tool, server or subscription.

## Evidence it works

From `run_all_results.txt`, the same checks before and after this engagement's changes:

| Check | Before | After |
|---|---|---|
| Products with negative stock | 14 | **0** |
| Orders with a non-standard status | 116,394 | **0** |
| Order lines with no price | 148 | 148 (not fixed — needs payment records) |
| Orders whose customer is missing | 210 | 210 (kept on purpose, reported as "unknown customer") |
| Stock count ≠ stock history | 144 | 144 (needs a physical count) |
| Duplicate customer email groups | 533 | 533 (merge recommended) |

The two rows that changed are the two faults fixed in this engagement; the rest are the open items in the memo, now visible every week instead of hidden.

## Implemented
`improvement.sql` (run by `run_all.sql`, step 9). It depends on `stock_reconciliation` from `audit_trail.sql`.
