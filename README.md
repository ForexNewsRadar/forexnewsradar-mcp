<div align="center">
  <a href="https://forexnewsradar.com">
    <img src="./docs/assets/banner-hero.png" alt="ForexNewsRadar: Post-News BUY/SELL Direction Predictions & Whipsaw VETO for 18 FX & Gold Pairs" width="100%" />
  </a>

  <br />
  <br />

  <h1>ForexNewsRadar MCP Server &amp; Zero-DLL MT5 SDK</h1>

  <p>
    <strong>Post-News <code>BUY</code> / <code>SELL</code> Direction Predictions &amp; Whipsaw <code>VETO</code> Across 18 FX &amp; Gold Pairs<br />
    Official Remote MCP Server (<code>com.forexnewsradar/mcp</code>), Keyless Stdio Bridge &amp; Zero-DLL MQL5 SDK (built-in <code>T-5m</code> Prop Shield)</strong>
  </p>

  <p>
    <a href="https://github.com/ForexNewsRadar/forexnewsradar-mcp/actions/workflows/ci.yml"><img src="https://github.com/ForexNewsRadar/forexnewsradar-mcp/actions/workflows/ci.yml/badge.svg" alt="CI Status" /></a>
    <a href="https://forexnewsradar.com/trial"><img src="https://img.shields.io/badge/7--Day_Free_Trial-All_18_Pairs_%C2%B7_No_Card-C2994A?style=flat-square&logoColor=1D1B17" alt="7-Day Free Trial" /></a>
    <a href="https://registry.modelcontextprotocol.io/?q=com.forexnewsradar"><img src="https://img.shields.io/badge/MCP_Registry-com.forexnewsradar%2Fmcp-1D1B17?style=flat-square&logo=modelcontextprotocol&logoColor=1F6B43" alt="Official MCP Registry" /></a>
    <a href="https://forexnewsradar.com/.well-known/mcp.json"><img src="https://img.shields.io/badge/MCP-Streamable_HTTP-1D1B17?style=flat-square&logoColor=C2994A" alt="MCP Streamable HTTP" /></a>
    <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-1D1B17?style=flat-square&logoColor=C2994A" alt="MIT License" /></a>
    <a href="./SECURITY.md"><img src="https://img.shields.io/badge/Security-100%25_Read--Only-1D1B17?style=flat-square&logoColor=1F6B43" alt="Read-Only Security" /></a>
    <a href="./mt5/ForexNewsRadar_PropShield.mq5"><img src="https://img.shields.io/badge/MetaTrader_5-Zero--DLL_MQL5-1D1B17?style=flat-square&logoColor=C2994A" alt="Zero-DLL MQL5" /></a>
    <a href="https://glama.ai/mcp/servers/ForexNewsRadar/forexnewsradar-mcp"><img src="https://glama.ai/mcp/servers/ForexNewsRadar/forexnewsradar-mcp/badges/score.svg" alt="Glama MCP Server" /></a>
  </p>

  <p>
    <a href="https://forexnewsradar.com">Live Terminal</a> &nbsp;&bull;&nbsp;
    <a href="https://forexnewsradar.com/trial">7-Day Free Trial (No Card)</a> &nbsp;&bull;&nbsp;
    <a href="https://forexnewsradar.com/?mcp=1">MCP Setup</a> &nbsp;&bull;&nbsp;
    <a href="https://forexnewsradar.com/solutions">Engineering Playbooks</a> &nbsp;&bull;&nbsp;
    <a href="https://forexnewsradar.com/guides">Video Academy</a> &nbsp;&bull;&nbsp;
    <a href="https://forexnewsradar.com/openapi.json">OpenAPI 3.1</a> &nbsp;&bull;&nbsp;
    <a href="https://forexnewsradar.com/llms.txt">llms.txt</a> &nbsp;&bull;&nbsp;<a href="https://status.forexnewsradar.com">Live Status</a>
  </p>
</div>

---

## Overview

**[ForexNewsRadar](https://forexnewsradar.com)** delivers **post-news directional predictions (`BUY` / `SELL` / `NEUTRAL`)** and **4 post-release `VETO` shields** (`Whipsaw`, `Collision`, `Foreign Noise`, `Toxic Window`) across **18 FX majors, JPY crosses, Gold (`XAUUSD`), and Silver (`XAGUSD`)** using per-pair Gradient-Boosted Decision Tree models evaluated on unrevised first-print macro releases and post-print microstructure—with a strict **prop-firm `T-5m` pre/post-news compliance shield** (**FTMO**, **FundingPips**, **The5ers**) built in as a bonus.

- **Free Forever on `EUR/USD`:** Live REST API, Remote MCP, and Stdio bridge work on `EUR/USD` with **no API key**.
- **7-Day Free Trial (All 18 Pairs):** Unlock Gold (`XAUUSD`), Silver (`XAGUSD`), and all 18 FX pairs at **[`forexnewsradar.com/trial`](https://forexnewsradar.com/trial)** — email only, no card, expires automatically.
- **Production Remote MCP Endpoint:** **`https://forexnewsradar.com/mcp`** (Cloudflare Edge Streamable HTTP).

---

## System Architecture

One real-time quantitative engine serves human desks, MetaTrader 5 bots (including compiled `.ex5` EAs), and AI coding/trading agents without fragile scraper rate limits or broker clock drift:

```mermaid
flowchart LR
  Edge["ForexNewsRadar Cloudflare Edge\n18 FX & Gold · Post-News BUY/SELL Drift + 4-Guard VETO"]

  Edge -->|"Streamable HTTP MCP\nPOST /mcp (Keyless EUR/USD + 18-Pair Key)"| Agents["AI Agents & Native Clients\nClaude Code · Cursor · Codex · ChatGPT · MT5 MCP"]
  Edge -->|"Zero-Dep Stdio Bridge\nbridge/fnr-mcp-bridge.mjs"| Stdio["Stdio-Only Hosts\nClaude Desktop · Windsurf · Cline · Antigravity"]
  Edge -->|"Compact JSON (4 req/min)\nGET /api/v1/pairs?compact=1"| Hub["MT5 Master Hub EA\nmt5/ForexNewsRadar_PropShield.mq5"]

  Hub -->|"GlobalVariableTemp()\n~0.001ms Volatile RAM Bus"| EAs["Custom .mq5 EAs\nmt5/ForexNewsRadar.mqh (FNR_GetBias + FNR_IsPropSafe)"]
  Hub -->|"OnTradeTransaction()\n8/min Hyperactivity Cap"| Ex5["Compiled .ex5 Bots\nPending-Order Sweep Only"]
```

---

## Repository Contents

```text
.
├── .github/workflows/ci.yml    # Automated JS, JSON, MQL5 & asset CI
├── package.json                # Zero-dep Node >=18.17 pkg & npx bin
├── server.json                 # Official MCP Registry manifest
├── glama.json                  # Glama directory maintainer manifest
├── smithery.yaml               # Remote HTTP config schema
├── SECURITY.md                 # Security policy & disclosure email
├── CONTRIBUTING.md             # Contribution & PR guidelines
├── bridge/
│   └── fnr-mcp-bridge.mjs      # Hardened keyless-ready Stdio -> HTTP MCP bridge
├── mt5/
│   ├── ForexNewsRadar_PropShield.mq5  # Zero-DLL Master Hub EA
│   └── ForexNewsRadar.mqh             # Hybrid RAM/WebRequest Prediction & Shield header
├── docs/assets/                # F3 Ultra banner & technical visuals
└── LICENSE                     # MIT License
```

---

## 1. Remote Streamable HTTP MCP Server (`com.forexnewsradar/mcp`)

| Property | Value |
| :--- | :--- |
| **Official Registry ID** | [`com.forexnewsradar/mcp`](https://registry.modelcontextprotocol.io/?q=com.forexnewsradar) |
| **Production Endpoint** | `https://forexnewsradar.com/mcp` |
| **Glama Server & Inspector** | [`glama.ai/mcp/servers/ForexNewsRadar/forexnewsradar-mcp`](https://glama.ai/mcp/servers/ForexNewsRadar/forexnewsradar-mcp) |
| **Protocol Compatibility** | `2026-07-28`, `2025-11-25`, `2025-06-18`, `2025-03-26`, `2024-11-05` |
| **Discovery Metadata** | [`/.well-known/mcp.json`](https://forexnewsradar.com/.well-known/mcp.json) (RFC 8615) &nbsp;&bull;&nbsp; [`/.well-known/oauth-protected-resource`](https://forexnewsradar.com/.well-known/oauth-protected-resource) (RFC 9728) |
| **Authentication** | **Keyless on `EUR/USD`** (leave `FNR_API_KEY` unset); optional `Authorization: Bearer <FNR_API_KEY>` unlocks Gold (`XAUUSD`) & all 18 pairs ([7-Day Free Trial](https://forexnewsradar.com/trial), no card) |

### Claude Code (1-Line CLI — Works Keyless on `EUR/USD`!)

```bash
# Instant keyless EUR/USD setup (no key needed)
claude mcp add --transport http forexnewsradar https://forexnewsradar.com/mcp

# Or unlock Gold (XAUUSD) & all 18 pairs with a free 7-day trial key from https://forexnewsradar.com/trial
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
      "url": "https://forexnewsradar.com/mcp"
    }
  }
}
```

*(Add `"headers": { "Authorization": "Bearer ${FNR_API_KEY}" }` to unlock Gold and all 18 pairs.)*

### Native MetaTrader 5 MCP Client

In current MetaTrader 5 builds with native MCP client support:
1. Open `Tools -> Options -> MCP`.
2. Click **`+ Add new MCP server`**.
3. Set **Endpoint** to `https://forexnewsradar.com/mcp` (and optionally paste your `FNR_API_KEY` for Gold & all 18 pairs).

### Stdio-Only Hosts (Claude Desktop, Windsurf, Cline, Antigravity)

Run the zero-dependency Node.js (`>=18.17.0`) bridge directly via `npx` (leave `env` empty for free live `EUR/USD`, or pass `FNR_API_KEY` for all 18 pairs):

```json
{
  "mcpServers": {
    "forexnewsradar": {
      "command": "npx",
      "args": ["-y", "github:ForexNewsRadar/forexnewsradar-mcp"]
    }
  }
}
```

When cloning locally, you can save `FNR_API_KEY=fnr_live_...` inside a gitignored `.env` file in the repository root (`bridge/fnr-mcp-bridge.mjs` reads it automatically).

### Five Strictly Read-Only MCP Tools

All five tools enforce an `Object.hasOwn` parameter allowlist (failing closed on unknown arguments) and normalize spoken aliases (`GOLD -> XAUUSD`, `SILVER -> XAGUSD`) plus broker suffixes (`EURUSD.pro`, `XAUUSDm`, `mEURUSD`) server-side:

| Tool | Purpose & Returned Fields |
| :--- | :--- |
| `check_prop_trade_gate` | Instant post-news verdict & pre-trade gate returning directional bias (`BUY` / `SELL` / `NEUTRAL`), `VETO` reason, `prop_safe_to_trade` (`T-5m` bonus shield), `wait_seconds`, and `surprise_z` |
| `get_pair_telemetry` | Full instrument telemetry: `live_state`, `agent_guidance`, next Tier-1 catalyst countdown, recent macro prints (`Actual vs. Forecast`, `surprise_z`), and closed ECN fills |
| `list_radar_pairs` | Multi-pair snapshot across Tokyo, London, and New York sessions (`all`, `unlocked`, `active_signals`, `Metals`, `USD`, `EUR`, `JPY`, `GBP`) |
| `get_macro_feed` | Unified stream of upcoming Red-Folder catalysts, active `PRE_NEWS` / `VETO` locks, and recent macro prints |
| `get_entitlement_status` | Introspects active mode (Free `EUR/USD` or 18-pair key), expiry timestamp, and per-minute quota (`240 req/min`) |

---

## 2. Zero-DLL MetaTrader 5 Prediction SDK & PropShield EA

[`mt5/ForexNewsRadar_PropShield.mq5`](./mt5/ForexNewsRadar_PropShield.mq5) and [`mt5/ForexNewsRadar.mqh`](./mt5/ForexNewsRadar.mqh) deliver live post-news directional bias (`BUY` / `SELL` / `VETO`) plus built-in prop-firm `T-5m` protection with zero DLLs—eliminating broken `CalendarValueHistory()` / `MqlCalendarValue` calls on white-label servers (direct download under [Releases `v4.6.5`](https://github.com/ForexNewsRadar/forexnewsradar-mcp/releases/tag/v4.6.5)):

1. Attach `ForexNewsRadar_PropShield.mq5` to **one chart** (for example `EURUSD`).
2. Whitelist `https://forexnewsradar.com` in `Tools -> Options -> Expert Advisors -> Allow WebRequest for listed URL`.
3. Every 15 seconds (`4 req/min`), the Hub EA fetches `GET /api/v1/pairs?compact=1`, displays live status across open charts, and updates volatile RAM globals via `GlobalVariableTemp()`:

| Volatile RAM Global | Semantics |
| :--- | :--- |
| `FNR_HEARTBEAT_TS` | UTC epoch timestamp of the last valid sync (fail-closed if missing or older than `45s`) |
| `FNR_BIAS_<SYM>` | `1.0` (`BUY`), `-1.0` (`SELL`), or `0.0` (`NEUTRAL`) post-news directional prediction |
| `FNR_PROP_SAFE_<SYM>` | `1.0` when clear to trade; `0.0` during `VETO`, `T-5m PRE_NEWS`, 5-minute post-release window, stale feed, or locked pair |
| `FNR_WAIT_SEC_<SYM>` | Exact countdown in seconds until the restricted window clears |
| `FNR_UNLOCKED_<SYM>` | `1.0` if the pair is unlocked on the active key |

For compiled third-party `.ex5` bots without source code, optional pending-order protection (`InpDeletePendingOnVeto = true`, `false` by default) intercepts pending orders via `OnTradeTransaction(TRADE_TRANSACTION_ORDER_ADD)` during active `PRE_NEWS` / `VETO` windows, **never touches open market positions**, and enforces an `InpMaxDeletesPerMin = 8` circuit breaker.

### Drop-In MQL5 Check (`mt5/ForexNewsRadar.mqh`)

Copy [`mt5/ForexNewsRadar.mqh`](./mt5/ForexNewsRadar.mqh) into `MQL5/Include/`:

```mql5
#include <ForexNewsRadar.mqh> // Place ForexNewsRadar.mqh inside MQL5/Include/

input string InpFnrApiKey = ""; // Leave blank for free live EUR/USD, or paste 7-day trial key

void OnTick() {
   // Reads PropShield RAM globals in ~0.001ms (or falls back to cached WebRequest)
   if(!FNR_IsPropSafe(_Symbol, InpFnrApiKey)) {
      return; // VETO or T-5m restricted news window active
   }
   // Optional: inspect live post-news directional bias (+1 BUY, -1 SELL, 0 NEUTRAL)
   int bias = FNR_GetBias(_Symbol, InpFnrApiKey);
}
```

---

## 3. Test the Live Wire Without an API Key

`EUR/USD` telemetry and MCP discovery metadata are open permanently with no API key required:

```bash
# RFC 8615 MCP Server Card (capabilities & tool schemas)
curl -sS https://forexnewsradar.com/.well-known/mcp.json

# Full EUR/USD live post-news telemetry (BUY/SELL/VETO state, agent_guidance, recent releases)
curl -sS https://forexnewsradar.com/api/v1/pairs/EURUSD

# ~250-byte flat JSON payload tailored for MQL5 WebRequest() char[] buffers
curl -sS "https://forexnewsradar.com/api/v1/pairs/EURUSD?compact=1"
```

---

## 4. Security & Read-Only Guarantees

See [`SECURITY.md`](./SECURITY.md) for the full disclosure policy:
- **100% Read-Only MCP:** None of the 5 MCP tools can place, modify, or close trades, or access broker accounts.
- **Fail-Closed Validation:** Unknown tool arguments (`Object.hasOwn` allowlist), stale heartbeats, and HTTP 402/5xx errors default to `prop_safe_to_trade: false`.
- **Hardened Stdio Bridge:** `bridge/fnr-mcp-bridge.mjs` uses zero npm dependencies, supports keyless free `EUR/USD`, pins HTTPS requests strictly to `forexnewsradar.com`, enforces `redirect: 'error'`, and redacts `fnr_live_` tokens in error output.
- **Zero-DLL MQL5:** Both `.mq5` and `.mqh` files compile cleanly in MetaEditor using only native `WebRequest()` and `GlobalVariableTemp()`.

---

## 5. Official Platform Resources & Engineering Playbooks

### Core Product & Machine-Readable Specs
- **Live 18-Pair Terminal (`EUR/USD` Free Forever):** https://forexnewsradar.com
- **7-Day Free Trial (All 18 Pairs · Email Only · No Card):** https://forexnewsradar.com/trial
- **MCP Integration Portal & Quickstart:** https://forexnewsradar.com/?mcp=1
- **Official MCP Registry Listing:** https://registry.modelcontextprotocol.io/?q=com.forexnewsradar
- **Glama MCP Listing:** https://glama.ai/mcp/servers/ForexNewsRadar/forexnewsradar-mcp
- **OpenAPI 3.1 Specification:** https://forexnewsradar.com/openapi.json
- **Agent Docs (`/llms.txt` & `/llms-full.txt`):** https://forexnewsradar.com/llms.txt &nbsp;&bull;&nbsp; https://forexnewsradar.com/llms-full.txt
- **Partner & Affiliate Portal (`35%–50%`):** https://forexnewsradar.com/partners

### Engineering Playbooks (`/solutions`) & Video Academy (`/guides`)
- **[XAUUSD Gold CPI & NFP News Signal API](https://forexnewsradar.com/solutions/xauusd-gold-cpi-nfp-news-api):** Post-release Gold direction & whipsaw `VETO`
- **[Forex & Gold Macro Drift API](https://forexnewsradar.com/solutions/forex-gold-macro-drift-api):** Quantitative 15–60m+ post-announcement macro drift telemetry
- **[Prop-Firm News Rule MT5 EA Guide](https://forexnewsradar.com/solutions/prop-firm-news-rule-mt5-ea):** FTMO, FundingPips & The5ers `T-5m` compliance
- **[Forex & Gold Macro News MCP Server Guide](https://forexnewsradar.com/solutions/forex-gold-macro-news-mcp-server):** Connecting Claude Code, Cursor, Codex, ChatGPT & native MT5
- **[Quant Video Academy (`/guides`)](https://forexnewsradar.com/guides)** &nbsp;&bull;&nbsp; **[YouTube `@ForexNewsRadar`](https://www.youtube.com/@ForexNewsRadar)**

### Flagship Live Pair Pages & Community
- **Live Instrument Telemetry:** [EUR/USD](https://forexnewsradar.com/pairs/eurusd) &nbsp;&bull;&nbsp; [XAU/USD (Gold)](https://forexnewsradar.com/pairs/xauusd) &nbsp;&bull;&nbsp; [XAG/USD (Silver)](https://forexnewsradar.com/pairs/xagusd) &nbsp;&bull;&nbsp; [GBP/USD](https://forexnewsradar.com/pairs/gbpusd) &nbsp;&bull;&nbsp; [USD/JPY](https://forexnewsradar.com/pairs/usdjpy) &nbsp;&bull;&nbsp; [GBP/JPY](https://forexnewsradar.com/pairs/gbpjpy)
- **Community & Updates:** [X `@ForexNewsRadarX`](https://x.com/ForexNewsRadarX) &nbsp;&bull;&nbsp; [Reddit `r/ForexNewsRadar`](https://reddit.com/r/ForexNewsRadar) &nbsp;&bull;&nbsp; [Dev.to `@forexnewsradar`](https://dev.to/forexnewsradar)
