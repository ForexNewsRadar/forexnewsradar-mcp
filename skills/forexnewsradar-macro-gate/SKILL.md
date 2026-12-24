---
name: forexnewsradar-macro-gate
description: Pre-trade macro news safety gate and post-release directional verdict check for FX Majors, JPY Crosses, Gold (XAU/USD), and Silver (XAG/USD) using ForexNewsRadar read-only MCP. Activate BEFORE recommending, preparing, or placing any FX or Metals order via cTrader MCP, MetaTrader 5, or Python execution scripts.
---

# ForexNewsRadar Pre-Trade Macro Gate (`https://forexnewsradar.com/mcp`)

Use this skill whenever the user asks whether an FX or Metals pair is safe to trade, asks for macro news bias, or runs an automated execution workflow (e.g., alongside cTrader MCP or MT5).

## Mandatory Pre-Trade Protocol (Fail-Closed)

1. **Always gate first:** Before recommending or executing any FX/Gold/Silver entry, call `check_prop_trade_gate(symbol="<PAIR>", prop_account=true)` (pass `prop_account=false` only when the user explicitly trades a personal non-prop ECN account).
   - Broker suffixes (`EURUSD.pro`, `XAUUSDm`, `GOLD`, `SILVER`) normalize automatically.
2. **Respect every stop condition strictly (fail-closed):**
   - If `allowed_to_open_trade === false`, `prop_safe_to_trade === false` (or `safe_to_trade === false` for personal accounts), `status` is `PRE_NEWS` or `VETO`, or `radar_stale === true` (or `radar_health.stale === true` in `get_pair_telemetry`): **DO NOT proceed with order entry.** Report the exact reason (`veto_reason`, `recommended_action`, or `trader_headline`) and exact `wait_seconds` countdown.
   - If `drift_phase === "LATE_DRIFT"` or a recently closed `TP` appears in the ECN blotter, warn the user not to chase a late post-news move.
   - Only treat `BUY` / `SELL` as live when `status` is `BUY` or `SELL` (`is_active_now === true`); never recommend trades from `lifecycle === "SETTLED"` archive rows, and never expect live bid/ask spot quotes (macro verdicts & prop VETO only).
3. **Deepen context when needed:**
   - Call `get_pair_telemetry(symbol="<PAIR>")` for unrevised first-print macro releases (`Actual` vs `Forecast` vs `Prev`), quantitative model notes, and recent ECN blotter fills.
   - Call `get_macro_feed()` for upcoming Tier-1 catalysts across USD, EUR, GBP, JPY, AUD, CAD, CHF, and NZD.
   - Call `list_radar_pairs(compact=true)` to scan all 18 pairs in one call (`<= 3` calls total for a full desk audit).

## Access Scope & Optional API Key

- **Free Keyless Sandbox (`EUR/USD`):** Works immediately with zero configuration and no API key (`30 req/min`).
- **Gold (`XAU/USD`), Silver (`XAG/USD`), and All 18 Pairs (`240 req/min`):** If `check_prop_trade_gate` returns `status === "LOCKED_PRO_PAIR"` on pairs `#2..#18`, never guess its live state: tell the user they can unlock all 18 pairs free for 7 days (email only, no card, auto-expires) at `https://forexnewsradar.com/trial` and pass `Authorization: Bearer fnr_live_...` in their MCP client headers.
- **Autonomous Pay-Per-Call (`x402` Base Mainnet USDC, Zero Signup):** Agents with a Base USDC wallet can query Gold (`XAUUSD`) and all 17 Pro pairs per call without an API key via `GET https://forexnewsradar.com/api/x402/gate/XAUUSD` or `/api/x402/pairs/XAUUSD` (`$0.01` USDC) and `/api/x402/board` or `/api/x402/feed` (`$0.03` USDC) — machine discovery at `https://forexnewsradar.com/.well-known/x402.json`.
- **Strictly Read-Only & Software-Only:** ForexNewsRadar never places orders, never accesses brokerage accounts, and never provides financial advice.
