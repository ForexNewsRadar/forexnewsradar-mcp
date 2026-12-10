//+------------------------------------------------------------------+
//|                                              ForexNewsRadar.mqh  |
//|                          ForexNewsRadar (https://forexnewsradar.com)
//|   Zero-DLL Pre-Trade VETO Gate & Macro Bias SDK for Custom EAs   |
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
   string   canon;
   bool     valid;
   bool     stale;
   bool     propSafe;
   bool     safeToTrade;
   int      bias;
   int      impulseLevel;
   int      vetoRemSec;
   int      propWaitSec;
   string   status;
   string   vetoReason;
};

static FNR_PairCache g_fnrCache[19];

string FNR_TrimTrailingSlash(const string rawUrl) {
   string s = rawUrl;
   StringTrimLeft(s);
   StringTrimRight(s);
   while(StringLen(s) > 1 && StringSubstr(s, StringLen(s) - 1, 1) == "/") {
      s = StringSubstr(s, 0, StringLen(s) - 1);
   }
   return s;
}

int FNR_FindCanonicalIndex(const string rawSymbol) {
   string up = rawSymbol;
   StringToUpper(up);
   if(StringFind(up, "GOLD") >= 0)   return 1; // XAUUSD
   if(StringFind(up, "SILVER") >= 0) return 4; // XAGUSD

   string alpha = "";
   int n = StringLen(up);
   for(int i = 0; i < n; i++) {
      ushort c = StringGetCharacter(up, i);
      if(c >= 'A' && c <= 'Z') alpha += ShortToString(c);
   }
   for(int k = 0; k < 18; k++) {
      if(StringFind(alpha, G_FNR_CANONICAL_PAIRS[k]) >= 0) return k;
   }
   return -1;
}

string FNR_CanonicalSymbol(const string rawSymbol) {
   int idx = FNR_FindCanonicalIndex(rawSymbol);
   if(idx >= 0) return G_FNR_CANONICAL_PAIRS[idx];

   string up = rawSymbol;
   StringToUpper(up);
   string clean = "";
   int n = StringLen(up);
   for(int i = 0; i < n; i++) {
      ushort c = StringGetCharacter(up, i);
      if(c >= 'A' && c <= 'Z') {
         clean += ShortToString(c);
         if(StringLen(clean) == 6) break;
      }
   }
   return (StringLen(clean) == 6) ? clean : "EURUSD";
}

int FNR_MqhJsonValueStart(const string json, const string key) {
   string needle = "\"" + key + "\":";
   int pos = StringFind(json, needle);
   if(pos < 0) return -1;
   int i = pos + StringLen(needle);
   int n = StringLen(json);
   while(i < n) {
      ushort c = StringGetCharacter(json, i);
      if(c == ' ' || c == '\t' || c == '\r' || c == '\n') i++;
      else break;
   }
   return (i < n) ? i : -1;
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
      if(c == '"') break;
      out += ShortToString(c);
      i++;
   }
   return out;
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
   if(digits == 0) return fallback;
   return (int)StringToInteger(num);
}

bool FNR_MqhJsonBool(const string json, const string key, const bool fallback = false) {
   int i = FNR_MqhJsonValueStart(json, key);
   if(i < 0) return fallback;
   if(StringSubstr(json, i, 4) == "true")  return true;
   if(StringSubstr(json, i, 5) == "false") return false;
   return fallback;
}

bool FNR_MqhHubFresh(const datetime nowGmt) {
   if(!GlobalVariableCheck("FNR_HEARTBEAT_TS")) return false;
   datetime hb = (datetime)GlobalVariableGet("FNR_HEARTBEAT_TS");
   return (nowGmt >= hb && (nowGmt - hb) <= 45);
}

// Unified single-fetch per-pair 15s cache shared across all FNR_* getters (zero extra HTTP calls).
int FNR_EnsureFresh(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   string canon = (idx >= 0) ? G_FNR_CANONICAL_PAIRS[idx] : FNR_CanonicalSymbol(brokerSymbol);
   int slot = (idx >= 0) ? idx : 18;

   datetime nowGmt = TimeGMT();
   int ttl = MathMax(5, cacheSeconds);
   if(g_fnrCache[slot].pollTs > 0 &&
      g_fnrCache[slot].canon == canon &&
      nowGmt >= g_fnrCache[slot].pollTs &&
      (nowGmt - g_fnrCache[slot].pollTs) < ttl) {
      return slot;
   }

   string cleanBase = FNR_TrimTrailingSlash(baseUrl);
   string url = cleanBase + "/api/v1/pairs/" + canon + "?compact=1";
   string headers = "Accept: application/json\r\n";
   string cleanKey = apiKey;
   StringTrimLeft(cleanKey);
   StringTrimRight(cleanKey);
   if(StringLen(cleanKey) > 10) {
      headers += "Authorization: Bearer " + cleanKey + "\r\n";
   }

   char post[], result[];
   string resHeaders = "";
   int code = WebRequest("GET", url, headers, 5000, post, result, resHeaders);

   // Reset slot fail-closed before evaluating response
   g_fnrCache[slot].pollTs       = TimeGMT();
   g_fnrCache[slot].canon        = canon;
   g_fnrCache[slot].valid        = false;
   g_fnrCache[slot].stale        = true;
   g_fnrCache[slot].propSafe     = false;
   g_fnrCache[slot].safeToTrade  = false;
   g_fnrCache[slot].bias         = 0;
   g_fnrCache[slot].impulseLevel = 0;
   g_fnrCache[slot].vetoRemSec   = 0;
   g_fnrCache[slot].propWaitSec  = 0;
   g_fnrCache[slot].status       = "ERROR";
   g_fnrCache[slot].vetoReason   = "";

   if(code == 402) {
      Print("ForexNewsRadar: ", canon, " is locked (HTTP 402). Unlock all 18 pairs at ", cleanBase, "/?unlock=ALL");
      g_fnrCache[slot].status = "LOCKED";
      return slot;
   }
   if(code != 200) {
      return slot; // Fail-closed on network timeout or WebRequest whitelist error
   }

   string json = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   bool isStale = FNR_MqhJsonBool(json, "stale", true);

   g_fnrCache[slot].valid = true;
   g_fnrCache[slot].stale = isStale;
   if(isStale) {
      g_fnrCache[slot].status = "STALE";
      return slot;
   }

   string st = FNR_MqhJsonString(json, "status");
   if(st == "") st = "CLEAR";
   string dirBias = FNR_MqhJsonString(json, "direction_bias");
   bool propSafe  = FNR_MqhJsonBool(json, "prop_safe_to_trade", false);
   bool safeTrade = FNR_MqhJsonBool(json, "safe_to_trade", false);
   int impLvl     = FNR_MqhJsonInt(json, "impulse_level", 0);
   if(impLvl < 0) impLvl = 0;
   if(impLvl > 4) impLvl = 4;
   int vRem  = MathMax(0, FNR_MqhJsonInt(json, "veto_remaining_sec", 0));
   int pWait = MathMax(0, FNR_MqhJsonInt(json, "prop_wait_sec", 0));
   string vReason = FNR_MqhJsonString(json, "veto_reason");
   if(vReason == "none" || vReason == "None" || vReason == "null") vReason = "";

   int biasVal = 0;
   if(st != "VETO" && st != "PRE_NEWS") {
      if(dirBias == "BUY" || st == "BUY")        biasVal = 1;
      else if(dirBias == "SELL" || st == "SELL") biasVal = -1;
   }

   g_fnrCache[slot].status       = st;
   g_fnrCache[slot].propSafe     = propSafe;
   g_fnrCache[slot].safeToTrade  = safeTrade;
   g_fnrCache[slot].bias         = biasVal;
   g_fnrCache[slot].impulseLevel = impLvl;
   g_fnrCache[slot].vetoRemSec   = vRem;
   g_fnrCache[slot].propWaitSec  = pWait;
   g_fnrCache[slot].vetoReason   = vReason;
   return slot;
}

// Fast Multi-Pair Hybrid Gate:
// 1. Returns true automatically inside Strategy Tester (MQL_TESTER) so backtests never fail.
// 2. If ForexNewsRadar_PropShield.mq5 Master Hub EA is running on any chart (fresh <= 45s),
//    reads GlobalVariable in ~0.001ms RAM with zero HTTP latency.
// 3. Otherwise polls GET /api/v1/pairs/<CANONICAL>?compact=1 with a per-pair 18-slot 15s cache
//    shared across all FNR_* getters.
bool FNR_IsPropSafe(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return true;

   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   string canon = (idx >= 0) ? G_FNR_CANONICAL_PAIRS[idx] : FNR_CanonicalSymbol(brokerSymbol);
   if(FNR_MqhHubFresh(TimeGMT()) && GlobalVariableCheck("FNR_PROP_SAFE_" + canon)) {
      return (GlobalVariableGet("FNR_PROP_SAFE_" + canon) > 0.5);
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   return (g_fnrCache[slot].valid && !g_fnrCache[slot].stale && g_fnrCache[slot].propSafe);
}

// Raw liquidity safety (ignores prop-firm post-release blackout window; fail-closed on VETO/PRE_NEWS/stale/error).
bool FNR_IsSafeToTrade(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return true;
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

   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   string canon = (idx >= 0) ? G_FNR_CANONICAL_PAIRS[idx] : FNR_CanonicalSymbol(brokerSymbol);
   if(FNR_MqhHubFresh(TimeGMT()) && GlobalVariableCheck("FNR_BIAS_" + canon)) {
      double gv = GlobalVariableGet("FNR_BIAS_" + canon);
      if(gv > 0.5)  return 1;
      if(gv < -0.5) return -1;
      return 0;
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
   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   return (g_fnrCache[slot].valid && !g_fnrCache[slot].stale) ? g_fnrCache[slot].impulseLevel : 0;
}

// Live pair state: CLEAR | PRE_NEWS | BUY | SELL | VETO | LOCKED | STALE | ERROR.
string FNR_GetStatus(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return "CLEAR";
   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   return g_fnrCache[slot].status;
}

// Active VETO shield reason (Whipsaw / Collision / Foreign Noise / Toxic Window), or "" if none/stale/tester.
string FNR_GetVetoReason(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return "";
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
   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   return (g_fnrCache[slot].valid && !g_fnrCache[slot].stale) ? g_fnrCache[slot].vetoRemSec : 0;
}

// Total prop-firm restricted window wait in seconds (reads Hub RAM fast-path when available).
int FNR_GetPropWaitSec(
   const string brokerSymbol,
   const string apiKey = "",
   const string baseUrl = "https://forexnewsradar.com",
   const int    cacheSeconds = 15
) {
   if(MQLInfoInteger(MQL_TESTER)) return 0;

   int idx = FNR_FindCanonicalIndex(brokerSymbol);
   string canon = (idx >= 0) ? G_FNR_CANONICAL_PAIRS[idx] : FNR_CanonicalSymbol(brokerSymbol);
   if(FNR_MqhHubFresh(TimeGMT()) && GlobalVariableCheck("FNR_WAIT_SEC_" + canon)) {
      return (int)MathMax(0.0, GlobalVariableGet("FNR_WAIT_SEC_" + canon));
   }

   int slot = FNR_EnsureFresh(brokerSymbol, apiKey, baseUrl, cacheSeconds);
   return (g_fnrCache[slot].valid && !g_fnrCache[slot].stale) ? g_fnrCache[slot].propWaitSec : 0;
}

#endif // __FOREX_NEWS_RADAR_MQH__
