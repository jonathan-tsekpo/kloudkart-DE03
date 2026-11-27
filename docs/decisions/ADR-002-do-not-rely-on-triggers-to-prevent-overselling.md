# ADR-002: Do not rely on a trigger to prevent overselling

- **Status:** Accepted
- **Date:** 2026-11-27
- **Decision owner:** Jonathan

## Context

Nana was told that "triggers" might fix the overselling. The brief asks directly whether triggers alone would have.

## Decision

I did not use a trigger to prevent overselling; prevention is the conditional update in ADR-001, and the trigger is used only where it is strong — recording every stock change (ADR-003).

## Alternatives considered

### Alternative A: a BEFORE UPDATE trigger that refuses a sale when stock is insufficient

- **How it would work:** on every stock update, the trigger reads the current stock and raises an error if the sale would take it below zero.
- **Why it is attractive:** it runs on every write, whoever makes it, and cannot be forgotten.
- **Why rejected:** a trigger runs inside each buyer's own transaction and sees the database as that buyer sees it. Two buyers arriving together each fire their own copy, neither can see the other's unfinished sale, and both still believe the last unit is available. A trigger does not make buyers take turns — a lock does. It would also refuse with an error rather than a clean "out of stock".

### Alternative B: a trigger that writes the stock movement for every sale

- **How it would work:** after any change to stock, insert a row in the inventory log.
- **Why it is attractive:** an audit record that cannot be skipped by any code path.
- **Why rejected (for prevention):** it records overselling; it does not stop it. **Adopted for the audit trail** (ADR-003).

## Consequences

- **What this buys:** a clear answer for Nana: triggers are useful here, for the right job.
- **What this costs:** nothing beyond ADR-001 and ADR-003.
- **What it costs the client if I am wrong:** if a trigger had been relied on for prevention, overselling would continue under exactly the conditions that caused it.
- **What would make me revisit this:** none foreseeable — the limitation comes from how transactions see each other, not from this data.

## What this survives

The same simultaneous-buyer conditions as ADR-001; the conclusion holds at any volume.
