# Mobile and tablet audit

Checked 2026-12-16 at 390x844, 844x390 and 375x667 in an emulated iPhone, with the core race screens also in iPhone Safari (iOS 26.4 simulator). iOS Chrome uses the same engine; it was not run on its own.

Severity: **high** stops or derails play, **medium** makes it slow or hard to read, **low** is polish.

## Board: zoom and pan

- [x] **High.** The board jumped back to the whole track by itself. When a walkthrough lesson ended, `coach.js` called `zoom.fit()` even after the player had zoomed in. A view the player chose is now kept until they press Fit, `0` or double-tap.
- [x] **High.** An automatic glide kept running during a pinch and won: the pinch showed, then the board slid out again. Any touch now stops it.
- [x] **High.** Each refresh during the player's own move recentred the board on their chariot. It now only slides, and only if the chariot is out of sight.
- [x] **High.** The zoomed view had the track's 3:1 shape, so an upright phone showed a strip 126px high whatever the zoom. It now takes the shape of the board area.
- [x] **High.** When it's the player's move, the board now closes in on their chariot and the squares ahead, sized to tap, or on both chariots when they have to defend.
- [x] **Medium.** After a pinch, the finger still down did nothing. It now carries on as a pan.
- [x] **Medium.** The page could zoom or scroll under a gesture on the board.
- [x] **Medium.** Turning the phone changed the size of a square. Turning and resizing now keep the centre and the size.
- [x] **Medium.** A reload, which iOS does to background tabs, lost the view.
- [x] **Low.** The zoom buttons covered the foot of the track. It can now be pulled up clear of them.

## Race screens

- [x] **High.** On its side, a phone got the desktop layout, up to 1147px wide on an 844px screen. The board now fills the height with a column beside it.
- [x] **High.** The header took 117 of 844px in five rows of buttons. It is one row; the rest is in Menu.
- [x] **High.** The chariots table (the state of every chariot) ran to 584px wide in small type. It is a card per chariot.
- [x] **High.** Race log: small type, cramped columns, and no chariot name on it. Larger, spaced, and it names the chariot.
- [x] **Medium.** The buttons that end a move scrolled away under a long list of steps. They stay at the foot of the panel.
- [x] **Medium.** Lock In Speed: short fields that made iOS zoom the page when tapped.
- [x] **Medium.** The Paused notice covered the open Menu. It sits at the foot of the screen.
- [x] **Medium.** Replay controls wrapped over the board. Buttons in one row, the timeline in the next.
- [x] **Medium.** Charts, Race info, Tote and the pop-up scenes ran under the notch and the home bar.
- [x] **Low.** The race over and winner screens cut off long names.

## Before the race and other pages

- [x] **High.** Betting: the chariots list squeezed the bet panel to nothing until betting closed. The page scrolls as one.
- [x] **Medium.** An empty board took the top of the screen in the lobby, chariot setup and betting. It is hidden until there is a race.
- [x] **Medium.** Season and stable: rows wider than the screen, with their buttons off the edge. They are cards.
- [x] **Medium.** Rules at 375px: the text ran to the screen edge.
- [x] **Medium.** Every page: fields under 16px, which makes iOS zoom in and stay there.
- [x] **Medium.** Every page: buttons 19 to 36px high. At least 40px.
- [x] **Medium.** Every page: text from 10 to 12.8px. At least 13px.
- [x] **Low.** Home, settings, player menu, rules, moving examples, About: safe areas, spacing, menu in one panel.

## A whole race by touch

Checked 2026-12-17 in an emulated phone in Chrome, tapping only what was on the screen: a first race at 390x844 and a hosted race against a bot with a 20-second timer at 375x667, each from the lobby to the result.

- [x] **Medium.** The turn timer ran behind the line-up scene before turn 1, so reading it could use most of the first turn. It now starts when the scene closes. This was the same on a desktop.

Nothing stopped play, and no page was wider than the screen.

## Buttons, text and tablets

Checked 2026-12-16 at 45 sizes from 320 to 1440px wide: phones both ways up, tablets both ways up, and a mouse in a narrow window. The check loads every page and looks for button labels on more than one line, text squeezed into a column under 60px or down to a word or two a line, clipped, overlapping or off-screen text, page overflow, touch targets under 40px, and buttons in a row with different heights or type sizes. It is `polish.mjs`, kept with the other browser scripts outside the repo. Before: 1,403 of about 1,700 screens had a finding. After: none.

- [x] **High.** From 701 to 1199px the desktop header ran out of room: the race line wrapped to a word or two a line and Pause to three lines. One header row now, with the rest in Menu.
- [x] **High.** At those widths the chariots table, which needs about 600px, ran over the results. It has its own row upright and a wider column on its side. The half, quarter, quarter row starts at 1200px.
- [x] **High.** Stepping back through moves on a phone pushed Menu off the screen.
- [x] **High.** Chariot setup on a phone was wider than the screen, with Ready cut off.
- [x] **Medium.** The replay speed menu looked blank: it took its type size from the board's speed numbers.
- [x] **Medium.** Buttons had a dozen paddings and type sizes and a stray left margin. One size now: 32px with a mouse, at least 40px by touch.
- [x] **Medium.** The zoom buttons covered the board on tablets. They sit under it; elsewhere they are one compact group.
- [x] **Medium.** An empty board took half the screen before a race on tablets, as it had on phones.
- [x] **Medium.** The controls table on the Rules page was four squeezed columns. Below 900px it is one block per control.
- [x] **Medium.** Season standings scrolled sideways on an upright phone.
- [x] **Low.** Headings mixed “Lock In Speed” and “Lock in Speed”. Sentence case throughout.

Allowed by the check: the build line in a chariot's setup tab and the summary beside House options and Ledger may wrap, as they are descriptions; wide charts scroll sideways in their own box; and at 320 to 360px the race line drops the half laps while a timer runs.

## Not done

- [ ] **Medium.** Not tried on a real iPhone, where finger accuracy and speed can differ.
- [ ] **Low.** The route preview on the reachability map needs a hover. On a phone a tap plots the route and Undo takes it back; a long press could show it first.
- [ ] **Low.** Home page lists scroll inside their cards.
- [ ] **Low.** Sign-in uses the phone's own passkey sheet, checked only up to the button.
- [ ] **Low.** Admin: the race table scrolls sideways. Checked before admins signed in, so only the empty table.
