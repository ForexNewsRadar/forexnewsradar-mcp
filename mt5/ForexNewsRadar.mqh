//+------------------------------------------------------------------+
//|                                              ForexNewsRadar.mqh  |
//|                          ForexNewsRadar (https://forexnewsradar.com)
//|   Zero-DLL Pre-Trade VETO Gate & Macro Bias SDK for Custom EAs   |
//|   Version 4.73 - Balanced JSON, Multi-Dot Symbols & NTP Shield   |
//+------------------------------------------------------------------+
//| Copyright 2026, ForexNewsRadar (https://forexnewsradar.com)      |
//| Usage in your Expert Advisor (.mq5):                             |
//|   #include <ForexNewsRadar.mqh>                                  |
//|   input string FNR_ApiKey = ""; // Free for EURUSD; $9/$29 Pro   |
//|   ...                                                            |
//|   if(!FNR_IsPropSafe(_Symbol, FNR_ApiKey)) return;               |
//|   int bias  = FNR_GetBias(_Symbol, FNR_ApiKey);  // +1 / -1 / 0  |
//|   int level = FNR_GetImpulseLevel(_Symbol, FNR_ApiKey); // 0..4  |
//+------------------------------------------------------------------+
#ifndef __FOREX_NEWS_RADAR_MQH__
#define __FOREX_NEWS_RADAR_MQH__

static const string G_FNR_CANONICAL_PAIRS[18] = {
   "EURUSD", "XAUUSD", "GBPUSD", "USDJPY", "XAGUSD", "EURJPY",
   "GBPJPY", "AUDUSD", "USDCAD", "USDCHF", "NZDUSD", "EURAUD",
   "GBPAUD", "CADJPY", "AUDJPY", "NZDJPY", "CHFJPY", "EURCHF"
};

struct FNR_PairCache {
   datetime pollTs;
   datetime pollStartTs;
   datetime authBackoffUntil;
   datetime rateBackoffUntil;
   datetime nextEventAt;
   string   canon;
   bool     valid;
   bool     stale;
   bool     propSafe;
   bool     safeToTrade;
   int      bias;
   int      impulseLevel;
   int      vetoRemSec;
   int      propWaitSec;
   int      nextEventSec;
   double   surpriseZ;
   string   status;
   string   vetoReason;
};

static FNR_PairCache g_fnrCache[19];
static datetime      g_fnrLastUnsupportedLogGmt = 0;
static bool          g_fnrShortKeyWarned        = false;

string FNR_TrimTrailingSlash(const string rawUrl) {
   string s = rawUrl;
   StringTrimLeft(s);
   StringTrimRight(s);
   while(StringLen(s) > 1 && StringSubstr(s, StringLen(s) - 1, 1) == "/") {
      s = StringSubstr(s, 0, StringLen(s) - 1);
   }
   return s;
}

string FNR_MqhCleanApiKey(const string rawKey) {
   string k = rawKey;
   StringReplace(k, "\t", " ");
   StringReplace(k, "\r", "");
   StringReplace(k, "\n", "");
   StringTrimLeft(k);
   StringTrimRight(k);
   int kl = StringLen(k);
   if(kl >= 2) {
      ushort q0 = StringGetCharacter(k, 0);
      ushort q1 = StringGetCharacter(k, kl - 1);
      if((q0 == '"' && q1 == '"') || (q0 == '\'' && q1 == '\'')) {
         k = StringSubstr(k, 1, kl - 2);
         StringTrimLeft(k);
         StringTrimRight(k);
      }
   }
   string up = k;
   StringToUpper(up);
   if(StringFind(up, "AUTHORIZATION:") == 0) {
      k = StringSubstr(k, 14);
      StringTrimLeft(k);
      StringTrimRight(k);
      up = k;
      StringToUpper(up);
   }
   if(StringFind(up, "BEARER ") == 0) {
      k = StringSubstr(k, 7);
      StringTrimLeft(k);
      StringTrimRight(k);
   }
   if(StringLen(k) > 0 && StringLen(k) <= 10 && !g_fnrShortKeyWarned) {
      g_fnrShortKeyWarned = true;
      Print("ForexNewsRadar: API key looks truncated (<=10 chars) - ignoring and using Free EURUSD mode.");
   }
   return k;
}

bool FNR_MqhIsSingleSuffixToken(const string tok) {
   if(tok == "M" || tok == "PRO" || tok == "ECN" || tok == "RAW" || tok == "STD" || tok == "SIM" ||
      tok == "MICRO" || tok == "MINI" || tok == "C" || tok == "I" || tok == "A" || tok == "B" ||
      tok == "E" || tok == "P" || tok == "R" || tok == "S" || tok == "X" || tok == "Z" ||
      tok == "FX" || tok == "SPOT" || tok == "CASH" || tok == "STP" || tok == "DMA" ||
      tok == "ZERO" || tok == "+") {
      return true;
   }
   return false;
}

// Supports single & chained multi-dot broker suffixes (e.g. .pro, m, .ecn.pro, .raw.pro, _ecn.pro, +)
// while strictly rejecting non-monitored quotes/tickers like .EUR, /EUR, .US, .NYSE, EUR, GBP, MAN, T.
bool FNR_MqhIsKnownSuffix(const string rawTail) {
   string t = rawTail;
   StringToUpper(t);
   if(t == "") return true;

   int pos = 0;
   int len = StringLen(t);
   int segCount = 0;
   while(pos < len) {
      if(segCount >= 4) return false;
      ushort ch = StringGetCharacter(t, pos);
      if(ch == '+') {
         pos++;
         segCount++;
         continue;
      }
      bool hasSep = (ch == '.' || ch == '_' || ch == '#' || ch == '-');
      if(segCount > 0 && !hasSep) return false;
      if(hasSep) {
         pos++;
         if(pos >= len) return false;
      }
      int start = pos;
      while(pos < len) {
         ushort c2 = StringGetCharacter(t, pos);
         if(c2 == '.' || c2 == '_' || c2 == '#' || c2 == '-' || c2 == '+') break;
         pos++;
      }
      string tok = StringSubstr(t, start, pos - start);
      if(tok == "" || !FNR_MqhIsSingleSuffixToken(tok)) return false;
      segCount++;
   }
   return (segCount > 0);
}

int FNR_MqhMatchCoreIndex(const string candidate) {
   int len = StringLen(candidate);
   if(len >= 6) {
      string head6 = StringSubstr(candidate, 0, 6);
      string tail6 = StringSubstr(candidate, 6);
      for(int k = 0; k < 18; k++) {
         if(head6 == G_FNR_CANONICAL_PAIRS[k] && FNR_MqhIsKnownSuffix(tail6)) {
            return k;
         }
      }
   }
   if(len >= 8 && StringSubstr(candidate, 0, 8) == "SPOTGOLD" && FNR_MqhIsKnownSuffix(StringSubstr(candidate, 8))) {
      return 1; // XAUUSD
   }
   if(len >= 10 && StringSubstr(candidate, 0, 10) == "SPOTSILVER" && FNR_MqhIsKnownSuffix(StringSubstr(candidate, 10))) {
      return 4; // XAGUSD
   }
   if(len >= 4 && StringSubstr(candidate, 0, 4) == "GOLD" && FNR_MqhIsKnownSuffix(StringSubstr(candidate, 4))) {
      return 1; // XAUUSD
   }
   if(len >= 6 && StringSubstr(candidate, 0, 6) == "SILVER" && FNR_MqhIsKnownSuffix(StringSubstr(candidate, 6))) {
      return 4; // XAGUSD
   }
   if(len >= 3 && StringSubstr(candidate, 0, 3) == "XAU" && FNR_MqhIsKnownSuffix(StringSubstr(candidate, 3))) {
      return 1; // XAUUSD
   }
   if(len >= 3 && StringSubstr(candidate, 0, 3) == "XAG" && FNR_MqhIsKnownSuffix(StringSubstr(candidate, 3))) {
      return 4; // XAGUSD
   }
   return -1;
}

string FNR_MqhCollapseSep(const string up) {
   int len = StringLen(up);
   if(len >= 7) {
      ushort sep = StringGetCharacter(up, 3);
      if(sep == '/' || sep == '-' || sep == '_' || sep == '.') {
         string legs = StringSubstr(up, 0, 3) + StringSubstr(up, 4, 3);
         bool boundaryOk = (len == 7);
         if(!boundaryOk) {
            ushort nextC = StringGetCharacter(up, 7);
            boundaryOk = !(nextC >= 'A' && nextC <= 'Z');
         }
         if(boundaryOk) {
            for(int k = 0; k < 18; k++) {
               if(legs == G_FNR_CANONICAL_PAIRS[k]) {
                  return legs + StringSubstr(up, 7);
               }
            }
         }
      }
   }
   return up;
}

// Strict symbol matcher: supports EURUSD.ecn.pro, XAUUSD.raw.pro, XAU.USD, EUR.USD, MEUR/USD, EURUSDc;
// never matches GOLDEUR, GOLD.EUR, GOLD/EUR, GOLDGBP, GOLD.US, GOLD.NYSE, GOLDMAN, SILVEREUR, EURUSDT, XAUUSDT, EURUSDC, XAUUSDC.
int FNR_FindCanonicalIndex(const string rawSymbol) {
   string trimmed = rawSymbol;
   StringTrimLeft(trimmed);
   StringTrimRight(trimmed);
   int rawLen = StringLen(trimmed);
   if(rawLen < 3 || rawLen > 24) return -1;

   // Case-sensitive *USDC$ crypto stablecoin guard (reject EURUSDC/XAUUSDC while preserving lowercase cent EURUSDc/USDJPY#c)
   string rawAlnumCase = "";
   for(int i = 0; i < rawLen; i++) {
      ushort ch = StringGetCharacter(trimmed, i);
      if((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')) {
         rawAlnumCase += ShortToString(ch);
      }
   }
   int alnumLen = StringLen(rawAlnumCase);
   if(alnumLen >= 4 && StringSubstr(rawAlnumCase, alnumLen - 4, 4) == "USDC") return -1;

   string up = trimmed;
   StringToUpper(up);
   int len = StringLen(up);
   if(len < 3 || len > 24) return -1;

   int direct = FNR_MqhMatchCoreIndex(FNR_MqhCollapseSep(up));
   if(direct >= 0) return direct;

   ushort p0 = StringGetCharacter(up, 0);
   if(p0 == '.' || p0 == '#' || p0 == '_' || p0 == 'M' || p0 == 'I' || p0 == 'C') {
      int prefIdx = FNR_MqhMatchCoreIndex(FNR_MqhCollapseSep(StringSubstr(up, 1)));
      if(prefIdx >= 0) return prefIdx;
   }
   return -1;
}

string FNR_CanonicalSymbol(const string rawSymbol) {
   int idx = FNR_FindCanonicalIndex(rawSymbol);
   return (idx >= 0) ? G_FNR_CANONICAL_PAIRS[idx] : "";
}

bool FNR_MqhIsJsonDelim(const ushort c) {
   return (c == ',' || c == '}' || c == ']' || c == ' ' || c == '\t' || c == '\r' || c == '\n');
}

// String-aware balanced root JSON object verifier (0 fail-open on truncated HTTP 200 payloads)
bool FNR_MqhIsBalancedJsonObject(const string json) {
   int len = StringLen(json);
   int start = 0;
   while(start < len) {
      ushort c = StringGetCharacter(json, start);
      if(c == ' ' || c == '\t' || c == '\r' || c == '\n') start++;
      else break;
   }
   int end = len - 1;
   while(end >= start) {
      ushort c = StringGetCharacter(json, end);
      if(c == ' ' || c == '\t' || c == '\r' || c == '\n') end--;
      else break;
   }
   if(start >= end) return false;
   if(StringGetCharacter(json, start) != '{' || StringGetCharacter(json, end) != '}') return false;

   int braceDepth = 0;
   int bracketDepth = 0;
   bool inStr = false;
   bool esc = false;
   for(int i = start; i <= end; i++) {
      ushort ch = StringGetCharacter(json, i);
      if(inStr) {
         if(esc) esc = false;
         else if(ch == '\\') esc = true;
         else if(ch == '"') inStr = false;
         continue;
      }
      if(ch == '"') {
         inStr = true;
         continue;
      }
      if(ch == '{') braceDepth++;
      else if(ch == '}') {
         braceDepth--;
         if(braceDepth < 0) return false;
         if(braceDepth == 0 && i != end) return false;
      } else if(ch == '[') bracketDepth++;
      else if(ch == ']') {
         bracketDepth--;
         if(bracketDepth < 0) return false;
      }
   }
   return (!inStr && !esc && braceDepth == 0 && bracketDepth == 0);
}

int FNR_MqhJsonValueStart(const string json, const string key) {
   string needle = "\"" + key + "\"";
   int nLen = StringLen(needle);
   int len = StringLen(json);
   int fromPos = 0;
   while(fromPos < len) {
      int pos = StringFind(json, needle, fromPos);
      if(pos < 0) return -1;
      int i = pos + nLen;
      while(i < len) {
         ushort c = StringGetCharacter(json, i);
         if(c == ' ' || c == '\t' || c == '\r' || c == '\n') i++;
         else break;
      }
      if(i < len && StringGetCharacter(json, i) == ':') {
         i++;
         while(i < len) {
            ushort c2 = StringGetCharacter(json, i);
            if(c2 == ' ' || c2 == '\t' || c2 == '\r' || c2 == '\n') i++;
            else break;
         }
         return (i < len) ? i : -1;
      }
      fromPos = pos + nLen;
   }
   return -1;
}

bool FNR_MqhHasCompleteBool(const string json, const string key) {
   int i = FNR_MqhJsonValueStart(json, key);
   if(i < 0) return false;
   int len = StringLen(json);
   if(i + 4 <= len && StringSubstr(json, i, 4) == "true") {
      return (i + 4 < len && FNR_MqhIsJsonDelim(StringGetCharacter(json, i + 4)));
   }
   if(i + 5 <= len && StringSubstr(json, i, 5) == "false") {
      return (i + 5 < len && FNR_MqhIsJsonDelim(StringGetCharacter(json, i + 5)));
   }
   return false;
}

string FNR_MqhJsonString(const string json, const string key) {
   int i = FNR_MqhJsonValueStart(json, key);
   if(i < 0) return "";
   if(StringSubstr(json, i, 4) == "null") return "";
   if(StringGetCharacter(json, i) != '"') return "";
   i++;
   int n = StringLen(json);
   string out = "";
   while(i < n) {
      ushort c = StringGetCharacter(json, i);
      if(c == '\\' && (i + 1) < n) {
         i++;
         out += ShortToString(StringGetCharacter(json, i));
         i++;
         continue;
      }
      if(c == '"') return out;
      out += ShortToString(c);
      i++;
   }
   return ""; // Unterminated string (truncated JSON) -> fail-closed
}

int FNR_MqhJsonInt(const string json, const string key, const int fallback = 0) {
   int i = FNR_MqhJsonValueStart(json, key);
   if(i < 0) return fallback;
   if(StringSubstr(json, i, 4) == "null") return fallback;
   int n = StringLen(json);
   string num = "";
   if(StringGetCharacter(json, i) == '-') {
      num = "-";
      i++;
   }
   int digits = 0;
   while(i < n) {
      ushort c = StringGetCharacter(json, i);
      if(c >= '0' && c <= '9') {
         num += ShortToString(c);
         digits++;
         i++;
      } else {
         break;
      }
   }
   if(digits == 0 || i >= n || !FNR_MqhIsJsonDelim(StringGetCharacter(json, i))) return fallback;
   return (int)StringToInteger(num);
}

bool FNR_MqhJsonBool(const string json, const string key, const bool fallback = false) {
   if(!FNR_MqhHasCompleteBool(json, key)) return fallback;
   int i = FNR_MqhJsonValueStart(json, key);
   if(i < 0) return fallback;
   if(StringSubstr(json, i, 4) == "true")  return true;
   if(StringSubstr(json, i, 5) == "false") return false;
   return fallback;
}

double FNR_MqhJsonDouble(const string json, const string key, const double fallback = 0.0) {
   int i = FNR_MqhJsonValueStart(json, key);
   if(i < 0) return fallback;
   if(StringSubstr(json, i, 4) == "null") return fallback;
   int n = StringLen(json);
   string num = "";
   if(StringGetCharacter(json, i) == '-') {
      num = "-";
      i++;
   }
   int digits = 0;
   bool seenDot = false;
   bool seenExp = false;
   while(i < n) {
      ushort c = StringGetCharacter(json, i);
      if(c >= '0' && c <= '9') {
         num += ShortToString(c);
         digits++;
         i++;
      } else if(c == '.' && !seenDot && !seenExp) {
         seenDot = true;
         num += ".";
         i++;
      } else if((c == 'e' || c == 'E') && !seenExp && digits > 0) {
         seenExp = true;
         num += "e";
         i++;
         if(i < n) {
            ushort sgn = StringGetCharacter(json, i);
            if(sgn == '+' || sgn == '-') {
               num += ShortToString(sgn);
               i++;
            }
         }
      } else {
         break;
      }
   }
   if(digits == 0 || i >= n || !FNR_MqhIsJsonDelim(StringGetCharacter(json, i))) return fallback;
   return StringToDouble(num);
}

bool FNR_MqhIsValidLiveStatus(const string st) {
   return (st == "CLEAR" || st == "BUY" || st == "SELL" || st == "PRE_NEWS" || st == "VETO");
}

// Tolerates minor NTP clock rollbacks (-2s..-15s) while remaining fail-closed beyond 45s stale.
bool FNR_MqhHubFresh(const datetime nowGmt) {
   if(!GlobalVariableCheck("FNR_HEARTBEAT_TS")) return false;
   datetime hb = (datetime)GlobalVariableGet("FNR_HEARTBEAT_TS");
   if(hb <= 0 || nowGmt <= 0) return false;
   if(nowGmt >= hb) return ((nowGmt - hb) <= 45);
   return ((hb - nowGmt) <= 15);
}

// Hub Kill-Switch: if Master Hub is alive and reporting fail-closed (502/429/401/stale),
// honor immediately BEFORE consulting local g_fnrCache[] so stale cache never overrides Hub hold.
bool FNR_MqhHubFailClosed() {
   if(!FNR_MqhHubFresh(TimeGMT())) return false;
   if(!GlobalVariableCheck("FNR_HUB_FAILCLOSED")) return false;
   return (GlobalVariableGet("FNR_HUB_FAILCLOSED") > 0.5);
}

bool FNR_MqhHubUnlocked(const string canon) {
   if(canon == "" || !FNR_MqhHubFresh(TimeGMT()) || FNR_MqhHubFailClosed()) return false;
   string gvUnlock = "FNR_UNLOCKED_" + canon;
   if(!GlobalVariableCheck(gvUnlock)) return false;
   return (GlobalVariableGet(gvUnlock) > 0.5);
}

bool FNR_MqhHubLockedPair(const string canon) {
   if(canon == "" || !FNR_MqhHubFresh(TimeGMT()) || FNR_MqhHubFailClosed()) return false;
   string gvUnlock = "FNR_UNLOCKED_" + canon;
   if(!GlobalVariableCheck(gvUnlock)) return false;
   return (GlobalVariableGet(gvUnlock) < 0.5);
}

bool FNR_MqhLocalWindowHold(const datetime nextEventAt, const datetime nowGmt) {
   if(nextEventAt <= 0 || nowGmt <= 0) return false;
   long delta = (long)(nextEventAt - nowGmt);
   return (delta <= 300 && delta > -300);
}

int FNR_MqhLocalWindowWaitSec(const datetime nextEventAt, const datetime nowGmt) {
   if(!FNR_MqhLocalWindowHold(nextEventAt, nowGmt)) return 0;
   long rem = (long)(nextEventAt - nowGmt) + 300;
   return (int)MathMax(1, rem);
}

int FNR_MqhElapsedSincePoll(const int slot) {
   datetime refTs = (g_fnrCache[slot].pollStartTs > 0) ? g_fnrCache[slot].pollStartTs : g_fnrCache[slot].pollTs;
   if(refTs <= 0) return 0;
   datetime nowGmt = TimeGMT();
   if(nowGmt <= refTs) return 0;
   return (int)(nowGmt - refTs);
}

string FNR_MqhDecodeStatusCode(const int code) {
   if(code == 0) return "CLEAR";
   if(code == 1) return "BUY";
   if(code == 2) return "SELL";
   if(code == 3) return "PRE_NEWS";
   if(code == 4) return "VETO";
   if(code == 5) return "LOCKED";
   if(code == 7) return "AUTH_ERROR";
   return "STALE";
}

string FNR_MqhDecodeVetoCode(const int code) {
   if(code == 1) return "Whipsaw";
   if(code == 2) return "Collision";
   if(code == 3) return "Foreign Noise";
   if(code == 4) return "Toxic Window";
   if(code == 5) return "Pre-News Window";
   if(code == 6) return "Post-Print Stabilization";
   return "";
}

void FNR_MqhSetSharedBackoff(const string gvName, const datetime untilGmt) {
   if(!GlobalVariableCheck(gvName)) GlobalVariableTemp(gvName);
   GlobalVariableSet(gvName, (double)untilGmt);
}

bool FNR_MqhIsSharedBackoffActive(const string gvName, const datetime nowGmt) {
   if(!GlobalVariableCheck(gvName)) return false;
   datetime untilGmt = (datetime)GlobalVariableGet(gvName);
   return (untilGmt > nowGmt && (untilGmt - nowGmt) <= 600);
}

// Unified single-fetch per-pair cache (clamped 5..30s) shared across all FNR_* getters.
int FNR_EnsureFresh(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   string canon = (idx >= 0) ? G_FNR_CANONICAL_PAIRS[idx] : "";
   int slot = (idx >= 0) ? idx : 18;

   datetime nowGmt = TimeGMT();
   // Clamp cacheSeconds to [5..30]s so misconfigured EA inputs cannot create multi-minute blind spots
   int ttl = MathMin(30, MathMax(5, cacheSeconds));

   // Shared cross-chart 401/403 & 429 VPS ban protection across all EAs on the same MT5 terminal
   if(FNR_MqhIsSharedBackoffActive("FNR_MQH_AUTH_BACKOFF_UNTIL", nowGmt) ||
      (g_fnrCache[slot].authBackoffUntil > 0 && nowGmt < g_fnrCache[slot].authBackoffUntil &&
       (g_fnrCache[slot].authBackoffUntil - nowGmt) <= 600 && g_fnrCache[slot].canon == canon)) {
      g_fnrCache[slot].valid = false;
      g_fnrCache[slot].stale = true;
      g_fnrCache[slot].propSafe = false;
      g_fnrCache[slot].safeToTrade = false;
      g_fnrCache[slot].status = "AUTH_ERROR";
      return slot;
   }
   if(FNR_MqhIsSharedBackoffActive("FNR_MQH_RATE_BACKOFF_UNTIL", nowGmt) ||
      (g_fnrCache[slot].rateBackoffUntil > 0 && nowGmt < g_fnrCache[slot].rateBackoffUntil &&
       (g_fnrCache[slot].rateBackoffUntil - nowGmt) <= 600 && g_fnrCache[slot].canon == canon)) {
      g_fnrCache[slot].valid = false;
      g_fnrCache[slot].stale = true;
      g_fnrCache[slot].propSafe = false;
      g_fnrCache[slot].safeToTrade = false;
      g_fnrCache[slot].status = "STALE";
      return slot;
   }

   if(g_fnrCache[slot].pollTs > 0 &&
      g_fnrCache[slot].canon == canon &&
      canon != "" &&
      ((nowGmt >= g_fnrCache[slot].pollTs && (nowGmt - g_fnrCache[slot].pollTs) < ttl) ||
       (g_fnrCache[slot].pollTs > nowGmt && (g_fnrCache[slot].pollTs - nowGmt) <= 15))) {
      return slot;
   }

   // Reset slot fail-closed before evaluating symbol / response
   g_fnrCache[slot].pollTs       = nowGmt;
   g_fnrCache[slot].pollStartTs  = nowGmt;
   g_fnrCache[slot].canon        = canon;
   g_fnrCache[slot].valid        = false;
   g_fnrCache[slot].stale        = true;
   g_fnrCache[slot].propSafe     = false;
   g_fnrCache[slot].safeToTrade  = false;
   g_fnrCache[slot].bias         = 0;
   g_fnrCache[slot].impulseLevel = 0;
   g_fnrCache[slot].vetoRemSec   = 0;
   g_fnrCache[slot].propWaitSec  = 0;
   g_fnrCache[slot].nextEventSec = -1;
   g_fnrCache[slot].nextEventAt  = 0;
   g_fnrCache[slot].surpriseZ    = 0.0;
   g_fnrCache[slot].status       = "ERROR";
   g_fnrCache[slot].vetoReason   = "";

   if(idx < 0) {
      if(g_fnrLastUnsupportedLogGmt == 0 || nowGmt < g_fnrLastUnsupportedLogGmt || (nowGmt - g_fnrLastUnsupportedLogGmt) >= 300) {
         g_fnrLastUnsupportedLogGmt = nowGmt;
         Print("ForexNewsRadar: Unsupported symbol '", brokerSymbol, "' (not in 18 monitored FX & Metals pairs) - fail-closed (log throttled 5m).");
      }
      g_fnrCache[slot].status = "UNSUPPORTED";
      return slot;
   }

   string cleanBase = FNR_TrimTrailingSlash(baseUrl);
   string url = cleanBase + "/api/v1/pairs/" + canon + "?compact=1";
   string headers = "Accept: application/json\r\n";
   string cleanKey = FNR_MqhCleanApiKey(apiKey);
   if(StringLen(cleanKey) > 10) {
      headers += "Authorization: Bearer " + cleanKey + "\r\n";
   }

   char post[], result[];
   string resHeaders = "";
   datetime pollStartGmt = TimeGMT();
   g_fnrCache[slot].pollStartTs = pollStartGmt;
   ResetLastError();
   int code = WebRequest("GET", url, headers, 5000, post, result, resHeaders);
   int lastErr = GetLastError();
   g_fnrCache[slot].pollTs = TimeGMT();

   if(code == 402) {
      Print("ForexNewsRadar: ", canon, " is locked (HTTP 402). 7-day free trial (18 pairs, no card): ", cleanBase, "/trial | or unlock at ", cleanBase, "/?unlock=ALL");
      g_fnrCache[slot].status = "LOCKED";
      return slot;
   }
   if(code == 401) {
      datetime backoffUntil = g_fnrCache[slot].pollTs + 300;
      g_fnrCache[slot].authBackoffUntil = backoffUntil;
      FNR_MqhSetSharedBackoff("FNR_MQH_AUTH_BACKOFF_UNTIL", backoffUntil);
      Print("ForexNewsRadar: API key invalid or expired (HTTP 401). Backing off 300s to protect VPS IP. Renew or unlock at ", cleanBase, "/?unlock=ALL (or clear apiKey for free EURUSD).");
      g_fnrCache[slot].status = "AUTH_ERROR";
      return slot;
   }
   if(code == 403) {
      datetime backoffUntil403 = g_fnrCache[slot].pollTs + 300;
      g_fnrCache[slot].authBackoffUntil = backoffUntil403;
      FNR_MqhSetSharedBackoff("FNR_MQH_AUTH_BACKOFF_UNTIL", backoffUntil403);
      Print("ForexNewsRadar: Access forbidden (HTTP 403) for ", canon, ". Backing off 300s.");
      g_fnrCache[slot].status = "AUTH_ERROR";
      return slot;
   }
   if(code == -1) {
      Print("ForexNewsRadar: WebRequest error ", lastErr, " on ", canon, ". Allow ", cleanBase, " in Tools -> Options -> Expert Advisors -> Allow WebRequest.");
      return slot;
   }
   if(code == 429) {
      datetime backoffUntil429 = g_fnrCache[slot].pollTs + 60;
      g_fnrCache[slot].rateBackoffUntil = backoffUntil429;
      FNR_MqhSetSharedBackoff("FNR_MQH_RATE_BACKOFF_UNTIL", backoffUntil429);
      Print("ForexNewsRadar: Rate limit reached (HTTP 429) on ", canon, ". Backing off 60s; run PropShield.mq5 Master Hub.");
      return slot;
   }
   if(code == 404) {
      Print("ForexNewsRadar: Unknown pair (HTTP 404) for ", canon, ".");
      g_fnrCache[slot].status = "UNSUPPORTED";
      return slot;
   }
   if(code != 200) {
      Print("ForexNewsRadar: Unexpected HTTP ", code, " for ", canon, " - fail-closed.");
      return slot; // Fail-closed on network timeout or server error
   }

   g_fnrCache[slot].authBackoffUntil = 0;
   g_fnrCache[slot].rateBackoffUntil = 0;

   string json = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   // Strict balanced JSON & mandatory field guard (0 fail-open on truncated HTTP 200)
   if(!FNR_MqhIsBalancedJsonObject(json) ||
      !FNR_MqhHasCompleteBool(json, "ok") || !FNR_MqhJsonBool(json, "ok", false) ||
      !FNR_MqhHasCompleteBool(json, "stale") ||
      !FNR_MqhHasCompleteBool(json, "prop_safe_to_trade")) {
      g_fnrCache[slot].status = "STALE";
      return slot;
   }

   bool isStale = FNR_MqhJsonBool(json, "stale", true);
   if(isStale) {
      g_fnrCache[slot].valid  = true;
      g_fnrCache[slot].stale  = true;
      g_fnrCache[slot].status = "STALE";
      return slot;
   }

   string st = FNR_MqhJsonString(json, "status");
   if(!FNR_MqhIsValidLiveStatus(st)) {
      g_fnrCache[slot].status = "STALE";
      return slot;
   }

   string dirBias = FNR_MqhJsonString(json, "direction_bias");
   bool propSafe  = FNR_MqhJsonBool(json, "prop_safe_to_trade", false);
   bool safeTrade = FNR_MqhJsonBool(json, "safe_to_trade", false);
   int impLvl     = FNR_MqhJsonInt(json, "impulse_level", 0);
   if(impLvl < 0) impLvl = 0;
   if(impLvl > 4) impLvl = 4;
   int vRem  = MathMax(0, FNR_MqhJsonInt(json, "veto_remaining_sec", 0));
   int pWait = MathMax(0, FNR_MqhJsonInt(json, "prop_wait_sec", 0));
   int nEv   = FNR_MqhJsonInt(json, "next_event_sec", -1);
   double sz = FNR_MqhJsonDouble(json, "surprise_z", 0.0);
   string vReason = FNR_MqhJsonString(json, "veto_reason");
   if(vReason == "none" || vReason == "None" || vReason == "null") vReason = "";

   int biasVal = 0;
   if(st != "VETO" && st != "PRE_NEWS") {
      if(dirBias == "BUY" || st == "BUY")        biasVal = 1;
      else if(dirBias == "SELL" || st == "SELL") biasVal = -1;
   }

   g_fnrCache[slot].valid        = true;
   g_fnrCache[slot].stale        = false;
   g_fnrCache[slot].status       = st;
   g_fnrCache[slot].propSafe     = propSafe;
   g_fnrCache[slot].safeToTrade  = safeTrade;
   g_fnrCache[slot].bias         = biasVal;
   g_fnrCache[slot].impulseLevel = impLvl;
   g_fnrCache[slot].vetoRemSec   = vRem;
   g_fnrCache[slot].propWaitSec  = pWait;
   g_fnrCache[slot].nextEventSec = nEv;
   g_fnrCache[slot].nextEventAt  = (nEv > 0) ? (pollStartGmt + nEv) : 0;
   g_fnrCache[slot].surpriseZ    = sz;
   g_fnrCache[slot].vetoReason   = vReason;
   return slot;
}

// Fast Multi-Pair Hybrid Gate:
// 1. Returns true automatically inside Strategy Tester (MQL_TESTER) so backtests never fail.
// 2. Honors Hub kill-switch (FNR_HUB_FAILCLOSED) BEFORE any local cache fallback.
// 3. Reads PropShield.mq5 Master Hub RAM GlobalVariables (~0.001ms) + enforces local T-5m next_event_at guard.
// 4. Never spams HTTP 402 when Hub is alive and explicitly reports FNR_UNLOCKED_<sym> == 0.0.
// 5. Otherwise polls GET /api/v1/pairs/<CANONICAL>?compact=1 with a 5..30s per-pair cache.
bool FNR_IsPropSafe(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return true;
   if(FNR_MqhHubFailClosed()) return false;

   datetime nowGmt = TimeGMT();
   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   if(idx >= 0) {
      string canon = G_FNR_CANONICAL_PAIRS[idx];
      if(FNR_MqhHubLockedPair(canon)) return false;
      if(FNR_MqhHubUnlocked(canon) && GlobalVariableCheck("FNR_PROP_SAFE_" + canon)) {
         if(GlobalVariableCheck("FNR_NEXT_EVENT_AT_" + canon)) {
            datetime hubNextAt = (datetime)GlobalVariableGet("FNR_NEXT_EVENT_AT_" + canon);
            if(FNR_MqhLocalWindowHold(hubNextAt, nowGmt)) return false;
         }
         return (GlobalVariableGet("FNR_PROP_SAFE_" + canon) > 0.5);
      }
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   if(!g_fnrCache[slot].valid || g_fnrCache[slot].stale || !g_fnrCache[slot].propSafe) return false;
   if(FNR_MqhLocalWindowHold(g_fnrCache[slot].nextEventAt, TimeGMT())) return false;
   return true;
}

// Raw liquidity safety (ignores prop-firm post-release blackout window; fail-closed on VETO/PRE_NEWS/stale/error/Hub kill-switch).
bool FNR_IsSafeToTrade(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return true;
   if(FNR_MqhHubFailClosed()) return false;

   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   if(idx >= 0) {
      string canon = G_FNR_CANONICAL_PAIRS[idx];
      if(FNR_MqhHubLockedPair(canon)) return false;
      if(FNR_MqhHubUnlocked(canon) && GlobalVariableCheck("FNR_SAFE_" + canon)) {
         return (GlobalVariableGet("FNR_SAFE_" + canon) > 0.5);
      }
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   return (g_fnrCache[slot].valid && !g_fnrCache[slot].stale && g_fnrCache[slot].safeToTrade);
}

// Quantitative directional macro bias: +1 (BUY), -1 (SELL), 0 (NEUTRAL / VETO / PRE_NEWS / stale / error / tester).
int FNR_GetBias(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return 0;
   if(FNR_MqhHubFailClosed()) return 0;

   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   if(idx >= 0) {
      string canon = G_FNR_CANONICAL_PAIRS[idx];
      if(FNR_MqhHubLockedPair(canon)) return 0;
      if(FNR_MqhHubUnlocked(canon) && GlobalVariableCheck("FNR_BIAS_" + canon)) {
         double gv = GlobalVariableGet("FNR_BIAS_" + canon);
         if(gv > 0.5)  return 1;
         if(gv < -0.5) return -1;
         return 0;
      }
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   return (g_fnrCache[slot].valid && !g_fnrCache[slot].stale) ? g_fnrCache[slot].bias : 0;
}

// Quant impulse intensity tier: 0 (none) .. 4 (extreme). Returns 0 on stale/error/tester.
int FNR_GetImpulseLevel(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return 0;
   if(FNR_MqhHubFailClosed()) return 0;

   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   if(idx >= 0) {
      string canon = G_FNR_CANONICAL_PAIRS[idx];
      if(FNR_MqhHubLockedPair(canon)) return 0;
      if(FNR_MqhHubUnlocked(canon) && GlobalVariableCheck("FNR_IMPULSE_" + canon)) {
         int v = (int)GlobalVariableGet("FNR_IMPULSE_" + canon);
         return MathMax(0, MathMin(4, v));
      }
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   return (g_fnrCache[slot].valid && !g_fnrCache[slot].stale) ? g_fnrCache[slot].impulseLevel : 0;
}

// Live pair state: Hub-first RAM lookup (propagating AUTH_ERROR & local T-5m PRE_NEWS); otherwise single-pair cache.
string FNR_GetStatus(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return "CLEAR";

   datetime nowGmt = TimeGMT();
   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   if(idx >= 0) {
      string canon = G_FNR_CANONICAL_PAIRS[idx];
      if(FNR_MqhHubFresh(nowGmt)) {
         // Read explicit Hub status code BEFORE generic STALE so AUTH_ERROR reaches user EAs cleanly
         if(GlobalVariableCheck("FNR_STATUS_CODE_" + canon)) {
            int stCode = (int)GlobalVariableGet("FNR_STATUS_CODE_" + canon);
            if(stCode == 7) return "AUTH_ERROR";
            if(FNR_MqhHubFailClosed()) return "STALE";
            if(FNR_MqhHubLockedPair(canon)) return "LOCKED";
            if(GlobalVariableCheck("FNR_NEXT_EVENT_AT_" + canon)) {
               datetime hubNextAt = (datetime)GlobalVariableGet("FNR_NEXT_EVENT_AT_" + canon);
               if(FNR_MqhLocalWindowHold(hubNextAt, nowGmt) && stCode != 4) {
                  return (hubNextAt > nowGmt) ? "PRE_NEWS" : "VETO";
               }
            }
            return FNR_MqhDecodeStatusCode(stCode);
         }
         if(FNR_MqhHubFailClosed()) return "STALE";
         if(FNR_MqhHubLockedPair(canon)) return "LOCKED";
      }
   } else if(FNR_MqhHubFailClosed()) {
      return "STALE";
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   if(g_fnrCache[slot].valid && !g_fnrCache[slot].stale &&
      FNR_MqhLocalWindowHold(g_fnrCache[slot].nextEventAt, nowGmt) &&
      g_fnrCache[slot].status != "VETO") {
      return (g_fnrCache[slot].nextEventAt > nowGmt) ? "PRE_NEWS" : "VETO";
   }
   return g_fnrCache[slot].status;
}

// Active VETO shield reason (Hub-first RAM lookup when unlocked), or "" if none/stale/tester.
string FNR_GetVetoReason(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return "";
   if(FNR_MqhHubFailClosed()) return "";

   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   if(idx >= 0) {
      string canon = G_FNR_CANONICAL_PAIRS[idx];
      if(FNR_MqhHubLockedPair(canon)) return "";
      if(FNR_MqhHubUnlocked(canon) && GlobalVariableCheck("FNR_VETO_CODE_" + canon)) {
         return FNR_MqhDecodeVetoCode((int)GlobalVariableGet("FNR_VETO_CODE_" + canon));
      }
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   return (g_fnrCache[slot].valid && !g_fnrCache[slot].stale) ? g_fnrCache[slot].vetoReason : "";
}

// Remaining seconds on active PRE_NEWS or post-release VETO countdown (0 if none/stale/tester).
int FNR_GetVetoRemainingSec(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return 0;
   if(FNR_MqhHubFailClosed()) return 0;

   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   if(idx >= 0) {
      string canon = G_FNR_CANONICAL_PAIRS[idx];
      if(FNR_MqhHubLockedPair(canon)) return 0;
      if(FNR_MqhHubUnlocked(canon) && GlobalVariableCheck("FNR_VETO_REM_" + canon)) {
         return (int)MathMax(0.0, GlobalVariableGet("FNR_VETO_REM_" + canon));
      }
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   if(!g_fnrCache[slot].valid || g_fnrCache[slot].stale) return 0;
   return MathMax(0, g_fnrCache[slot].vetoRemSec - FNR_MqhElapsedSincePoll(slot));
}

// Total prop-firm restricted window wait in seconds (reads Hub RAM fast-path + local T-5m guard).
int FNR_GetPropWaitSec(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return 0;
   if(FNR_MqhHubFailClosed()) return 0;

   datetime nowGmt = TimeGMT();
   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   if(idx >= 0) {
      string canon = G_FNR_CANONICAL_PAIRS[idx];
      if(FNR_MqhHubLockedPair(canon)) return 0;
      if(FNR_MqhHubUnlocked(canon) && GlobalVariableCheck("FNR_WAIT_SEC_" + canon)) {
         int hubWait = (int)MathMax(0.0, GlobalVariableGet("FNR_WAIT_SEC_" + canon));
         int localWait = 0;
         if(GlobalVariableCheck("FNR_NEXT_EVENT_AT_" + canon)) {
            datetime hubNextAt = (datetime)GlobalVariableGet("FNR_NEXT_EVENT_AT_" + canon);
            localWait = FNR_MqhLocalWindowWaitSec(hubNextAt, nowGmt);
         }
         return MathMax(hubWait, localWait);
      }
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   if(!g_fnrCache[slot].valid || g_fnrCache[slot].stale) return 0;
   int decWait = MathMax(0, g_fnrCache[slot].propWaitSec - FNR_MqhElapsedSincePoll(slot));
   int localWaitCache = FNR_MqhLocalWindowWaitSec(g_fnrCache[slot].nextEventAt, nowGmt);
   return MathMax(decWait, localWaitCache);
}

// Seconds until the next scheduled Tier-1 catalyst affecting this pair (-1 if none/stale/error/tester).
int FNR_GetNextEventSec(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return -1;
   if(FNR_MqhHubFailClosed()) return -1;

   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   if(idx >= 0) {
      string canon = G_FNR_CANONICAL_PAIRS[idx];
      if(FNR_MqhHubLockedPair(canon)) return -1;
      if(FNR_MqhHubUnlocked(canon) && GlobalVariableCheck("FNR_NEXT_EVENT_SEC_" + canon)) {
         return (int)GlobalVariableGet("FNR_NEXT_EVENT_SEC_" + canon);
      }
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   if(!g_fnrCache[slot].valid || g_fnrCache[slot].stale) return -1;
   if(g_fnrCache[slot].nextEventSec < 0) return -1;
   return MathMax(0, g_fnrCache[slot].nextEventSec - FNR_MqhElapsedSincePoll(slot));
}

// Latest diagnostic first-print surprise z-score (+/-5.0 sigma; 0.0 if none/null/stale/tester).
// Never pollutes local g_fnrCache[] or performs redundant HTTP polls when PropShield Master Hub is alive.
double FNR_GetSurpriseZ(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return 0.0;
   if(FNR_MqhHubFailClosed()) return 0.0;

   datetime nowGmt = TimeGMT();
   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   if(idx >= 0) {
      string canon = G_FNR_CANONICAL_PAIRS[idx];
      if(FNR_MqhHubFresh(nowGmt)) {
         if(FNR_MqhHubUnlocked(canon) && GlobalVariableCheck("FNR_SURPRISE_Z_" + canon)) {
            return GlobalVariableGet("FNR_SURPRISE_Z_" + canon);
         }
         return 0.0;
      }
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   return (g_fnrCache[slot].valid && !g_fnrCache[slot].stale) ? g_fnrCache[slot].surpriseZ : 0.0;
}

#endif // __FOREX_NEWS_RADAR_MQH__
