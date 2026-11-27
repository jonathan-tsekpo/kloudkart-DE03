# Memo to Nana

**From:** Jonathan
**Date:** 27 November 2026
**Subject:** Overselling, the Monday report, and what I found in your data

## What I found

Fourteen products had sold 27 more units than existed — proof the overselling was real, not bad luck. Order status was spelled fifteen different ways, so a report looking for "completed" orders saw only about a fifth of them: around 273 million in completed sales missing from view. For 144 products the stock figure and the stock history disagree, and many past corrections have no usable reason ("see WhatsApp msg"). Smaller issues — 533 customers registered twice, 210 orders whose customer no longer exists, 148 order lines with no price — are listed with their cost in the findings.

## What I built

| What you asked for | Status | Evidence |
|---|---|---|
| Two customers racing for the last unit: exactly one gets it, the other a clear "out of stock" | Done | Your own test, run unmodified: 25 out of 25 rounds; 400 buyers for 50 units → exactly 50 sold, none oversold, in about 5 seconds |
| Monday report in seconds | Done — opens in about a two-hundredth of a second; rebuilt weekly in about three seconds | Timings on an ordinary laptop, full data |
| Low stock at a glance through every category level | Done — about a tenth of a second, however many levels are added | Same |
| A trail of every stock movement | Done — every sale, delivery, correction and even hand edits are recorded with a reason | Test result above; history view |

**The trade-offs.** The Monday report shows figures as of its weekly rebuild: rebuilt Monday at 6 a.m., a 9 a.m. order appears the following week — it can be rebuilt more often, a few seconds each time. During a flash sale, buyers of the same product are served one after another, taking about 2 to 5 seconds for 400 buyers on my laptop. The protection covers orders and stock changes made through the new routines; a hand edit is recorded but not protected.

**Your two suggestions.** Triggers helped — one now records every stock change — but on their own they would not have stopped two simultaneous buyers, because each would still have seen the last unit as available. A bigger server would not have fixed the report: written efficiently, it runs in well under a second on a laptop. The slowness was the report, not the machine.

## What I recommend

1. A physical stock count, then reset the system to match it.
2. Merge the 533 duplicate customer records (same name and email).
3. Adwoa runs the new Monday early-warning check — one line shows whether the numbers can be trusted, one shows which products will run out in the next two weeks.

## What I could not stand behind

Any stock figure from before that count. Which figure is right when an order's total disagrees with its lines (I used the order total). The 40-minute figure, because I did not have Adwoa's original report to test. Performance above 400 simultaneous buyers or on your live server.
