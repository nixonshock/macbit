# MacRabbit

Bitcoin in your Mac menu bar — block height, fee rate, mempool backlog, difficulty
adjustment, halving countdown and price. Menu bar only: no window, no Dock icon,
no account, no backend of ours.

## What it shows

```
842,193  ·  12 sat/vB  ·  $96,421  ·  H 587d
```

Every segment is optional. Click the item to open the panel, then the sliders
button to pick what the bar shows:

```
Block height             842,193
Fee rate (sat/vB)        fastest / 30 min / 1 hour / economy
Price                    your currency, or sats per unit of fiat
24h change               ▲2.4% / ▼1.1%
Halving countdown        587 days  (blocks left + block height + estimated month)
Difficulty adjustment    +2.14% in 1,204 blocks
Mempool backlog          4,231 tx
```

Also in the panel: refresh interval (15s – 5 min), currency (USD EUR GBP JPY MYR
SGD AUD CAD CHF), and the "price in sats" switch for the maxi view
(`1,037 sat/$` instead of `$96,421`).

## Notifications

Six alerts, all off by default, all editable in settings:

```
New block found          Block 842,194 / transaction count
Difficulty adjustment    the applied change, from two consecutive blocks
Price move               X% in one hour, one alert per 30 min
Address activity         a watched address received or sent
Fee dropped to           send-mode alert, e.g. at or below 1 sat/vB
High fee                 fee market is hot, e.g. above 50 sat/vB
```

Block, difficulty, fee and address alerts are edge-triggered: they fire on the
crossing, not on every refresh, so a market parked on your threshold stays quiet.

Addresses are watch-only — paste an address and a label, no keys, no wallet. The
first reading is a silent baseline. Balances come from mempool.space.

**Send test** proves the permission path without waiting for a block.

## Notch news

The last five Bitcoin Magazine headlines rotate in the notch HUD every 6 seconds.

```
◀ ▶        prev / next headline (rotation pauses for 90s after a manual pick)
list icon  expand all five headlines at once, click one to open it
×          hide news; re-enable in Settings
```

Feed is fetched every 10 minutes, and only while the notch is in use.

## Display mode

The status item is always there with your segments. **Click opens** picks the surface:
**Notch** (default) drops the HUD out of the notch, **Menu** shows the popover instead.
**Right click** the status item to jump straight to settings.

## News

The notch shows Bitcoin Magazine headlines, refreshed every 10 minutes while a
surface is active. The feed only publishes its 10 newest items, so MacRabbit keeps the
last 20 by merging each fetch into what it already had (deduped by link, newest
first, everything past 20 purged) and persisting the list across launches.

## One visual language

`Theme.swift` holds the type ramp, icon hit areas, spacing and the shared
`IconButton` / `SectionHeader` controls, plus `Values`, which formats every number
once. The popover and the notch therefore show the same numbers in the same order
(block, fee, price, halving, mempool, difficulty) with the same footer cluster
(refresh, settings, quit) — the notch only shortens the strings.

## Fee chart

The notch HUD carries a 4 hour chart of the fastest fee, with time on the x-axis
and sat/vB on the y-axis. The magnifier button expands it to a taller plot with
gridlines, a mid label and hourly ticks. Live samples are recorded on every refresh; on a cold start
the window is backfilled from mempool.space's per-block fee-rate series (one point
every ~10 minutes, `avgFee_90` so single-transaction outliers don't wreck the
scale). Samples older than four hours are purged on every write, so the file stays
small and the window is always exactly 4h.

## Price chart

The notch shows the price chart first, then the fee chart. Both remember whether
you left them expanded.

The notch also carries a 4 hour price chart with a dot for every block found in
the window. Hover a dot for the block height, the time and the price at that
moment. On a cold start the price window is backfilled from CoinGecko's five
minute range history, and the dots come from the same per-block fee-rate request
the fee chart already makes.

## Menu bar order

Settings -> **Menu bar items**: every segment has a checkbox and up/down arrows,
and the order you leave them in is the left-to-right order in the bar. Turning a
segment off leaves it in place in the list, so it keeps its position when you turn
it back on.

## Display modes

Set under **Show in** in the panel:

```
Menu bar   the status item only (default)
Notch      hover the notch — a compact dark HUD drops out under it, no menu bar item
Both       status item plus hover panel
```

Click the status item for the full panel; the sliders button opens settings.

## Install

Download `MacRabbit.zip` from the latest release, unzip, drag **MacRabbit.app** into
/Applications.

The build is ad-hoc signed, so the first launch is blocked by Gatekeeper. Clear
the quarantine flag once:

```bash
xattr -dr com.apple.quarantine /Applications/MacRabbit.app
```

GUI route: try to open it once, dismiss the dialog, then System Settings →
Privacy & Security → **Open Anyway**.

## Build from source

Needs only the Command Line Tools (`xcode-select --install`) — no Xcode project.

```bash
./install.sh              # build + install to /Applications + launch
./install.sh --no-install # build into ./build only
```

CI builds every push on `macos-latest` and attaches the zip to a Release on a
`v*` tag.

## Battery and network

- Only the endpoints your menu bar needs are polled; the rest are fetched when a
  panel opens. A full refresh is ~7 KiB across 5 requests.
- At the default 60 s interval that is roughly 10 MiB/day, and less when segments
  are off.
- Polling stops entirely when the display sleeps or the session locks, and resumes
  with a fresh fetch on wake.

## Data

- Network data: [mempool.space](https://mempool.space) — blocks, fees, mempool, difficulty
- Price: CoinGecko, with mempool.space prices as fallback

No API keys, no wallet, no keys, nothing about you leaves the Mac.

## Roadmap

- watch-only address / xpub monitoring with native notifications
- notch panel
- node (bitcoind RPC) as an alternative data source
