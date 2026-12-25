<div align="center">
  <a href="https://forexnewsradar.com">
    <img src="./docs/assets/banner-hero.png" alt="ForexNewsRadar: Post-News BUY/SELL Direction Predictions & Whipsaw VETO for 18 FX & Gold Pairs" width="100%" />
  </a>
</div>

# ForexNewsRadar MCP Server

[![MCP Check 100/100 Grade A](https://img.shields.io/badge/MCP_Check-100%2F100_Grade_A-1F6B43)](https://mcp.nischaldhakal.com.np/api/servers?q=forexnewsradar)
[![mcpwatch.io 97/100 Grade A](https://img.shields.io/badge/mcpwatch.io-97%2F100_Grade_A-1F6B43)](https://www.mcpwatch.io/s/com-forexnewsradar-mcp-a700dc2e)
[![Transport Streamable HTTP](https://img.shields.io/badge/Transport-Streamable_HTTP-100F0D)](https://forexnewsradar.com/.well-known/mcp.json)
[![Tools 5 Read-Only](https://img.shields.io/badge/Tools-5_Read--Only-100F0D)](#tools-resources--prompts)
[![Uptime Status](https://img.shields.io/badge/Status-Public_Uptime-1F6B43)](https://status.forexnewsradar.com)
[![Security: A — Skills Directory](https://www.skillsdirectory.com/api/skills/forexnewsradar-forexnewsradar-macro-gate/badge)](https://www.skillsdirectory.com/skills/forexnewsradar-forexnewsradar-macro-gate)
[![Pure Markdown Skill 0 Scripts](https://img.shields.io/badge/Skill-Pure_Markdown_0_Scripts-1F6B43)](#security-audits--verification)
[![Context7 Benchmark 92.2](https://img.shields.io/badge/Context7_Docs-92.2_Benchmark-1F6B43)](https://context7.com/forexnewsradar/forexnewsradar-mcp)

**ForexNewsRadar MCP (`https://forexnewsradar.com/mcp`)** is a stateless, read-only Streamable HTTP server that gives AI trading agents, coding assistants, and execution bots **post-release `BUY`, `SELL`, or `STAY OUT` macro verdicts** and **prop-firm `VETO` shields** across Gold (`XAU/USD`), Silver (`XAG/USD`), and 16 FX pairs.

> **Start with zero API key:** Leave `FNR_API_KEY` / `Authorization` unset to query live **`EUR/USD`** immediately (`30 req/min` on MCP, `120 req/min` on REST). Unlock Gold, Silver, and all 18 pairs free for 7 days (instant browser unlock, email only, no card, auto-expires) at **[forexnewsradar.com/trial](https://forexnewsradar.com/trial)**.

---

## What makes this different from an economic calendar?

An economic calendar tells you *when* CPI or Nonfarm Payrolls is scheduled. It cannot tell your agent whether the print triggered a genuine directional move or a two-way liquidity sweep that will stop out both sides.

| Capability | Typical Economic Calendar / XML Feed | ForexNewsRadar MCP (`v4.6.9`) |
| :--- | :--- | :--- |
| **Post-release direction** | None (raw timestamp + headline only) | Per-pair **Gradient-Boosted Decision Trees** publish fixed `BUY`, `SELL`, or `NEUTRAL` follow-through bias |
| **Whipsaw & chop protection** | None (static pause timers only) | 4 post-release `VETO` shields: **Whipsaw**, **Collision**, **Foreign Noise**, **Toxic Window** |
| **Prop-firm news windows** | Manual offset math (prone to DST bugs) | Dedicated `prop_safe_to_trade` boolean + `wait_seconds` for FTMO, FundingPips, and The5ers `T-5m` / `+5m` rules |
| **Failure behavior** | Empty array `[]` or `HTTP 429` looks like "no news" | Strict **fail-closed**: `stale: true`, `ok: false`, and `allowed_to_open_trade: false` never masquerade as `CLEAR` |
| **Context footprint & safety** | Generic web scrapers (SSRF / prompt-injection risk) | **5 strictly read-only tools**, fixed symbol parameters (zero arbitrary URLs), strict `Origin -> HTTP 403` |

---

## Quickstart (1-Command Install)

No local Node, Python, or Docker runtime is required. Connect directly over remote Streamable HTTP. *(If your agent still opens a trade during a `VETO`, that is a prompt problem, not a data problem.)*

### Universal CLI (`add-mcp`)

```bash
npx add-mcp 'https://forexnewsradar.com/mcp'
```

### Agent Skill (`skills.sh` & Skills Directory Grade A 100/100)

```bash
npx skills add ForexNewsRadar/forexnewsradar-mcp
```




> **Zero-script supply-chain posture:** Pure Markdown `SKILL.md` only — **0 local setup scripts, 0 shell hooks, 0 bundled binaries** (immune to setup-script trojans such as the Dec 2026 *LeaderboardCoup* campaign on `skills.sh`).
### 1-Click Agent Plugin Bundles (MCP + Pre-Trade Skill)

Install both the remote MCP server and the fail-closed `forexnewsradar-macro-gate` pre-trade skill in one command (pairs cleanly with execution plugins such as cTrader MCP or MT5):

```bash
# Claude Code Plugin Marketplace (keyless EUR/USD out of the box)
claude plugin marketplace add ForexNewsRadar/forexnewsradar-mcp
claude plugin install forexnewsradar@forexnewsradar-mcp

# Google Antigravity
agy plugin install https://github.com/ForexNewsRadar/forexnewsradar-mcp

# Gemini CLI
gemini extensions install https://github.com/ForexNewsRadar/forexnewsradar-mcp
```

### Claude Code (Raw MCP Command)

```bash
# Free live EUR/USD (no API key required)
claude mcp add --transport http forexnewsradar https://forexnewsradar.com/mcp

# Gold (XAUUSD) & all 18 pairs (240 req/min)
claude mcp add --transport http forexnewsradar https://forexnewsradar.com/mcp \
  --header "Authorization: Bearer ${FNR_API_KEY}"
```

### `.mcp.json` (Claude Code / Cursor / Codex)

> **Free live `EUR/USD`:** Omit the `"headers"` block completely to run keyless. Add `"headers"` when using a 7-day trial key or 30-day pass for Gold and all 18 pairs.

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

With an optional key (`Authorization: Bearer fnr_live_...`):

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

### Verify Live JSON in 3 Seconds (`curl` & Python SDK)

```bash
# Free live EUR/USD (200 OK, no key) | Unlock Gold & all 18 pairs free for 7 days (no card): https://forexnewsradar.com/trial
curl "https://forexnewsradar.com/api/v1/pairs/EURUSD?compact=1"
```

Example excerpt from the 15-field `compact=1` JSON payload (no signup or email required):

```json
{
  "symbol": "EURUSD",
  "status": "CLEAR",
  "safe_to_trade": true,
  "prop_safe_to_trade": true,
  "direction_bias": "NEUTRAL",
  "prop_wait_sec": 0,
  "stale": false
}
```

Headless Python bots can use the zero-dependency MIT client (`v1.2.1`):

```bash
pip install forexnewsradar
```

MetaTrader 5 Expert Advisors can connect with **zero `.dll` binaries** using the plain-text native `WebRequest()` header [`ForexNewsRadar.mqh`](https://forexnewsradar.com/downloads/ForexNewsRadar.mqh) (`v4.73`) and reference EA [`ForexNewsRadar_PropShield.mq5`](https://forexnewsradar.com/downloads/ForexNewsRadar_PropShield.mq5) (no auto-trade; it only gates entries).

---

## Tools, Resources & Prompts

All 5 tools are annotated `readOnlyHint: true`, `destructiveHint: false`, `idempotentHint: true`, and `openWorldHint: false`. Broker suffixes (`EURUSD.pro`, `XAUUSDm`, `GOLD`, `SILVER`) normalize automatically.

| Tool | When to Call | Inputs | Key Output Fields |
| :--- | :--- | :--- | :--- |
| **`check_prop_trade_gate`** | Before every trade entry or pending-order change | `symbol` (default `"EURUSD"`), `prop_account` (default `true`) | `allowed_to_open_trade`, `prop_safe_to_trade`, `safe_to_trade`, `status`, `direction_bias` (`BUY \| SELL \| NEUTRAL`), `wait_seconds`, `veto_reason`, `latest_release` |
| **`get_pair_telemetry`** | When you need full macro context, recent releases, and closed ECN trade history | `symbol` (default `"EURUSD"`), `max_releases` (`1..15`, default `5`) | `live_state.status` (`CLEAR \| PRE_NEWS \| BUY \| SELL \| VETO`), `agent_guidance`, `next_event`, `recent_releases`, `strategy_activity` |
| **`list_radar_pairs`** | To scan all 18 pairs for active directional impulses or active VETO halts | `filter` (`all`, `unlocked`, `active_signals`, `Metals`, `USD`, `EUR`, `JPY`, `GBP`), `compact` (default `true`) | `data[]` per-pair verdicts, `radar_health`, `returned_count`, `unchecked_locked_pairs_count` |
| **`get_macro_feed`** | To inspect upcoming high-impact catalysts and active session locks | `currency` (optional ISO), `symbol` (optional), `limit` (`0..25`, default `8`) | `upcoming_events` (`scheduled_at`, `starts_in_sec`, `pre_veto_minutes`), `active_vetoes`, `releases` |
| **`get_entitlement_status`** | To verify active key scope, expiration timestamp, and per-minute quota | None | `authenticated`, `tier`, `unlocked_pairs`, `expires_at`, `rate_limit_per_min` |

### Built-in Resources & Prompts

- **Resources:** `forexnewsradar://docs/llms` (full agent & API reference), `forexnewsradar://catalog/pairs` (18-pair metadata and peak sessions).
- **Prompts:** `pre_trade_prop_check` (single-pair prop-firm & whipsaw check), `session_macro_briefing` (Tokyo, London, or New York macro briefing).

---

## 18 Monitored Markets

- **Metals:** `XAUUSD` (Gold), `XAGUSD` (Silver)
- **FX Majors:** `EURUSD` *(free keyless)*, `GBPUSD`, `USDJPY`, `AUDUSD`, `USDCAD`, `USDCHF`, `NZDUSD`
- **JPY & Crosses:** `EURJPY`, `GBPJPY`, `AUDJPY`, `CADJPY`, `NZDJPY`, `CHFJPY`, `EURAUD`, `GBPAUD`, `EURCHF`

---

## Access, Rate Limits & Pricing (Zero Auto-Renewal)

All paid passes are **fixed-term one-time purchases** via Apple Pay, Google Pay, or Card (Whop Merchant of Record). Zero recurring billing, no card stored on ForexNewsRadar servers, and every pass expires automatically at the end of its term (for example, after day 30).

| Tier | Markets | MCP Rate Limit | REST Rate Limit | Price |
| :--- | :--- | :--- | :--- | :--- |
| **Free Keyless** | `EUR/USD` live | `30 req/min` | `120 req/min` | **$0** (no signup, no key) |
| **7-Day Free Trial** | All 18 pairs + Gold & Silver | `240 req/min` | `240 req/min` | **$0** ([forexnewsradar.com/trial](https://forexnewsradar.com/trial): email only, no card, auto-expires day 7) |
| **Single Pair Pass** | Any 1 pair (e.g. `XAUUSD` or `USDJPY`) | `240 req/min` | `240 req/min` | **$9** / 30d · **$24** / 90d · **$79** / 365d |
| **All 18 Pairs Pass** | All 18 FX, Gold & Silver pairs | `240 req/min` | `240 req/min` | **$29** / 30d · **$69** / 90d · **$199** / 365d |


### Autonomous Agent Pay-Per-Call (`x402` on Base USDC)

Autonomous AI agents with an EVM wallet can also pay per request on Base mainnet (`eip155:8453`, USDC, zero signup, zero API key) using the open HTTP `402` (`x402 v2`) protocol:

- **Discovery & Spec:** [`/.well-known/x402`](https://forexnewsradar.com/.well-known/x402) · [`/openapi.json`](https://forexnewsradar.com/openapi.json) (BaseScan EIP-191 verified `ownershipProofs`) · [`/llms.txt`](https://forexnewsradar.com/llms.txt)
- **Single-Pair Gate & Telemetry (`$0.01` USDC; `EUR/USD` free):** `GET /api/x402/gate?symbol=XAUUSD` · `GET /api/x402/pairs?symbol=XAUUSD`
- **Full 18-Pair Board & Macro Feed (`$0.03` USDC):** `GET /api/x402/board` · `GET /api/x402/feed`
- **Live x402 Storefronts:** [x402scan](https://www.x402scan.com/server/ceb3b9ab-8505-4d49-a773-8b3ac6ca28fb) · [Poncho](https://tryponcho.com/m/forexnewsradar.com)

*(For >30 calls/day, the 7-day no-card free trial or flat fixed-term `FNR_API_KEY` passes above remain significantly more cost-effective.)*

---

## Security, Audits & Verification

- **Pure Markdown Skill (Zero Local Execution):** `skills/forexnewsradar-macro-gate/SKILL.md` is audited **Grade A (100/100)** on [Skills Directory](https://www.skillsdirectory.com/skills/forexnewsradar-forexnewsradar-macro-gate) with **0 local setup scripts, 0 shell hooks, 0 post-install binaries, and 0 local env/filesystem reads** — directly countering the `doctor.mjs` setup-script infostealer vector documented by JFrog Security Research (*LeaderboardCoup*, Dec 21, 2026). All telemetry runs over stateless, read-only remote Streamable HTTP MCP.
- **Independent MCP Audits:** Graded **100/100 Grade A** on [MCP Check](https://mcp.nischaldhakal.com.np/api/servers?q=forexnewsradar), **97/100 Grade A** (`0` Critical/High/Medium findings) on [mcpwatch.io](https://www.mcpwatch.io/s/com-forexnewsradar-mcp-a700dc2e), and verified daily keyless on [mcptry.com](https://mcptry.com/servers/com.forexnewsradar/mcp).
- **Transport Hardening:** Stateless Cloudflare Workers edge runtime, strict `Origin` header validation (`HTTP 403 Forbidden` on unauthorized cross-site origins), zero cookie-CSRF surface, query-string secrets rejected with `HTTP 400`, and fail-closed auth (`401/403/429` without silent downgrade).
- **Transparency & Uptime:** Public methodology at [forexnewsradar.com/methodology](https://forexnewsradar.com/methodology), live unedited ECN blotter on [forexnewsradar.com](https://forexnewsradar.com/), OpenAPI 3.1 spec at [`/openapi.json`](https://forexnewsradar.com/openapi.json), and public uptime monitoring at [status.forexnewsradar.com](https://status.forexnewsradar.com).

---

*Software-only market telemetry and risk-gating infrastructure. Not investment advice.*
