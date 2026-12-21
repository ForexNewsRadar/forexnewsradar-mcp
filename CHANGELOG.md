# Changelog

All notable updates to the live ForexNewsRadar Streamable HTTP MCP server (`https://forexnewsradar.com/mcp`) and companion docs.

## Remote MCP Telemetry Update (Dec 21, 2026) · Server 4.6.5 / Registry 4.6.9

Zero breaking changes across all 5 read-only Streamable HTTP tools (`POST https://forexnewsradar.com/mcp`).

### Changes by Tool
- **`check_prop_trade_gate`:**
  - Added three-stage advisory `drift_phase` (`FRESH` <= 5m, `ACTIVE_DRIFT` 5-60m, `LATE_DRIFT` > 60m) plus `Drift Note` warning (`allowed=true` stays open; advisory maturity flag, not a hard block).
  - Added `desk_realized=TP` and `- ECN Desk Lifecycle:` summary when the live ECN desk already closed an execution on the active release (for example, `XAGUSD` `13:30Z` `USD NAI` closing `[ECN TP] SELL · +25.6 pips (+1.31%)` in `19m`).
  - Separated `vol_tier=NONE [0/4]` (`CLEAR`) and `WEAK [1/4]`..`EXTREME [4/4]` (active prints) from model `conviction +% above pair Q-threshold`.
  - Expanded prop-strict blackout to `T-5m/+15m` for Central Bank Minutes (such as RBA Monetary Policy Meeting Minutes across `AUD/USD`, `AUD/JPY`, `EUR/AUD`, and `GBP/AUD`), keeping `T-5m/+5m` for standard Tier-1 and Tier-2 prints.
- **`get_pair_telemetry`:**
  - Surfaces `desk_realized=TP`, `- ECN Desk Lifecycle:`, `vol_tier=NONE [0/4]`..`EXTREME [4/4]`, and grouped `N-tranche cluster` executions within `<= 120s` (including combined losses such as `[ECN SL · 3-tranche cluster] SELL · avg -136.0 pips (-2.31% combined)` on `XAUUSD`).
- **`list_radar_pairs`:**
  - `compact=true`: inline `status`, `prop_safe`, `vol` (active rows), `drift`, `age`, `desk_realized`, `next_news_in`, and `[T-5m/+15m]` flags so a full 18-pair session briefing completes in a 3-call sequence (`list_radar_pairs` -> `get_macro_feed` -> `check_prop_trade_gate` / `get_pair_telemetry` on 1-2 active pairs).
  - `compact=false`: adds co-scheduled release tags (`[Cluster ×4]`, e.g. `GBPUSD @ 07:00Z`) and grouped `N-tranche cluster` `last_closed_trade` rows.
- **`get_macro_feed`:**
  - Reflects `T-5m/+15m` Central Bank Minutes windows alongside upcoming scheduled Tier-1/Tier-2 catalysts and active `VETO` locks.

### Endpoint Layer Reference
| Layer | Endpoint / Field | Key Fields & Notes |
| :--- | :--- | :--- |
| **MCP Text** | `POST /mcp` (`content[0].text`) | Diagnostic blocks (`drift_phase`, `Drift Note`, `desk_realized`, `ECN Desk Lifecycle`, `vol_tier`, `[T-5m/+15m]`; `[Cluster ×4]` & `N-tranche cluster` in `compact=false`) |
| **MCP JSON** | `POST /mcp` (`structuredContent` on `check_prop_trade_gate`) | `allowed_to_open_trade`, `prop_safe_to_trade`, `safe_to_trade`, `direction_bias`, `wait_seconds`, `signal_age_sec`, `drift_phase`, `latest_release` |
| **REST Compact** | `GET /api/v1/pairs/{SYMBOL}?compact=1` | ~310B payload (including `status`, `prop_safe_to_trade`, `safe_to_trade`, `stale`, `direction_bias`, `impulse_level`, `veto_remaining_sec`, `prop_wait_sec`, `next_event_sec`, `signal_age_sec`, `veto_reason`); `drift_phase` is on `GET /api/v1/pairs?compact=1` (`data[].live.drift_phase`) and full `GET /api/v1/pairs/{SYMBOL}` |

### Rate Limits & Access
- **Keyless `EUR/USD`:** `30 req/min` MCP, `120 req/min` REST (no signup, no key).
- **Authenticated (`240 req/min` on both):** 7-day no-card trial across Gold & all 18 pairs (`https://forexnewsradar.com/trial`, auto-expires day 7), or one-time fixed-term passes (`$9/30d` Single Pair e.g. Gold `XAU/USD` only, `$29/30d` All 18 Pairs, zero auto-renewal).
- **Public Uptime:** `https://status.forexnewsradar.com`
