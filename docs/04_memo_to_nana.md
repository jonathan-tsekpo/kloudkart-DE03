# Memo

**To:** Nana Adjei, Operations, Kloud Kart
**From:** Jonathan
**Date:** 27 November 2026
**Re:** Overselling, the Monday report, and what I found in the data

> Adapt to the Evalu8 *client memo* template headings. Keep to one page.

**What I built.** Your database now refuses to sell stock it does not have. When two customers try to buy the last unit at the same moment, one gets it and the other is told "out of stock" immediately. I tested this with your own test: [FILL: e.g. "25 out of 25 times, and in a simulated flash sale of 400 buyers for 50 units, exactly 50 sold in __ seconds"]. Every stock change — sales, deliveries, corrections, and even someone editing a number by hand — is now recorded with a reason, so an auditor can follow what happened. Adwoa's Monday report is now kept ready in advance and opens in about **a fiftieth of a second**; it is refreshed once a week in about six seconds. Low-stock levels across every category and sub-category show in about a tenth of a second, however many levels marketing adds.

**What I found.** The biggest risks were: (1) 14 products had sold 27 more units than existed — proof the overselling problem was real; I set them to zero and recorded why, pending a count. (2) Order status was spelled 15 different ways, so a report looking for "completed" orders saw only about a fifth of them — around 273 million in completed sales missing. I have standardised the spellings. (3) For 144 products the stock count and the stock history disagree, and many past corrections have no usable reason ("see WhatsApp msg"). Smaller issues — duplicate customer records, orders whose customer no longer exists, order lines with no price — are listed in the diagnosis with what each one costs.

**The trade-offs you are accepting.** The Monday report shows figures as of its last refresh: refreshed Monday at 6 a.m., an order placed at 9 a.m. appears the following week. If you need same-day figures, it can be refreshed more often at a few seconds each time. During a flash sale, buyers of the same product are served one after another rather than all at once; in testing that took about [FILL] seconds for 400 buyers. The new protection only works if stock is changed through the new order and stock-movement routines; a hand-typed change still gets recorded, but is not protected.

**On the two suggestions you were given.** Triggers are useful — I used one to make sure every stock change is recorded — but on their own they would not have stopped two simultaneous buyers, because each would still have seen the last unit as available. A bigger server would not have fixed the report: written efficiently, it runs in under two seconds on an ordinary laptop. The slowness was the report, not the machine.

**What I recommend next.**
1. A physical stock count, then reset the system to match it.
2. Merge the 533 duplicate customer records (same name and email).
3. Have Adwoa run the new data-health check every Monday before reading the report — one line, two seconds.

**What I could not personally stand behind.** Any stock figure from before the physical count. Which is right when an order's total disagrees with its lines (I used the order total). The 40-minute figure, because I did not have Adwoa's original report to test. And performance beyond 400 simultaneous buyers or on your live server, which I could not test.
