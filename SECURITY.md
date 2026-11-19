# Security Policy

## Scope & Architecture Guarantees

This repository (`ForexNewsRadar/forexnewsradar-mcp`) contains open-source client SDK code, MetaTrader 5 MQL5 integration files (`Zero-DLL`), and the zero-dependency local Stdio-to-Streamable-HTTP bridge (`bridge/fnr-mcp-bridge.mjs`).

### Read-Only & Fail-Closed Design
- **Zero Order Execution Over MCP:** All five tools exposed by `https://forexnewsradar.com/mcp` (`check_prop_trade_gate`, `get_pair_telemetry`, `list_radar_pairs`, `get_macro_feed`, `get_entitlement_status`) are strictly read-only. They cannot open, modify, or close brokerage positions and never request broker credentials.
- **Fail-Closed Safety Defaults:** Unknown tool arguments, stale heartbeats (`> 45s`), HTTP 402/5xx responses, and network timeouts resolve to `prop_safe_to_trade: false` / `0.0`.
- **Credential Hygiene:**
  - `POST /mcp` rejects query-string tokens, browser cookies, unexpanded placeholders (`${FNR_API_KEY}`), and unauthorized browser `Origin` headers.
  - `bridge/fnr-mcp-bridge.mjs` enforces hostname/TLS pinning strictly to `https://forexnewsradar.com/mcp` (or local loopback for testing), sets `redirect: 'error'` to prevent cross-origin Bearer leaks, and redacts `fnr_live_` tokens from diagnostic output.
- **Zero-DLL MQL5:** `mt5/ForexNewsRadar_PropShield.mq5` and `mt5/ForexNewsRadar.mqh` require zero external `.dll` imports and rely exclusively on native MQL5 `WebRequest()` and volatile `GlobalVariableTemp()`.

## Supported Versions

| Version | Supported |
| :--- | :--- |
| `4.6.x` | Yes |
| `< 4.6.0` | No |

## Reporting a Vulnerability

Please report suspected security issues in the client SDK, MQL5 integration, Stdio bridge, or production MCP/REST endpoints privately to:

- **Email:** `support@forexnewsradar.com`

Include reproduction steps, affected component (`bridge`, `mt5`, `/mcp`, or `/api/v1`), and impact assessment. Please do not open public GitHub issues for unpatched security vulnerabilities.
