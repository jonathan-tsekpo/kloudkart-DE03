# Improvement beyond the brief: Monday early warning

## The problem it solves

Nana has two Monday questions the brief does not answer.

1. **"Can I trust this week's numbers?"** The faults in this data went unnoticed for four years because nobody could see them, so Nana stopped trusting his figures without knowing why. The diagnosis was a one-off; the next missing price, broken category or stray date would again go unseen until it distorted a decision. Two such faults (future-dated orders, a loop in the category tree) were in fact missed by the first diagnosis and only found later by verification.
2. **"What do I reorder first?"** The low-stock view says which numbers are small. It does not say which products will actually run out, or when — the list Nana needs before a flash sale.

## What I built

Two read-only views in `sql/08_improvement.sql`, built by `run_all.sql` step 9. Adwoa runs two lines every Monday:

```sql
SELECT * FROM data_health WHERE issue_count > 0;                  -- can I trust the numbers?
SELECT * FROM reorder_priority WHERE days_of_stock_left <= 14;     -- what runs out in the next two weeks?
```

**`data_health`** — 18 checks (the diagnosis checks plus two added after verification), one line per problem type with a count and the time checked. Before and after this engagement (`evidence/run_all_results.txt`, `evidence/verify_08_results.txt`):

| Check | Original data | After this engagement |
|---|---|---|
| Products with negative stock | 14 | **0** — fixed |
| Orders with a non-standard status | 116,394 | **0** — fixed |
| Categories cut off by a loop in the tree | 2 (hiding 3 low-stock products) | **0** — fixed |
| Orders dated in the future | 15 | 15 — flagged (true dates unknown) |
| Order lines with no price | 148 | 148 — needs payment records |
| Orders whose customer is missing | 210 | 210 — kept, reported as "unknown customer" |
| Stock figure ≠ stock history | 144 | 144 — needs a physical count |
| Duplicate customer email groups | 533 | 533 — merge recommended |

**`reorder_priority`** — for every product sold in the last 30 trading days: average daily sales, current stock, and **days of stock left** at that rate, soonest first. The 30-day window ends on the latest day of normal sales volume, so stray or future-dated movements cannot move it (the same rule as the Monday report). On the full data: 4,023 products listed; 1,969 would run out within 14 days at their August sales rate — many are already at zero (e.g. Kasapreko Women Footwear XL, selling 2.2 a day) — window ending 31 Aug 2026.

## What it is worth to Nana

- **Trust:** a changed count on Monday morning tells Adwoa a new problem has appeared *before* a figure reaches a decision — not months later. The open recommendations in the memo become something Nana can watch get fixed.
- **Action:** instead of "these products are low", Nana gets "these will run out first, and roughly when" — the reorder list to work through before the first flash sale, built on the stock trail this engagement made reliable.

## What it cost

About an hour to build, reusing the diagnosis checks and the inventory log. No new server, tool or subscription. Both views only read data and change nothing. Running them takes 0.72 s and 0.14 s on the full data. Limitation: days of stock left assumes the last 30 days' sales rate continues — a flash sale will empty stock far faster, so treat it as a floor on urgency, not a forecast.
