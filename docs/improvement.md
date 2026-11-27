# Improvement beyond the brief: weekly data-health check

## The problem it solves

The faults in this data went unnoticed for four years because nobody could see them; Nana stopped trusting his numbers without knowing why. The diagnosis in this engagement was a one-off — the next missing price, deleted parent category or stock figure drifting from its history would again go unseen until it distorted a decision.

## What I built

`data_health` (`sql/08_improvement.sql`, run by `run_all.sql` step 9): the diagnosis checks saved as one view. Every Monday, before reading the report, Adwoa runs:

```sql
SELECT * FROM data_health WHERE issue_count > 0;
```

It returns one line per problem type with a count and the time checked.

Evidence it works — the same checks before and after this engagement's changes (`evidence/run_all_results.txt`):

| Check | Before | After |
|---|---|---|
| Products with negative stock | 14 | **0** |
| Orders with a non-standard status | 116,394 | **0** |
| Order lines with no price | 148 | 148 (needs payment records) |
| Orders whose customer is missing | 210 | 210 (kept on purpose) |
| Stock figure ≠ stock history | 144 | 144 (needs a physical count) |
| Duplicate customer email groups | 533 | 533 (merge recommended) |

The two rows that changed are the two faults fixed here; the rest are the open items in the memo, now visible every week.

## What it is worth to Nana

Adwoa sees a new problem as a changed count on Monday morning, before the figure reaches a decision — not months later. Nana gets a yes/no answer to "can I trust this week's numbers?" without anyone re-auditing the data. It turns the open recommendations into something he can watch get fixed.

## What it cost

About an hour to build, by reusing the diagnosis checks. No new server, tool or subscription. Running it takes about two seconds (measured: 1,998 ms on the full extract). It reads data only and changes nothing.
