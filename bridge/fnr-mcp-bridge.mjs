#!/usr/bin/env node
// ForexNewsRadar â€” Zero-Dependency Local Stdio-to-Streamable-HTTP MCP Bridge (2026-07-28 Ready)
//
// Connects any Stdio-based MCP host (Antigravity IDE, Claude Desktop, Windsurf, Cline) directly to
// the live production `https://forexnewsradar.com/mcp` Streamable HTTP endpoint while reading
// `FNR_OPERATOR_API_KEY` or `FNR_API_KEY` safely from environment or local gitignored `.env`
// (zero plaintext API tokens stored inside `mcp_config.json` or printed to logs).
//
// Hardening & 2026 Spec Features:
// - Hostname/TLS pinning (`https://forexnewsradar.com/mcp` or loopback `http://127.0.0.1|localhost:<port>/mcp`)
// - `redirect: 'error'` so HTTP 307/308 redirects can NEVER leak Bearer credentials cross-origin
// - Strict `fnr_live_<48hex>` validation + automatic token redaction in error diagnostics
// - Supports BOTH newline-delimited JSON-RPC (official MCP Stdio spec) AND LSP Content-Length framing
// - Tracks & forwards `MCP-Protocol-Version` (`2026-07-28` / `2025-11-25` / `2025-06-18`), `Mcp-Method`, and `Mcp-Name`

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(SCRIPT_DIR, '..');
const ENV_PATH = path.join(ROOT, '.env');
const MAX_BUFFER_BYTES = 256 * 1024;
const FETCH_TIMEOUT_MS = 15_000;
const TOKEN_FORMAT_RE = /^fnr_live_[0-9a-f]{48}$/;
const PLACEHOLDER_KEY_RE = /^(?:fnr_dummy_[a-z0-9_-]*|\$\{FNR_API_KEY\}|<FNR_API_KEY>|dummy|placeholder|your[_-]?fnr[_-]?api[_-]?key|your[_-]?api[_-]?key|test(?:[_-]?key)?|demo|example|changeme|none|null|undefined)$/i;

process.stdout.on('error', (err) => {
  if (err && err.code === 'EPIPE') process.exit(0);
});

function redactSecrets(str) {
  return String(str || '').replace(/fnr_live_[0-9a-fA-F]+/gi, 'fnr_live_[REDACTED]');
}

function loadLocalEnv(filePath) {
  const out = {};
  if (!fs.existsSync(filePath)) return out;
  for (const line of fs.readFileSync(filePath, 'utf8').split(/\r?\n/)) {
    const t = line.trim();
    if (!t || t.startsWith('#') || !t.includes('=')) continue;
    const idx = t.indexOf('=');
    const k = t.slice(0, idx).trim();
    let v = t.slice(idx + 1).trim();
    if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) {
      v = v.slice(1, -1);
    }
    out[k] = v;
  }
  return out;
}

export function isPinnedSafeMcpUrl(rawUrl) {
  try {
    const u = new URL(String(rawUrl || '').trim());
    if (u.username || u.password || u.search) return false;
    if (u.pathname !== '/mcp' && u.pathname !== '/mcp/') return false;
    const host = u.hostname.toLowerCase();
    if (u.protocol === 'https:' && (host === 'forexnewsradar.com' || host.endsWith('.forexnewsradar.com'))) {
      return true;
    }
    if (u.protocol === 'http:' && (host === '127.0.0.1' || host === 'localhost' || host === '[::1]')) {
      return true;
    }
    return false;
  } catch {
    return false;
  }
}

const dotEnv = loadLocalEnv(ENV_PATH);
const MCP_URL = (process.env.FNR_MCP_URL || dotEnv.FNR_MCP_URL || 'https://forexnewsradar.com/mcp').trim();
const API_KEY = (
  process.env.FNR_API_KEY ||
  process.env.FNR_OPERATOR_API_KEY ||
  dotEnv.FNR_OPERATOR_API_KEY ||
  dotEnv.FNR_API_KEY ||
  ''
).trim();

let negotiatedProtocolVersion = '';

function writeStdioMessage(obj, useContentLength = false) {
  const json = JSON.stringify(obj);
  if (useContentLength) {
    const byteLen = Buffer.byteLength(json, 'utf8');
    process.stdout.write(`Content-Length: ${byteLen}\r\n\r\n${json}`);
  } else {
    process.stdout.write(`${json}\n`);
  }
}

function isPureNotificationOrClientReply(payload) {
  const isSilentItem = (m) => {
    if (!m || typeof m !== 'object' || Array.isArray(m)) return false;
    if (!Object.prototype.hasOwnProperty.call(m, 'method')) return true;
    return !Object.prototype.hasOwnProperty.call(m, 'id');
  };
  if (Array.isArray(payload)) {
    return payload.length > 0 && payload.every(isSilentItem);
  }
  return isSilentItem(payload);
}

async function forwardJsonRpcFrame(rawJson, useContentLength) {
  let parsed;
  try {
    parsed = JSON.parse(rawJson);
  } catch {
    writeStdioMessage(
      { jsonrpc: '2.0', id: null, error: { code: -32700, message: 'Parse error on stdio frame' } },
      useContentLength
    );
    return;
  }

  const silent = isPureNotificationOrClientReply(parsed);
  const rawId = Array.isArray(parsed) ? null : parsed?.id;
  const reqId =
    typeof rawId === 'string' || (typeof rawId === 'number' && Number.isFinite(rawId))
      ? rawId
      : null;

  if (!isPinnedSafeMcpUrl(MCP_URL)) {
    if (!silent) {
      writeStdioMessage(
        {
          jsonrpc: '2.0',
          id: reqId,
          error: {
            code: -32000,
            message:
              'Blocked unsafe FNR_MCP_URL: only https://forexnewsradar.com/mcp or local loopback /mcp is permitted.',
          },
        },
        useContentLength
      );
    }
    return;
  }

  const effectiveKey = PLACEHOLDER_KEY_RE.test(API_KEY) ? '' : API_KEY;
  if (effectiveKey && !TOKEN_FORMAT_RE.test(effectiveKey)) {
    if (!silent) {
      writeStdioMessage(
        {
          jsonrpc: '2.0',
          id: reqId,
          error: {
            code: -32001,
            message:
              'Invalid FNR_API_KEY (expected fnr_live_<48hex>). Leave FNR_API_KEY unset for free live EUR/USD, or unlock all 18 pairs at https://forexnewsradar.com/trial',
          },
        },
        useContentLength
      );
    }
    return;
  }

  const headers = {
    'Content-Type': 'application/json',
    Accept: 'application/json, text/event-stream',
  };
  if (effectiveKey) {
    headers.Authorization = `Bearer ${effectiveKey}`;
  }

  if (!Array.isArray(parsed) && parsed && typeof parsed === 'object') {
    const metaVer = parsed.params?._meta?.['io.modelcontextprotocol/protocolVersion'];
    const outVer = typeof metaVer === 'string' && metaVer.trim() ? metaVer.trim() : negotiatedProtocolVersion;
    if (outVer) {
      headers['MCP-Protocol-Version'] = outVer;
    }
    if (typeof parsed.method === 'string' && parsed.method) {
      headers['Mcp-Method'] = parsed.method.slice(0, 80);
    }
    const targetName = parsed.params?.name ?? parsed.params?.uri;
    if (typeof targetName === 'string' && targetName) {
      headers['Mcp-Name'] = targetName.slice(0, 140);
    }
  } else if (negotiatedProtocolVersion) {
    headers['MCP-Protocol-Version'] = negotiatedProtocolVersion;
  }

  try {
    const res = await fetch(MCP_URL, {
      method: 'POST',
      headers,
      body: JSON.stringify(parsed),
      redirect: 'error',
      signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
    });

    if (res.status === 202 || silent) return;

    const respVer = (res.headers.get('MCP-Protocol-Version') || '').trim();
    if (respVer && !negotiatedProtocolVersion) {
      negotiatedProtocolVersion = respVer;
    }

    const text = await res.text();
    if (!text.trim()) return;

    let outObj;
    try {
      outObj = JSON.parse(text);
    } catch {
      writeStdioMessage(
        {
          jsonrpc: '2.0',
          id: reqId,
          error: { code: -32603, message: `Upstream MCP HTTP ${res.status} returned non-JSON body` },
        },
        useContentLength
      );
      return;
    }

    if (!Array.isArray(parsed)) {
      if (parsed?.method === 'initialize' && typeof outObj?.result?.protocolVersion === 'string') {
        negotiatedProtocolVersion = outObj.result.protocolVersion;
      } else if (
        parsed?.method === 'server/discover' &&
        Array.isArray(outObj?.result?.supportedVersions) &&
        outObj.result.supportedVersions.includes('2026-07-28')
      ) {
        negotiatedProtocolVersion = '2026-07-28';
      }
      if (!res.ok && outObj && typeof outObj === 'object' && !Array.isArray(outObj) && outObj.error) {
        outObj.id = reqId;
      }
    }

    writeStdioMessage(outObj, useContentLength);
  } catch (err) {
    if (silent) return;
    writeStdioMessage(
      {
        jsonrpc: '2.0',
        id: reqId,
        error: {
          code: -32603,
          message: `Remote MCP request failed: ${redactSecrets(err?.message || err).slice(0, 180)}`,
        },
      },
      useContentLength
    );
  }
}

let buf = Buffer.alloc(0);
let dispatchChain = Promise.resolve();
let lastUseContentLength = false;

function drainBuffer() {
  while (buf.length > 0) {
    let trimIdx = 0;
    while (
      trimIdx < buf.length &&
      (buf[trimIdx] === 0x0d || buf[trimIdx] === 0x0a || buf[trimIdx] === 0x20 || buf[trimIdx] === 0x09)
    ) {
      trimIdx += 1;
    }
    if (trimIdx > 0) buf = buf.subarray(trimIdx);
    if (buf.length === 0) return;

    const firstByte = buf[0];
    const looksJsonStart = firstByte === 0x7b /* { */ || firstByte === 0x5b /* [ */;
    if (!looksJsonStart) {
      const headAscii = buf.subarray(0, Math.min(buf.length, 32)).toString('ascii');
      if (buf.length < 16 && /^[a-z-]+:?$/i.test(headAscii) && !headAscii.includes('\n')) {
        return; // Wait for full header prefix chunk
      }
      if (/^(?:content-length|content-type):/i.test(headAscii)) {
        lastUseContentLength = true;
        let sepIdx = buf.indexOf('\r\n\r\n');
        let sepLen = 4;
        if (sepIdx === -1) {
          sepIdx = buf.indexOf('\n\n');
          sepLen = 2;
        }
        if (sepIdx === -1) return;
        const headerStr = buf.subarray(0, sepIdx).toString('ascii');
        const m = headerStr.match(/(?:^|\r?\n)content-length:\s*(\d+)/i);
        const bodyLen = m ? parseInt(m[1], 10) : NaN;
        if (!Number.isFinite(bodyLen) || bodyLen < 0 || bodyLen > MAX_BUFFER_BYTES) {
          buf = Buffer.alloc(0);
          return;
        }
        const totalLen = sepIdx + sepLen + bodyLen;
        if (buf.length < totalLen) return;
        const rawJson = buf.subarray(sepIdx + sepLen, totalLen).toString('utf8');
        buf = buf.subarray(totalLen);
        dispatchChain = dispatchChain.then(() => forwardJsonRpcFrame(rawJson, true)).catch(() => {});
        continue;
      }
    }

    const nlIdx = buf.indexOf(0x0a);
    if (nlIdx === -1) return;
    const lineStr = buf.subarray(0, nlIdx).toString('utf8').trim();
    buf = buf.subarray(nlIdx + 1);
    if (!lineStr) continue;
    lastUseContentLength = false;
    dispatchChain = dispatchChain.then(() => forwardJsonRpcFrame(lineStr, false)).catch(() => {});
  }
}

const isDirectCliExecution =
  (() => { if (!process.argv[1]) return false; try { return fs.realpathSync(process.argv[1]) === fs.realpathSync(fileURLToPath(import.meta.url)); } catch { return path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url)); } })();

if (isDirectCliExecution) {
  process.stdin.on('data', (chunk) => {
    buf = Buffer.concat([buf, chunk]);
    if (buf.length > MAX_BUFFER_BYTES) {
      buf = Buffer.alloc(0);
      writeStdioMessage(
        {
          jsonrpc: '2.0',
          id: null,
          error: { code: -32600, message: 'Stdio frame exceeded 256 KB buffer limit' },
        },
        lastUseContentLength
      );
      return;
    }
    drainBuffer();
  });
}
