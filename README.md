# ForexNewsRadar MCP Server & Zero-DLL MT5 PropShield SDK

Official client SDK, Zero-DLL MetaTrader 5 risk-gate EAs, local Stdio-to-HTTP bridge, and Official MCP Registry manifest (`com.forexnewsradar/mcp`) for **[ForexNewsRadar](https://forexnewsradar.com)**.

ForexNewsRadar provides real-time 18-pair FX & Metals (`XAUUSD`, `XAGUSD`) macro surprise telemetry (`surprise_z`), `T-5m` pre-news and 5-minute post-release prop-firm blackouts (FTMO, FundingPips, The5ers), and post-release `VETO` shields (two-way whipsaw, foreign-print collisions, and toxic liquidity windows).

## Repository Contents

```text
.
├── package.json                        # Zero-dependency Node.js >=18.17 package & CLI bin entry
├── server.json                         # Official MCP Registry manifest (com.forexnewsradar/mcp)
├── glama.json                          # Glama MCP directory ownership manifest
├── bridge/
│   └── fnr-mcp-bridge.mjs              # Zero-dependency Node.js Stdio -> Streamable HTTP bridge
├── mt5/
│   ├── ForexNewsRadar_PropShield.mq5   # Zero-DLL single-chart MT5 Master Hub EA + HUD + RAM bus
│   └── ForexNewsRadar.mqh              # Drop-in MQL5 header (RAM bus reader + 18-slot WebRequest fallback)
├── .gitignore
└── LICENSE                             # MIT License
```

*(Note: This repository contains the open-source client SDK, MQL5 integration files, and MCP bridge. The hosted Streamable HTTP MCP server runs at `https://forexnewsradar.com/mcp`.)*

---

## 1. Remote Streamable HTTP MCP Server

- **Registry ID:** [`com.forexnewsradar/mcp`](https://registry.modelcontextprotocol.io/?q=com.forexnewsradar)
- **Endpoint:** `https://forexnewsradar.com/mcp`
- **Protocol Versions:** `2026-07-28` (`SEP-2575` `server/discover` + `SEP-2549` caching), `2025-11-25`, `2025-06-18`, `2025-03-26`, `2024-11-05`
- **Discovery Metadata:** `https://forexnewsradar.com/.well-known/mcp.json` (RFC 8615) and `https://forexnewsradar.com/.well-known/oauth-protected-resource` (RFC 9728)
- **Auth:** `Authorization: Bearer <FNR_API_KEY>` (`POST /mcp` requires an active fixed-term key from `forexnewsradar.com`; `EURUSD` REST telemetry and discovery endpoints are open with no key)

### Claude Code

```bash
export FNR_API_KEY="fnr_live_your_token_here"
claude mcp add --transport http forexnewsradar https://forexnewsradar.com/mcp \
  --header "Authorization: Bearer $FNR_API_KEY"
```

### Cursor / Standard `.mcp.json`

```json
{
  "mcpServers": {
    "forexnewsradar": {
      "type": "http",
      "url": "https://forexnewsradar.com/mcp",
      "headers": {
        "Authorization": "Bearer ${FNR_API_KEY}"
      }
    }
  }
}
```

### Native MetaTrader 5 MCP Client

In MT5 builds with native MCP support:
1. Open `Tools -> Options -> MCP`.
2. Click **`+ Add new MCP server`**.
3. Set **Endpoint** to `https://forexnewsradar.com/mcp` and paste your `FNR_API_KEY` into **API key**.

### Stdio-Only Hosts (Claude Desktop, Windsurf, Cline, Antigravity)

Run the zero-dependency Node.js (`>=18.17.0`) Stdio-to-HTTP bridge directly via `npx`, or clone this repo and point to `bridge/fnr-mcp-bridge.mjs`:

```json
{
  "mcpServers": {
    "forexnewsradar": {
      "command": "npx",
      "args": ["-y", "github:ForexNewsRadar/forexnewsradar-mcp"],
      "env": {
        "FNR_API_KEY": "fnr_live_your_token_here"
      }
    }
  }
}
```

If cloning locally, you can avoid putting tokens in IDE config files entirely by saving `FNR_API_KEY=fnr_live_...` inside a gitignored `.env` file in the repository root (`bridge/fnr-mcp-bridge.mjs` reads it automatically).

### Read-Only MCP Tools

All five tools are strictly read-only, fail closed on unknown argument keys (`Object.hasOwn` allowlist), and normalize spoken aliases (`GOLD -> XAUUSD`, `SILVER -> XAGUSD`) plus broker suffixes (`EURUSD.pro`, `XAUUSDm`, `mEURUSD`) server-side:

| Tool | Description |
| :--- | :--- |
| `check_prop_trade_gate` | Instant pre-trade gate returning `prop_safe_to_trade`, `T-5m` pre/post blackout state, `VETO` reason, directional bias (`BUY` / `SELL` / `NEUTRAL`), `wait_seconds`, and `surprise_z` |
| `get_pair_telemetry` | Full instrument telemetry: `live_state`, `agent_guidance`, next Tier-1 catalyst countdown, recent macro prints (`Actual vs Forecast`, `surprise_z`), and closed ECN fills |
| `list_radar_pairs` | Multi-pair snapshot across Tokyo, London, and New York sessions (`all`, `unlocked`, `active_signals`, `Metals`, `USD`, `EUR`, `JPY`, `GBP`) |
| `get_macro_feed` | Unified stream of upcoming Red-Folder events, active `PRE_NEWS` / `VETO` locks, and recent macro prints |
| `get_entitlement_status` | Introspects unlocked pair scopes, key expiry timestamp, and per-minute quota (`240 req/min`) |

---

## 2. Zero-DLL MetaTrader 5 PropShield EA & MQL5 SDK

`mt5/ForexNewsRadar_PropShield.mq5` solves silent empty `CalendarValueHistory()` / `MqlCalendarValue` arrays on white-label prop servers without DLLs:

1. Attach `ForexNewsRadar_PropShield.mq5` to **one chart** (for example `EURUSD`).
2. Whitelist `https://forexnewsradar.com` in `Tools -> Options -> Expert Advisors -> Allow WebRequest for listed URL`.
3. Every 15 seconds (`4 req/min`), the Hub EA fetches `GET /api/v1/pairs?compact=1`, draws lightweight `OBJ_LABEL` status badges across all open charts, and updates volatile RAM variables via `GlobalVariableTemp()`:
   - `FNR_HEARTBEAT_TS` (UTC timestamp of last valid sync)
   - `FNR_PROP_SAFE_<SYM>` (`1.0` safe, `0.0` hold/veto/stale/locked)
   - `FNR_WAIT_SEC_<SYM>` (seconds until restricted window clears)
   - `FNR_BIAS_<SYM>` (`1.0` BUY, `-1.0` SELL, `0.0` NEUTRAL)
   - `FNR_UNLOCKED_<SYM>` (`1.0` unlocked)

For compiled third-party `.ex5` bots without source code, optional pending-order protection (`InpDeletePendingOnVeto = true`, `false` by default) intercepts resting and newly added pending orders via `OnTradeTransaction(TRADE_TRANSACTION_ORDER_ADD)` during active `PRE_NEWS` / `VETO` windows, never touches open market positions, and enforces an `InpMaxDeletesPerMin = 8` circuit breaker against prop-firm Server Hyperactivity bans.

### Drop-In MQL5 Check (`mt5/ForexNewsRadar.mqh`)

Copy `mt5/ForexNewsRadar.mqh` into `MQL5/Include/`:

```mql5
#include <ForexNewsRadar.mqh> // Place ForexNewsRadar.mqh inside MQL5/Include/

input string InpFnrApiKey = ""; // Optional when PropShield Hub EA runs on EURUSD, or for free EURUSD

void OnTick() {
   // Returns true inside Strategy Tester (MQL_TESTER),
   // reads PropShield RAM globals in ~0.001ms when fresh (<= 45s),
   // or falls back to a cached 18-slot WebRequest().
   if(!FNR_IsPropSafe(_Symbol, InpFnrApiKey)) {
      return;
   }
   // Continue normal entry logic
}
```

---

## 3. Test the Live Wire Without an API Key

`EURUSD` telemetry and MCP discovery metadata are open with no API key required:

```bash
# RFC 8615 MCP Server Card
curl -sS https://forexnewsradar.com/.well-known/mcp.json

# Full EUR/USD live telemetry
curl -sS https://forexnewsradar.com/api/v1/pairs/EURUSD

# ~250-byte flat JSON payload for MQL5 WebRequest()
curl -sS "https://forexnewsradar.com/api/v1/pairs/EURUSD?compact=1"
```

---

## Security & Read-Only Guarantees

- **100% Read-Only:** None of the 5 MCP tools can place, modify, or close trades, or access broker credentials.
- **Fail-Closed Validation:** Unknown tool arguments (`Object.hasOwn` allowlist) and stale feed heartbeats return `allowed_to_open_trade: false` / `prop_safe_to_trade: false`.
- **Hardened Stdio Bridge:** `bridge/fnr-mcp-bridge.mjs` uses zero npm dependencies, pins HTTPS requests strictly to `forexnewsradar.com`, enforces `redirect: 'error'` (preventing cross-origin Bearer leaks), and redacts `fnr_live_` tokens in error output.
- **Zero-DLL MQL5:** Both `.mq5` and `.mqh` files compile cleanly in MetaEditor using only native `WebRequest()` and `GlobalVariableTemp()`.

---

## Links & Documentation

- **Live Terminal & API Docs:** https://forexnewsradar.com
- **Official MCP Registry:** https://registry.modelcontextprotocol.io/?q=com.forexnewsradar
- **OpenAPI 3.1 Spec & Agent Docs:** https://forexnewsradar.com/openapi.json · https://forexnewsradar.com/llms.txt
- **Video Walkthroughs:** https://forexnewsradar.com/guides · https://www.youtube.com/@ForexNewsRadar
- **Engineering Deep Dive (Dev.to):** https://dev.to/forexnewsradar/why-mt5-calendarvaluehistory-fails-prop-firm-news-rules-and-how-to-build-a-fail-closed-gate-4o69
- **X / Community:** https://x.com/ForexNewsRadarX · https://www.reddit.com/r/ForexNewsRadar
