# Dashboard design prototype

Throwaway visual study: which dashboard hierarchy best fits the native app?

```sh
python3 -m http.server 8766 --bind 127.0.0.1 --directory apps/ios-native/prototypes
```

Open http://127.0.0.1:8766/dashboard-prototype.html?variant=A. Use A/B/C or
arrow keys to compare three layouts. Period selection, direct chart hover/drag
and keyboard date inspection, privacy, account previews and a Quick Add sheet
use synthetic data. No API calls, persistence, account changes or real balances
are involved.

SwiftUI has no browser route, so this companion is kept beside the native
source. It evaluates hierarchy, density and chart composition. CSS materials are
only a visual approximation; Apple Liquid Glass must be reviewed in the native
build.

A: spacious chart-led overview (recommended). B: refined analytical overview,
matching light and dark themes; Dashboard title, borderless navigation and
direct chart inspection. Use `&theme=light` or `&theme=dark` to link to an
appearance. C: account-first overview with a compact chart.

Yash prefers B as the basis for further refinement; final approval is pending.
After selection, implement the chosen design in SwiftUI/Swift Charts and archive
the prototype on a throwaway branch. Do not ship these files as application UI.

## Journey prototype (2026-09-18)

Question: if the app is organised around user journeys instead of feature
pages, what do the most impactful journeys look like on Liquid Glass?

Open http://127.0.0.1:8766/journeys-prototype.html (same server as above).
`?journey=1|2|3` or arrow keys switch journeys; `&theme=light|dark`;
`&mood=up|down` tints the ambient backdrop for an up or down day.

1. Come back: Today shows the change since the last visit, what moved it, what
   happened while away, and goal/spending pace. One tap to the cause.
2. Add in seconds: detached glass + opens "What happened?" (6 intents + paste a
   message), then a keypad, then the impact of the entry. Replaces the 13-type
   form and folds Quick Add in.
3. Own a holding: price chart with own trades marked, history editable in
   place, glass Buy more / Sell / Dividend bar.

Proposed tabs: Today, Portfolio, Plan, Ask, plus the detached +. Ask is still
a stub. Synthetic data, in-memory state.

Verdict (Yash, 2026-09-18): go with this design. Hero label is "Since Tuesday"
(weekday / "this morning" / "yesterday" / date), not "Since you last looked".
Plan tab added after approval: on-track summary with net worth, goals with pace
and keypad target editing, month spending. The full activity list lives at
Portfolio > Activity (search, type filters, tap to edit/delete), linked from
Today via "See all activity"; no separate tab.
