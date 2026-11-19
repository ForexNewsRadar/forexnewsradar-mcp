# Contributing to ForexNewsRadar SDK

Thank you for your interest in improving the open-source **ForexNewsRadar MCP Bridge** and **Zero-DLL MetaTrader 5 PropShield SDK**.

## Scope of This Repository

This repository hosts strictly open-source, client-side components:
- `bridge/fnr-mcp-bridge.mjs`: zero-dependency Node.js (`>=18.17.0`) Stdio-to-Streamable-HTTP bridge
- `mt5/ForexNewsRadar_PropShield.mq5` & `mt5/ForexNewsRadar.mqh`: zero-DLL MQL5 risk-gate integration
- `server.json`, `glama.json`, `smithery.yaml`, and `package.json`: MCP registry & packaging manifests

## Engineering Standards

1. **Zero External Dependencies in `bridge/`:** Keep `bridge/fnr-mcp-bridge.mjs` dependency-free using only Node.js built-ins.
2. **Zero-DLL Invariant in `mt5/`:** Never introduce `#import` DLL dependencies. All MQL5 code must compile cleanly in MetaEditor using native `WebRequest()` and volatile `GlobalVariableTemp()`.
3. **Fail-Closed Safety:** Any network error, stale heartbeat (`> 45s`), or malformed response must resolve to `prop_safe_to_trade: false` / `0.0` (while bypassing live HTTP inside `MQL_TESTER`).
4. **No Credentials in Commits:** Never commit `.env` files, `fnr_live_` keys, or broker account identifiers.

## Local Verification Before Opening a PR

```bash
node --check bridge/fnr-mcp-bridge.mjs
```

All pull requests run automated CI checks via `.github/workflows/ci.yml`.

## Security Reports

Do **not** open a public issue for security vulnerabilities. Follow the private disclosure process in [`SECURITY.md`](./SECURITY.md) (`support@forexnewsradar.com`).
