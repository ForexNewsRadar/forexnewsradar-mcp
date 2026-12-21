//+------------------------------------------------------------------+
//|                                   ForexNewsRadar_PropShield.mq5  |
//|                          ForexNewsRadar (https://forexnewsradar.com)
//|      Zero-DLL Multi-Chart Prop-Firm News Shield & Master Hub EA  |
//+------------------------------------------------------------------+
#property copyright   "ForexNewsRadar (forexnewsradar.com)"
#property link        "https://forexnewsradar.com"
#property version     "4.73"
#property description "Zero-DLL Master Hub EA: polls GET /api/v1/pairs?compact=1 once every 15s (4 req/min)."
#property description "Works alongside compiled .ex5 EAs & manual charts: draws non-destructive HUD badges"
#property description "across all open charts, writes RAM GlobalVariables, and sends MT5 mobile alerts."
#property description "EURUSD is 100% FREE forever. Paste FNR_ApiKey to unlock all 18 FX & Metals pairs."

#include <Trade\Trade.mqh>

input group "=== 1. ForexNewsRadar Connection ==="
input string InpApiKey               = "";                           // FNR_API_KEY (blank = Free EURUSD mode)
input string InpBaseUrl              = "https://forexnewsradar.com"; // API Base URL (Whitelist in Tools -> Options -> EAs)
input int    InpPollSeconds          = 15;                           // Sync Interval Seconds (15s = 4 req/min)

input group "=== 2. Cross-Chart HUD & Prop Alerts ==="
input bool   InpDrawCrossChartHud    = true;                         // Draw non-destructive HUD on all open charts
input bool   InpSendMobilePush       = true;                         // Send MT5 Mobile Push on PRE_NEWS / VETO
input bool   InpPopupAlert           = false;                        // Show Desktop Alert() popup on VETO
input bool   InpDeletePendingOnVeto  = false;                        // Optional: Delete pending orders during PRE_NEWS / VETO
input long   InpTargetMagicFilter    = -1;                           // Magic Number filter for pending delete (-1 = all)
input int    InpMaxDeletesPerMin     = 8;                            // Anti-spam cap per pair/min (broker hyperactivity guard)

static const string G_CANONICAL_PAIRS[18] = {
   "EURUSD", "XAUUSD", "GBPUSD", "USDJPY", "XAGUSD", "EURJPY",
   "GBPJPY", "AUDUSD", "USDCAD", "USDCHF", "NZDUSD", "EURAUD",
   "GBPAUD", "CADJPY", "AUDJPY", "NZDJPY", "CHFJPY", "EURCHF"
};

struct PairShieldState {
   string   symbol;
   bool     unlocked;
   bool     stale;
   bool     propSafe;
   bool     safeToTrade;
   string   status;
   string   vetoReason;
   int      impulseLevel;
   int      vetoRemSec;
   int      propWaitSec;
   int      nextEventSec;
   datetime nextEventAt;
   datetime propHoldUntil;
   double   surpriseZ;
};

PairShieldState g_states[18];
string          g_prevStatus[18];
datetime        g_delWindowGmt[18];
int             g_delCountInMin[18];
bool            g_delCapWarned[18];
bool            g_hasSyncedOnce  = false;
bool            g_hubFailClosed  = true;
bool            g_isHubOwner     = false;
bool            g_fastInitArmed  = false;
bool            g_authRejected   = false;
bool            g_shortKeyWarned = false;
datetime        g_authBackoffGmt = 0;
datetime        g_rateBackoffGmt = 0;
datetime        g_lastPollStart  = 0;
datetime        g_nextPollGmt    = 0;
int             g_pollSec        = 15;
int             g_lastHttpCode   = 0;
int             g_lastWebErr     = 0;
datetime        g_lastOkSyncGmt  = 0;

bool FNR_IsSingleSuffixToken(const string tok) {
   if(tok == "M" || tok == "PRO" || tok == "ECN" || tok == "RAW" || tok == "STD" || tok == "SIM" ||
      tok == "MICRO" || tok == "MINI" || tok == "C" || tok == "I" || tok == "A" || tok == "B" ||
      tok == "E" || tok == "P" || tok == "R" || tok == "S" || tok == "X" || tok == "Z" ||
      tok == "FX" || tok == "SPOT" || tok == "CASH" || tok == "STP" || tok == "DMA" ||
      tok == "ZERO" || tok == "+") {
      return true;
   }
   return false;
}

// Supports single & chained multi-dot suffixes (.pro, m, .ecn.pro, .raw.pro, _ecn.pro, +)
// while strictly rejecting GOLDEUR, GOLD.EUR, GOLD/EUR, GOLDGBP, GOLD.US, GOLD.NYSE, GOLDMAN, SILVEREUR, EURUSDT, XAUUSDT.
bool FNR_IsKnownBrokerSuffix(const string rawTail) {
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
      if(tok == "" || !FNR_IsSingleSuffixToken(tok)) return false;
      segCount++;
   }
   return (segCount > 0);
}

string FNR_MatchCoreWithSuffix(const string candidate) {
   int len = StringLen(candidate);
   if(len >= 6) {
      string head6 = StringSubstr(candidate, 0, 6);
      string tail6 = StringSubstr(candidate, 6);
      for(int k = 0; k < 18; k++) {
         if(head6 == G_CANONICAL_PAIRS[k] && FNR_IsKnownBrokerSuffix(tail6)) {
            return G_CANONICAL_PAIRS[k];
         }
      }
   }
   if(len >= 8 && StringSubstr(candidate, 0, 8) == "SPOTGOLD" && FNR_IsKnownBrokerSuffix(StringSubstr(candidate, 8))) {
      return "XAUUSD";
   }
   if(len >= 10 && StringSubstr(candidate, 0, 10) == "SPOTSILVER" && FNR_IsKnownBrokerSuffix(StringSubstr(candidate, 10))) {
      return "XAGUSD";
   }
   if(len >= 4 && StringSubstr(candidate, 0, 4) == "GOLD" && FNR_IsKnownBrokerSuffix(StringSubstr(candidate, 4))) {
      return "XAUUSD";
   }
   if(len >= 6 && StringSubstr(candidate, 0, 6) == "SILVER" && FNR_IsKnownBrokerSuffix(StringSubstr(candidate, 6))) {
      return "XAGUSD";
   }
   if(len >= 3 && StringSubstr(candidate, 0, 3) == "XAU" && FNR_IsKnownBrokerSuffix(StringSubstr(candidate, 3))) {
      return "XAUUSD";
   }
   if(len >= 3 && StringSubstr(candidate, 0, 3) == "XAG" && FNR_IsKnownBrokerSuffix(StringSubstr(candidate, 3))) {
      return "XAGUSD";
   }
   return "";
}

string FNR_CollapsePairSeparator(const string up) {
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
               if(legs == G_CANONICAL_PAIRS[k]) {
                  return legs + StringSubstr(up, 7);
               }
            }
         }
      }
   }
   return up;
}

// Strict broker symbol normalization: supports EURUSD.ecn.pro, XAUUSD.raw.pro, XAU.USD, EUR.USD, MEUR/USD, EURUSDc;
// explicitly rejects GOLDEUR, GOLD.EUR, GOLD/EUR, GOLDGBP, GOLD.US, GOLD.NYSE, GOLDMAN, SILVEREUR, EURUSDT, XAUUSDT, EURUSDC, XAUUSDC.
string FNR_NormalizeSymbol(const string rawSym) {
   string trimmed = rawSym;
   StringTrimLeft(trimmed);
   StringTrimRight(trimmed);
   int rawLen = StringLen(trimmed);
   if(rawLen < 3 || rawLen > 24) return "";

   // Case-sensitive *USDC$ crypto stablecoin guard (reject EURUSDC/XAUUSDC while preserving lowercase cent EURUSDc/USDJPY#c)
   string rawAlnumCase = "";
   for(int i = 0; i < rawLen; i++) {
      ushort ch = StringGetCharacter(trimmed, i);
      if((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')) {
         rawAlnumCase += ShortToString(ch);
      }
   }
   int alnumLen = StringLen(rawAlnumCase);
   if(alnumLen >= 4 && StringSubstr(rawAlnumCase, alnumLen - 4, 4) == "USDC") return "";

   string up = trimmed;
   StringToUpper(up);
   int len = StringLen(up);
   if(len < 3 || len > 24) return "";

   string direct = FNR_MatchCoreWithSuffix(FNR_CollapsePairSeparator(up));
   if(direct != "") return direct;

   ushort p0 = StringGetCharacter(up, 0);
   if(p0 == '.' || p0 == '#' || p0 == '_' || p0 == 'M' || p0 == 'I' || p0 == 'C') {
      string stripped = FNR_CollapsePairSeparator(StringSubstr(up, 1));
      string prefMatch = FNR_MatchCoreWithSuffix(stripped);
      if(prefMatch != "") return prefMatch;
   }
   return "";
}

int FNR_FindPairIndex(const string canonicalSym) {
   for(int i = 0; i < 18; i++) {
      if(G_CANONICAL_PAIRS[i] == canonicalSym) return i;
   }
   return -1;
}

string FNR_CleanApiKey(const string rawKey) {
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
   if(StringLen(k) > 0 && StringLen(k) <= 10 && !g_shortKeyWarned) {
      g_shortKeyWarned = true;
      Print("ForexNewsRadar PropShield: InpApiKey looks truncated (<=10 chars) - running Free EURUSD mode.");
   }
   return k;
}

bool FNR_IsJsonDelim(const ushort c) {
   return (c == ',' || c == '}' || c == ']' || c == ' ' || c == '\t' || c == '\r' || c == '\n');
}

// String-aware balanced root JSON verifier (validates closing ]} / } and zero truncated strings)
bool FNR_IsBalancedRootJson(const string json) {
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

int FNR_FindJsonValueStart(const string segment, const string key) {
   string needle = "\"" + key + "\"";
   int nLen = StringLen(needle);
   int sLen = StringLen(segment);
   int fromPos = 0;
   while(fromPos < sLen) {
      int p = StringFind(segment, needle, fromPos);
      if(p < 0) return -1;
      int cur = p + nLen;
      while(cur < sLen) {
         ushort ws = StringGetCharacter(segment, cur);
         if(ws == ' ' || ws == '\t' || ws == '\r' || ws == '\n') cur++;
         else break;
      }
      if(cur < sLen && StringGetCharacter(segment, cur) == ':') {
         cur++;
         while(cur < sLen) {
            ushort ws2 = StringGetCharacter(segment, cur);
            if(ws2 == ' ' || ws2 == '\t' || ws2 == '\r' || ws2 == '\n') cur++;
            else break;
         }
         return (cur < sLen) ? cur : -1;
      }
      fromPos = p + nLen;
   }
   return -1;
}

// Extract a named JSON sub-object { ... } (e.g. "radar_health") with string-aware brace matching
string FNR_ExtractNamedObjectBlock(const string json, const string key) {
   int start = FNR_FindJsonValueStart(json, key);
   if(start < 0 || StringGetCharacter(json, start) != '{') return "";
   int len = StringLen(json);
   int depth = 0;
   bool inStr = false;
   bool esc = false;
   for(int i = start; i < len; i++) {
      ushort ch = StringGetCharacter(json, i);
      if(inStr) {
         if(esc) esc = false;
         else if(ch == '\\') esc = true;
         else if(ch == '"') inStr = false;
         continue;
      }
      if(ch == '"') { inStr = true; continue; }
      if(ch == '{') depth++;
      else if(ch == '}') {
         depth--;
         if(depth == 0) return StringSubstr(json, start, i - start + 1);
      }
   }
   return "";
}

bool FNR_HasCompleteBoolField(const string segment, const string key) {
   int cur = FNR_FindJsonValueStart(segment, key);
   if(cur < 0) return false;
   int len = StringLen(segment);
   if(cur + 4 <= len && StringSubstr(segment, cur, 4) == "true") {
      if(cur + 4 == len) return true;
      if(FNR_IsJsonDelim(StringGetCharacter(segment, cur + 4))) return true;
   }
   if(cur + 5 <= len && StringSubstr(segment, cur, 5) == "false") {
      if(cur + 5 == len) return true;
      if(FNR_IsJsonDelim(StringGetCharacter(segment, cur + 5))) return true;
   }
   return false;
}

string FNR_ExtractStringField(const string segment, const string key) {
   int cur = FNR_FindJsonValueStart(segment, key);
   if(cur < 0) return "";
   if(StringSubstr(segment, cur, 4) == "null") return "";
   if(StringGetCharacter(segment, cur) != '"') return "";
   cur++;
   int len = StringLen(segment);
   string out = "";
   while(cur < len) {
      ushort ch = StringGetCharacter(segment, cur);
      if(ch == '\\' && (cur + 1) < len) {
         cur++;
         out += ShortToString(StringGetCharacter(segment, cur));
         cur++;
         continue;
      }
      if(ch == '"') return out;
      out += ShortToString(ch);
      cur++;
   }
   return "";
}

int FNR_ExtractIntField(const string segment, const string key, const int fallbackVal) {
   int cur = FNR_FindJsonValueStart(segment, key);
   if(cur < 0) return fallbackVal;
   if(StringSubstr(segment, cur, 4) == "null") return fallbackVal;
   string numStr = "";
   int len = StringLen(segment);
   if(cur < len && StringGetCharacter(segment, cur) == '-') {
      numStr = "-";
      cur++;
   }
   int digits = 0;
   while(cur < len) {
      ushort ch = StringGetCharacter(segment, cur);
      if(ch >= '0' && ch <= '9') {
         numStr += ShortToString(ch);
         digits++;
         cur++;
      } else {
         break;
      }
   }
   if(digits == 0 || (cur < len && !FNR_IsJsonDelim(StringGetCharacter(segment, cur)))) return fallbackVal;
   return (int)StringToInteger(numStr);
}

double FNR_ExtractDoubleField(const string segment, const string key, const double fallbackVal) {
   int cur = FNR_FindJsonValueStart(segment, key);
   if(cur < 0) return fallbackVal;
   if(StringSubstr(segment, cur, 4) == "null") return fallbackVal;
   string numStr = "";
   int len = StringLen(segment);
   if(cur < len && StringGetCharacter(segment, cur) == '-') {
      numStr = "-";
      cur++;
   }
   int digits = 0;
   bool seenDot = false;
   while(cur < len) {
      ushort ch = StringGetCharacter(segment, cur);
      if(ch >= '0' && ch <= '9') {
         numStr += ShortToString(ch);
         digits++;
         cur++;
      } else if(ch == '.' && !seenDot) {
         seenDot = true;
         numStr += ".";
         cur++;
      } else {
         break;
      }
   }
   if(digits == 0 || (cur < len && !FNR_IsJsonDelim(StringGetCharacter(segment, cur)))) return fallbackVal;
   return StringToDouble(numStr);
}

bool FNR_ExtractBoolField(const string segment, const string key, const bool fallbackVal) {
   if(!FNR_HasCompleteBoolField(segment, key)) return fallbackVal;
   int cur = FNR_FindJsonValueStart(segment, key);
   if(cur < 0) return fallbackVal;
   if(StringSubstr(segment, cur, 4) == "true")  return true;
   if(StringSubstr(segment, cur, 5) == "false") return false;
   return fallbackVal;
}

// Extract the complete balanced JSON object { ... } containing "symbol":"<SYM>" (string-aware forward scan).
string FNR_ExtractPairObjectJson(const string json, const string sym) {
   int len = StringLen(json);
   int anchorPos = StringFind(json, "\"symbol\":\"" + sym + "\"");
   if(anchorPos < 0) {
      int searchFrom = 0;
      while(searchFrom < len) {
         int kPos = StringFind(json, "\"symbol\"", searchFrom);
         if(kPos < 0) return "";
         int vPos = kPos + 8;
         while(vPos < len) {
            ushort ws = StringGetCharacter(json, vPos);
            if(ws == ' ' || ws == '\t' || ws == '\r' || ws == '\n') vPos++;
            else break;
         }
         if(vPos < len && StringGetCharacter(json, vPos) == ':') {
            vPos++;
            while(vPos < len) {
               ushort ws2 = StringGetCharacter(json, vPos);
               if(ws2 == ' ' || ws2 == '\t' || ws2 == '\r' || ws2 == '\n') vPos++;
               else break;
            }
            if(StringSubstr(json, vPos, StringLen(sym) + 2) == ("\"" + sym + "\"")) {
               anchorPos = kPos;
               break;
            }
         }
         searchFrom = kPos + 8;
      }
   }
   if(anchorPos < 0) return "";

   // Forward string-aware scan to locate exact enclosing object start before anchorPos
   int objStart = -1;
   int stack[32];
   int sp = 0;
   bool inStr = false;
   bool esc = false;
   for(int i = 0; i < len; i++) {
      ushort ch = StringGetCharacter(json, i);
      if(inStr) {
         if(esc) esc = false;
         else if(ch == '\\') esc = true;
         else if(ch == '"') inStr = false;
         continue;
      }
      if(ch == '"') {
         if(i == anchorPos && sp > 0) {
            objStart = stack[sp - 1];
            break;
         }
         inStr = true;
         continue;
      }
      if(ch == '{') {
         if(sp < 32) stack[sp++] = i;
      } else if(ch == '}') {
         if(sp > 0) sp--;
      }
   }
   if(objStart < 0) return "";

   int depth = 0;
   inStr = false;
   esc = false;
   for(int j = objStart; j < len; j++) {
      ushort c2 = StringGetCharacter(json, j);
      if(inStr) {
         if(esc) esc = false;
         else if(c2 == '\\') esc = true;
         else if(c2 == '"') inStr = false;
         continue;
      }
      if(c2 == '"') { inStr = true; continue; }
      if(c2 == '{') depth++;
      else if(c2 == '}') {
         depth--;
         if(depth == 0) {
            return StringSubstr(json, objStart, j - objStart + 1);
         }
      }
   }
   return ""; // Incomplete / truncated JSON object -> fail-closed
}

int FNR_EncodeStatusCode(const string st) {
   if(st == "CLEAR")      return 0;
   if(st == "BUY")        return 1;
   if(st == "SELL")       return 2;
   if(st == "PRE_NEWS")   return 3;
   if(st == "VETO")       return 4;
   if(st == "LOCKED")     return 5;
   if(st == "STALE")      return 6;
   if(st == "AUTH_ERROR") return 7;
   return 6;
}

int FNR_EncodeVetoReasonCode(const string reason) {
   string lo = reason;
   StringToLower(lo);
   if(lo == "") return 0;
   if(StringFind(lo, "whipsaw") >= 0)       return 1;
   if(StringFind(lo, "collision") >= 0)     return 2;
   if(StringFind(lo, "foreign") >= 0)       return 3;
   if(StringFind(lo, "toxic") >= 0)         return 4;
   if(StringFind(lo, "pre-news") >= 0)      return 5;
   if(StringFind(lo, "stabilization") >= 0) return 6;
   return 1;
}

bool FNR_IsLocalEventWindowActive(const datetime nextEvAt, const datetime nowGmt) {
   if(nextEvAt <= 0 || nowGmt <= 0) return false;
   long delta = (long)(nextEvAt - nowGmt);
   return (delta <= 300 && delta > -300);
}

int FNR_ElapsedSinceSync(const datetime nowGmt) {
   if(g_lastPollStart <= 0 || nowGmt <= g_lastPollStart) return 0;
   return (int)(nowGmt - g_lastPollStart);
}

bool FNR_IsTimestampFresh(const datetime ts, const datetime nowGmt, const int maxAgeSec = 45) {
   if(ts <= 0 || nowGmt <= 0) return false;
   if(nowGmt >= ts) return ((nowGmt - ts) <= maxAgeSec);
   return ((ts - nowGmt) <= 15); // Tolerate minor NTP rollback (-2s..-15s)
}

bool FNR_IsLocalPropHoldActive(const datetime propHoldUntil, const datetime nowGmt) {
   if(propHoldUntil <= 0 || nowGmt <= 0) return false;
   long rem = (long)(propHoldUntil - nowGmt);
   return (rem > 0 && rem <= 7200);
}

void FNR_PublishGlobalVars(const int idx) {
   string sym = g_states[idx].symbol;
   string gvPropSafe = "FNR_PROP_SAFE_" + sym;
   string gvSafe     = "FNR_SAFE_" + sym;
   string gvWait     = "FNR_WAIT_SEC_" + sym;
   string gvVetoRem  = "FNR_VETO_REM_" + sym;
   string gvNextSec  = "FNR_NEXT_EVENT_SEC_" + sym;
   string gvNextAt   = "FNR_NEXT_EVENT_AT_" + sym;
   string gvBias     = "FNR_BIAS_" + sym;
   string gvImpulse  = "FNR_IMPULSE_" + sym;
   string gvUnlock   = "FNR_UNLOCKED_" + sym;
   string gvStatusCd = "FNR_STATUS_CODE_" + sym;
   string gvVetoCd   = "FNR_VETO_CODE_" + sym;
   string gvSurpZ    = "FNR_SURPRISE_Z_" + sym;

   if(!GlobalVariableCheck(gvPropSafe)) GlobalVariableTemp(gvPropSafe);
   if(!GlobalVariableCheck(gvSafe))     GlobalVariableTemp(gvSafe);
   if(!GlobalVariableCheck(gvWait))     GlobalVariableTemp(gvWait);
   if(!GlobalVariableCheck(gvVetoRem))  GlobalVariableTemp(gvVetoRem);
   if(!GlobalVariableCheck(gvNextSec))  GlobalVariableTemp(gvNextSec);
   if(!GlobalVariableCheck(gvNextAt))   GlobalVariableTemp(gvNextAt);
   if(!GlobalVariableCheck(gvBias))     GlobalVariableTemp(gvBias);
   if(!GlobalVariableCheck(gvImpulse))  GlobalVariableTemp(gvImpulse);
   if(!GlobalVariableCheck(gvUnlock))   GlobalVariableTemp(gvUnlock);
   if(!GlobalVariableCheck(gvStatusCd)) GlobalVariableTemp(gvStatusCd);
   if(!GlobalVariableCheck(gvVetoCd))   GlobalVariableTemp(gvVetoCd);
   if(!GlobalVariableCheck(gvSurpZ))    GlobalVariableTemp(gvSurpZ);

   datetime nowGmt   = TimeGMT();
   int elapsed       = FNR_ElapsedSinceSync(nowGmt);
   bool liveReady    = (g_states[idx].unlocked && !g_states[idx].stale && !g_hubFailClosed);
   bool localEvHold   = FNR_IsLocalEventWindowActive(g_states[idx].nextEventAt, nowGmt);
   bool localPropHold = FNR_IsLocalPropHoldActive(g_states[idx].propHoldUntil, nowGmt);
   bool localHold     = localEvHold || localPropHold;
   double propSafeV  = (liveReady && g_states[idx].propSafe && !localHold) ? 1.0 : 0.0;
   double rawSafeV   = (liveReady && g_states[idx].safeToTrade) ? 1.0 : 0.0;
   double biasVal    = 0.0;
   if(liveReady) {
      if(g_states[idx].status == "BUY")       biasVal = 1.0;
      else if(g_states[idx].status == "SELL") biasVal = -1.0;
   }
   int decVetoRem    = MathMax(0, g_states[idx].vetoRemSec - elapsed);
   int decPropWait   = MathMax(0, g_states[idx].propWaitSec - elapsed);
   if(localEvHold && g_states[idx].nextEventAt > 0) {
      int localRem = (int)MathMax(1, (long)(g_states[idx].nextEventAt - nowGmt) + 300);
      if(localRem > decPropWait) decPropWait = localRem;
   }
   if(localPropHold && g_states[idx].propHoldUntil > nowGmt) {
      int propRem = (int)(g_states[idx].propHoldUntil - nowGmt);
      if(propRem > decPropWait) decPropWait = propRem;
   }
   int decNextSec    = (g_states[idx].nextEventSec >= 0) ? MathMax(0, g_states[idx].nextEventSec - elapsed) : -1;
   double impVal     = liveReady ? (double)g_states[idx].impulseLevel : 0.0;
   double vetoRemVal = liveReady ? (double)decVetoRem : 0.0;
   double waitVal    = liveReady ? (double)decPropWait : 0.0;
   double nextVal    = liveReady ? (double)decNextSec : -1.0;
   double nextAtVal  = (g_states[idx].nextEventAt > 0) ? (double)g_states[idx].nextEventAt : 0.0;
   double statusCode = (g_hubFailClosed || g_states[idx].stale)
      ? (g_authRejected ? 7.0 : 6.0)
      : (double)FNR_EncodeStatusCode(g_states[idx].status);
   double vetoCode   = liveReady ? (double)FNR_EncodeVetoReasonCode(g_states[idx].vetoReason) : 0.0;
   double surpVal    = liveReady ? g_states[idx].surpriseZ : 0.0;

   GlobalVariableSet(gvPropSafe, propSafeV);
   GlobalVariableSet(gvSafe,     rawSafeV);
   GlobalVariableSet(gvWait,     waitVal);
   GlobalVariableSet(gvVetoRem,  vetoRemVal);
   GlobalVariableSet(gvNextSec,  nextVal);
   GlobalVariableSet(gvNextAt,   nextAtVal);
   GlobalVariableSet(gvBias,     biasVal);
   GlobalVariableSet(gvImpulse,  impVal);
   GlobalVariableSet(gvUnlock,   g_states[idx].unlocked ? 1.0 : 0.0);
   GlobalVariableSet(gvStatusCd, statusCode);
   GlobalVariableSet(gvVetoCd,   vetoCode);
   GlobalVariableSet(gvSurpZ,    surpVal);
}

void FNR_SweepPendingOrdersForPair(const string canonicalSym) {
   if(!InpDeletePendingOnVeto || !g_isHubOwner) return;
   int pairIdx = FNR_FindPairIndex(canonicalSym);
   if(pairIdx < 0) return;

   datetime nowGmt = TimeGMT();
   int maxPerMin = MathMax(1, InpMaxDeletesPerMin);
   if(g_delWindowGmt[pairIdx] == 0 || nowGmt < g_delWindowGmt[pairIdx] || (nowGmt - g_delWindowGmt[pairIdx]) >= 60) {
      g_delWindowGmt[pairIdx] = nowGmt;
      g_delCountInMin[pairIdx] = 0;
      g_delCapWarned[pairIdx] = false;
   }
   if(g_delCountInMin[pairIdx] >= maxPerMin) {
      return; // Server Hyperactivity Circuit Breaker active for current 60s window
   }

   CTrade trade;
   for(int i = OrdersTotal() - 1; i >= 0; i--) {
      if(g_delCountInMin[pairIdx] >= maxPerMin) break;
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      string ordSym = OrderGetString(ORDER_SYMBOL);
      if(FNR_NormalizeSymbol(ordSym) != canonicalSym) continue;
      if(InpTargetMagicFilter >= 0 && OrderGetInteger(ORDER_MAGIC) != InpTargetMagicFilter) continue;
      ENUM_ORDER_TYPE otype = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(otype == ORDER_TYPE_BUY_LIMIT || otype == ORDER_TYPE_SELL_LIMIT ||
         otype == ORDER_TYPE_BUY_STOP  || otype == ORDER_TYPE_SELL_STOP  ||
         otype == ORDER_TYPE_BUY_STOP_LIMIT || otype == ORDER_TYPE_SELL_STOP_LIMIT) {
         // Count EVERY delete attempt (not only true) to strictly prevent prop-firm hyperactivity bans on rejected deletes
         g_delCountInMin[pairIdx]++;
         if(trade.OrderDelete(ticket)) {
            Print("ForexNewsRadar PropShield: Deleted pending order #", ticket, " on ", ordSym,
                  " due to active VETO/PRE_NEWS (", g_delCountInMin[pairIdx], "/", maxPerMin, " this min).");
         } else {
            Print("ForexNewsRadar PropShield: OrderDelete failed for #", ticket, " on ", ordSym,
                  " (retcode=", trade.ResultRetcode(), ", attempts=", g_delCountInMin[pairIdx], "/", maxPerMin, ").");
         }
         if(g_delCountInMin[pairIdx] >= maxPerMin && !g_delCapWarned[pairIdx]) {
            g_delCapWarned[pairIdx] = true;
            string capMsg = "ForexNewsRadar PropShield [" + canonicalSym + "]: Reached " +
                            IntegerToString(maxPerMin) + "/min OrderDelete cap - pausing 60s to prevent prop-firm Server Hyperactivity ban.";
            Print(capMsg);
            if(InpSendMobilePush) SendNotification(capMsg);
            if(InpPopupAlert)     Alert(capMsg);
         }
      }
   }
}

// Local 1-second timer guard: enforces local T-5m nextEventAt & active post-news propHoldUntil
// EVEN during HTTP 502 / 429 / 401 / timeout / backoff windows (zero blind-spot gap).
void FNR_RunLocalTimerGuard() {
   datetime nowGmt = TimeGMT();
   for(int i = 0; i < 18; i++) {
      bool localHold = FNR_IsLocalEventWindowActive(g_states[i].nextEventAt, nowGmt) ||
                       FNR_IsLocalPropHoldActive(g_states[i].propHoldUntil, nowGmt);
      if(localHold) {
         FNR_PublishGlobalVars(i);
         if(InpDeletePendingOnVeto) {
            FNR_SweepPendingOrdersForPair(g_states[i].symbol);
         }
      }
   }
}

void FNR_RenderHudOnChart(const long chartId) {
   string rawSym = ChartSymbol(chartId);
   string canon  = FNR_NormalizeSymbol(rawSym);
   string objBg   = "FNR_HUD_BG";
   string objMain = "FNR_HUD_MAIN";
   string objSub  = "FNR_HUD_SUB";

   if(canon == "") {
      ObjectDelete(chartId, objBg);
      ObjectDelete(chartId, objMain);
      ObjectDelete(chartId, objSub);
      return;
   }

   int idx = FNR_FindPairIndex(canon);
   if(idx < 0) return;

   string line1 = "";
   string line2 = "";
   color  col1  = clrSilver;
   color  col2  = clrSilver;
   color  bgCol = C'20,22,26';
   color  bdCol = C'66,70,78';
   datetime nowGmt = TimeGMT();
   int elapsed = FNR_ElapsedSinceSync(nowGmt);
   bool localEvHold = FNR_IsLocalEventWindowActive(g_states[idx].nextEventAt, nowGmt);
   bool localPropHold = FNR_IsLocalPropHoldActive(g_states[idx].propHoldUntil, nowGmt);
   bool localHold = localEvHold || localPropHold;
   int livePropWait = MathMax(0, g_states[idx].propWaitSec - elapsed);
   if(localEvHold && g_states[idx].nextEventAt > 0) {
      int localWait = (int)MathMax(1, (long)(g_states[idx].nextEventAt - nowGmt) + 300);
      if(localWait > livePropWait) livePropWait = localWait;
   }
   if(localPropHold && g_states[idx].propHoldUntil > nowGmt) {
      int propRem = (int)(g_states[idx].propHoldUntil - nowGmt);
      if(propRem > livePropWait) livePropWait = propRem;
   }
   int liveNextSec = (g_states[idx].nextEventSec >= 0) ? MathMax(0, g_states[idx].nextEventSec - elapsed) : -1;

   if(g_lastHttpCode == -1) {
      if(g_lastWebErr == 4014) {
         line1 = "FNR SHIELD: WEBREQUEST BLOCKED (ERR 4014)";
         line2 = "Allow forexnewsradar.com in Tools->Options->Expert Advisors";
      } else {
         line1 = "FNR SHIELD: WEBREQUEST ERROR (" + IntegerToString(g_lastWebErr) + ")";
         line2 = "Fail-Closed Hold Active | Check MT5 network / TLS";
      }
      col1  = clrOrangeRed;
      bdCol = clrOrangeRed;
   } else if(g_lastHttpCode == 403) {
      line1 = "FNR SHIELD: ACCESS FORBIDDEN (403) | Suspended";
      line2 = "Contact support@forexnewsradar.com (retry 5m)";
      col1  = clrOrangeRed;
      bdCol = clrOrangeRed;
   } else if(g_authRejected || g_lastHttpCode == 401) {
      line1 = "FNR SHIELD: AUTH ERROR (401) | Check InpApiKey";
      line2 = "Renew key -> forexnewsradar.com/?unlock=ALL (retry 5m)";
      col1  = clrOrangeRed;
      bdCol = clrOrangeRed;
   } else if(!g_hasSyncedOnce || g_lastHttpCode != 200 || g_hubFailClosed) {
      line1 = "FNR SHIELD: FAIL-CLOSED HOLD (" + IntegerToString(g_lastHttpCode) + ")";
      line2 = "Waiting for clean 200 sync | Safe=FALSE";
      col1  = clrOrangeRed;
      bdCol = clrOrangeRed;
   } else if(!g_states[idx].unlocked) {
      line1 = "FNR SHIELD: " + canon + " PRO GATE (402 LOCKED)";
      line2 = "7-Day Free Trial (18 Pairs) -> forexnewsradar.com/trial";
      col1  = clrGold;
      bdCol = clrGoldenrod;
   } else if(g_states[idx].stale) {
      line1 = "FNR SHIELD: HEARTBEAT STALE | HOLD";
      line2 = "Fail-closed protection active until live wire resumes";
      col1  = clrOrangeRed;
      bdCol = clrOrangeRed;
   } else if(!g_states[idx].propSafe || localHold) {
      string reason = "";
      if(g_states[idx].status == "PRE_NEWS") {
         reason = "T-5m PRE-NEWS SHIELD";
         col1  = clrGold;
         bdCol = clrGold;
      } else if(g_states[idx].vetoReason != "") {
         reason = "VETO | " + g_states[idx].vetoReason;
         col1  = clrRed;
         bdCol = clrRed;
      } else if(localEvHold) {
         reason = "T-5m LOCAL NEWS GUARD";
         col1  = clrGold;
         bdCol = clrGold;
      } else {
         reason = "PROP 5m HOLD (" + g_states[idx].status + ")";
         col1  = clrGold;
         bdCol = clrGold;
      }
      line1 = "DO NOT TRADE | " + reason;
      if(localHold && livePropWait <= 0) {
         line2 = "Local T-5m Event Guard Active | Safe=FALSE";
      } else {
         line2 = "Prop Hold: " + IntegerToString(livePropWait) + "s remaining | Safe=FALSE";
      }
   } else if(g_states[idx].status == "BUY") {
      line1 = "FNR RADAR: BUY / LONG BIAS (" + canon + ")";
      line2 = "Prop Window Clear | Safe=TRUE | " + IntegerToString(g_pollSec) + "s Sync";
      col1  = clrMediumSeaGreen;
      bdCol = clrMediumSeaGreen;
   } else if(g_states[idx].status == "SELL") {
      line1 = "FNR RADAR: SELL / SHORT BIAS (" + canon + ")";
      line2 = "Prop Window Clear | Safe=TRUE | " + IntegerToString(g_pollSec) + "s Sync";
      col1  = clrCoral;
      bdCol = clrCoral;
   } else {
      line1 = "FNR SHIELD: CLEAR | PROP SAFE (" + canon + ")";
      string nextInfo = (liveNextSec > 0)
         ? ("Next Tier-1 Catalyst in " + IntegerToString((int)MathCeil(liveNextSec / 60.0)) + "m")
         : "T-5m Pre-News & Whipsaw VETO Armed";
      line2 = nextInfo;
      col1  = clrMediumSeaGreen;
      bdCol = C'60,92,76';
   }

   double dpiScale = MathMax(1.0, (double)TerminalInfoInteger(TERMINAL_SCREEN_DPI) / 96.0);
   int bgXDist = (int)MathRound(468.0 * dpiScale);
   int bgYDist = (int)MathRound(34.0 * dpiScale);
   int bgXSize = (int)MathRound(458.0 * dpiScale);
   int bgYSize = (int)MathRound(54.0 * dpiScale);
   int txXDist = (int)MathRound(18.0 * dpiScale);
   int txYMain = (int)MathRound(40.0 * dpiScale);
   int txYSub  = (int)MathRound(62.0 * dpiScale);

   if(ObjectFind(chartId, objBg) < 0) {
      ObjectCreate(chartId, objBg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(chartId, objBg, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(chartId, objBg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(chartId, objBg, OBJPROP_BACK, false);
      ObjectSetInteger(chartId, objBg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(chartId, objBg, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(chartId, objBg, OBJPROP_XDISTANCE, bgXDist);
   ObjectSetInteger(chartId, objBg, OBJPROP_YDISTANCE, bgYDist);
   ObjectSetInteger(chartId, objBg, OBJPROP_XSIZE, bgXSize);
   ObjectSetInteger(chartId, objBg, OBJPROP_YSIZE, bgYSize);
   ObjectSetInteger(chartId, objBg, OBJPROP_BGCOLOR, bgCol);
   ObjectSetInteger(chartId, objBg, OBJPROP_COLOR, bdCol);

   if(ObjectFind(chartId, objMain) < 0) {
      ObjectCreate(chartId, objMain, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(chartId, objMain, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(chartId, objMain, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
      ObjectSetString(chartId, objMain, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(chartId, objMain, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(chartId, objMain, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(chartId, objMain, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(chartId, objMain, OBJPROP_XDISTANCE, txXDist);
   ObjectSetInteger(chartId, objMain, OBJPROP_YDISTANCE, txYMain);
   ObjectSetString(chartId, objMain, OBJPROP_TEXT, line1);
   ObjectSetInteger(chartId, objMain, OBJPROP_COLOR, col1);

   if(ObjectFind(chartId, objSub) < 0) {
      ObjectCreate(chartId, objSub, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(chartId, objSub, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(chartId, objSub, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
      ObjectSetString(chartId, objSub, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(chartId, objSub, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(chartId, objSub, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(chartId, objSub, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(chartId, objSub, OBJPROP_XDISTANCE, txXDist);
   ObjectSetInteger(chartId, objSub, OBJPROP_YDISTANCE, txYSub);
   ObjectSetString(chartId, objSub, OBJPROP_TEXT, line2);
   ObjectSetInteger(chartId, objSub, OBJPROP_COLOR, col2);
   ChartRedraw(chartId);
}

void FNR_RefreshAllOpenCharts() {
   if(!InpDrawCrossChartHud || !g_isHubOwner) return;
   long cid = ChartFirst();
   int guard = 0;
   while(cid >= 0 && guard < 100) {
      FNR_RenderHudOnChart(cid);
      cid = ChartNext(cid);
      guard++;
   }
}

void FNR_ClearAllOpenChartHuds() {
   long cid = ChartFirst();
   int guard = 0;
   while(cid >= 0 && guard < 100) {
      ObjectDelete(cid, "FNR_HUD_BG");
      ObjectDelete(cid, "FNR_HUD_MAIN");
      ObjectDelete(cid, "FNR_HUD_SUB");
      ChartRedraw(cid);
      cid = ChartNext(cid);
      guard++;
   }
}

string FNR_CleanBaseUrl() {
   string s = InpBaseUrl;
   StringTrimLeft(s);
   StringTrimRight(s);
   while(StringLen(s) > 1 && StringSubstr(s, StringLen(s) - 1, 1) == "/") {
      s = StringSubstr(s, 0, StringLen(s) - 1);
   }
   return s;
}

void FNR_WriteExactOwnerLease(const datetime nowGmt) {
   ulong ucid = (ulong)ChartID();
   uint hi = (uint)(ucid >> 32);
   uint lo = (uint)(ucid & 0xFFFFFFFF);
   if(!GlobalVariableCheck("FNR_HUB_OWNER_HI"))    GlobalVariableTemp("FNR_HUB_OWNER_HI");
   if(!GlobalVariableCheck("FNR_HUB_OWNER_LO"))    GlobalVariableTemp("FNR_HUB_OWNER_LO");
   if(!GlobalVariableCheck("FNR_HUB_LEASE_TS"))    GlobalVariableTemp("FNR_HUB_LEASE_TS");
   if(!GlobalVariableCheck("FNR_HUB_OWNER_CHART")) GlobalVariableTemp("FNR_HUB_OWNER_CHART");
   GlobalVariableSet("FNR_HUB_OWNER_HI",    (double)hi);
   GlobalVariableSet("FNR_HUB_OWNER_LO",    (double)lo);
   GlobalVariableSet("FNR_HUB_LEASE_TS",    (double)nowGmt);
   GlobalVariableSet("FNR_HUB_OWNER_CHART", (double)ChartID());
}

bool FNR_IsThisChartOwner() {
   if(!GlobalVariableCheck("FNR_HUB_OWNER_HI") || !GlobalVariableCheck("FNR_HUB_OWNER_LO")) return false;
   ulong ucid = (ulong)ChartID();
   uint hi = (uint)(ucid >> 32);
   uint lo = (uint)(ucid & 0xFFFFFFFF);
   return ((uint)GlobalVariableGet("FNR_HUB_OWNER_HI") == hi &&
           (uint)GlobalVariableGet("FNR_HUB_OWNER_LO") == lo);
}

bool FNR_IsAnotherHubOwnerAlive() {
   if(!GlobalVariableCheck("FNR_HUB_OWNER_HI") || !GlobalVariableCheck("FNR_HUB_OWNER_LO")) return false;
   if(FNR_IsThisChartOwner()) return false;
   datetime nowGmt = TimeGMT();
   if(GlobalVariableCheck("FNR_HUB_LEASE_TS")) {
      datetime leaseTs = (datetime)GlobalVariableGet("FNR_HUB_LEASE_TS");
      if(FNR_IsTimestampFresh(leaseTs, nowGmt, 45)) return true;
   }
   if(GlobalVariableCheck("FNR_HEARTBEAT_TS")) {
      datetime hb = (datetime)GlobalVariableGet("FNR_HEARTBEAT_TS");
      if(FNR_IsTimestampFresh(hb, nowGmt, 45)) return true;
   }
   return false;
}

void FNR_ResetGlobalVarsFailClosed(const bool isDeinitCleanup = false) {
   g_hubFailClosed = true;
   for(int i = 0; i < 18; i++) {
      string sym = G_CANONICAL_PAIRS[i];
      string gvPropSafe = "FNR_PROP_SAFE_" + sym;
      string gvSafe     = "FNR_SAFE_" + sym;
      string gvBias     = "FNR_BIAS_" + sym;
      string gvImpulse  = "FNR_IMPULSE_" + sym;
      string gvUnlock   = "FNR_UNLOCKED_" + sym;
      string gvWait     = "FNR_WAIT_SEC_" + sym;
      string gvVetoRem  = "FNR_VETO_REM_" + sym;
      string gvNextSec  = "FNR_NEXT_EVENT_SEC_" + sym;
      string gvNextAt   = "FNR_NEXT_EVENT_AT_" + sym;
      string gvStatusCd = "FNR_STATUS_CODE_" + sym;
      string gvVetoCd   = "FNR_VETO_CODE_" + sym;
      string gvSurpZ    = "FNR_SURPRISE_Z_" + sym;
      if(!GlobalVariableCheck(gvPropSafe)) GlobalVariableTemp(gvPropSafe);
      if(!GlobalVariableCheck(gvSafe))     GlobalVariableTemp(gvSafe);
      if(!GlobalVariableCheck(gvBias))     GlobalVariableTemp(gvBias);
      if(!GlobalVariableCheck(gvImpulse))  GlobalVariableTemp(gvImpulse);
      if(!GlobalVariableCheck(gvUnlock))   GlobalVariableTemp(gvUnlock);
      if(!GlobalVariableCheck(gvWait))     GlobalVariableTemp(gvWait);
      if(!GlobalVariableCheck(gvVetoRem))  GlobalVariableTemp(gvVetoRem);
      if(!GlobalVariableCheck(gvNextSec))  GlobalVariableTemp(gvNextSec);
      if(!GlobalVariableCheck(gvNextAt))   GlobalVariableTemp(gvNextAt);
      if(!GlobalVariableCheck(gvStatusCd)) GlobalVariableTemp(gvStatusCd);
      if(!GlobalVariableCheck(gvVetoCd))   GlobalVariableTemp(gvVetoCd);
      if(!GlobalVariableCheck(gvSurpZ))    GlobalVariableTemp(gvSurpZ);
      GlobalVariableSet(gvPropSafe, 0.0);
      GlobalVariableSet(gvSafe,     0.0);
      GlobalVariableSet(gvBias,     0.0);
      GlobalVariableSet(gvImpulse,  0.0);
      GlobalVariableSet(gvUnlock,   0.0);
      GlobalVariableSet(gvWait,     0.0);
      GlobalVariableSet(gvVetoRem,  0.0);
      GlobalVariableSet(gvNextSec, -1.0);
      GlobalVariableSet(gvNextAt,   (g_states[i].nextEventAt > 0 && !isDeinitCleanup) ? (double)g_states[i].nextEventAt : 0.0);
      GlobalVariableSet(gvStatusCd, g_authRejected ? 7.0 : 6.0);
      GlobalVariableSet(gvVetoCd,   0.0);
      GlobalVariableSet(gvSurpZ,    0.0);
   }
   if(isDeinitCleanup) {
      if(GlobalVariableCheck("FNR_HUB_FAILCLOSED")) GlobalVariableDel("FNR_HUB_FAILCLOSED");
      if(GlobalVariableCheck("FNR_HEARTBEAT_TS"))   GlobalVariableDel("FNR_HEARTBEAT_TS");
      if(GlobalVariableCheck("FNR_HUB_LEASE_TS"))   GlobalVariableDel("FNR_HUB_LEASE_TS");
   } else {
      // Keep Hub kill-switch fresh so .mqh sibling EAs immediately honor fail-closed instead of reading stale local cache
      datetime nowTs = TimeGMT();
      if(!GlobalVariableCheck("FNR_HUB_FAILCLOSED")) GlobalVariableTemp("FNR_HUB_FAILCLOSED");
      if(!GlobalVariableCheck("FNR_HEARTBEAT_TS"))   GlobalVariableTemp("FNR_HEARTBEAT_TS");
      GlobalVariableSet("FNR_HUB_FAILCLOSED", 1.0);
      GlobalVariableSet("FNR_HEARTBEAT_TS", (double)nowTs);
      FNR_WriteExactOwnerLease(nowTs);
   }
}

void FNR_PollCompactMatrix() {
   if(MQLInfoInteger(MQL_TESTER) || !g_isHubOwner) return;

   datetime nowGmt = TimeGMT();
   // 401/403 & 429 VPS ban guard (bounded <= 600s against NTP backward clock jumps)
   if((g_authRejected && g_authBackoffGmt > nowGmt && (g_authBackoffGmt - nowGmt) <= 600) ||
      (g_rateBackoffGmt > nowGmt && (g_rateBackoffGmt - nowGmt) <= 600)) {
      FNR_ResetGlobalVarsFailClosed(false);
      FNR_RunLocalTimerGuard();
      FNR_RefreshAllOpenCharts();
      return;
   }

   string cleanBase = FNR_CleanBaseUrl();
   string url = cleanBase + "/api/v1/pairs?compact=1";
   string headers = "Accept: application/json\r\n";
   string cleanKey = FNR_CleanApiKey(InpApiKey);
   if(StringLen(cleanKey) > 10) {
      headers += "Authorization: Bearer " + cleanKey + "\r\n";
   }

   char post[], result[];
   string resHeaders = "";
   datetime pollStartGmt = TimeGMT();
   g_lastPollStart = pollStartGmt;
   ResetLastError();
   int code = WebRequest("GET", url, headers, 5000, post, result, resHeaders);
   int lastErr = GetLastError();
   g_lastHttpCode = code;
   g_lastWebErr = (code == -1) ? lastErr : 0;

   if(code != 200) {
      if(code == -1) {
         Print("ForexNewsRadar PropShield: WebRequest error ", lastErr,
               ". Add ", cleanBase, " to Tools -> Options -> Expert Advisors -> Allow WebRequest.");
      } else if(code == 401) {
         g_authRejected = true;
         g_authBackoffGmt = TimeGMT() + 300;
         Print("ForexNewsRadar PropShield: API key invalid or expired (HTTP 401). Backing off 300s to protect VPS IP. Renew or unlock at ",
               cleanBase, "/?unlock=ALL (or clear InpApiKey for free EURUSD).");
      } else if(code == 403) {
         g_authRejected = true;
         g_authBackoffGmt = TimeGMT() + 300;
         Print("ForexNewsRadar PropShield: Access forbidden (HTTP 403). Backing off 300s - immediate fail-closed active.");
      } else if(code == 429) {
         g_rateBackoffGmt = TimeGMT() + 60;
         Print("ForexNewsRadar PropShield: Rate limit reached (HTTP 429). Backing off 60s - immediate fail-closed active.");
      } else {
         g_authRejected = false;
         g_authBackoffGmt = 0;
         Print("ForexNewsRadar PropShield: HTTP ", code, " from ", url, " - immediate fail-closed active.");
      }
      if(code != 401 && code != 403) {
         g_authRejected = false;
         g_authBackoffGmt = 0;
      }
      // Immediate fail-closed on ANY non-200 / WebRequest error (zero 44s fail-open window)
      for(int k = 0; k < 18; k++) {
         g_states[k].stale       = true;
         g_states[k].propSafe    = false;
         g_states[k].safeToTrade = false;
         if(code == 401 || code == 403) {
            g_states[k].unlocked = (k == 0);
            g_states[k].status   = (code == 401) ? "AUTH_ERROR" : "STALE";
         }
      }
      FNR_ResetGlobalVarsFailClosed(false);
      FNR_RunLocalTimerGuard();
      FNR_RefreshAllOpenCharts();
      return;
   }

   g_authRejected = false;
   g_authBackoffGmt = 0;
   g_rateBackoffGmt = 0;

   string json = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   // Verify root balanced JSON, "ok":true, and strict radar_health.stale (zero fail-open on malformed HTTP 200)
   bool rootBalanced = FNR_IsBalancedRootJson(json);
   bool hasOkTrue = rootBalanced && FNR_HasCompleteBoolField(json, "ok") && FNR_ExtractBoolField(json, "ok", false);
   string rhBlock = rootBalanced ? FNR_ExtractNamedObjectBlock(json, "radar_health") : "";
   bool feedStale = true;
   if(hasOkTrue && rhBlock != "" && FNR_HasCompleteBoolField(rhBlock, "stale") && !FNR_ExtractBoolField(rhBlock, "stale", true)) {
      feedStale = false;
   }

   int parsedCount = 0;
   datetime syncNowGmt = TimeGMT();
   g_hubFailClosed = feedStale;

   for(int i = 0; i < 18; i++) {
      string sym = G_CANONICAL_PAIRS[i];
      string seg = rootBalanced ? FNR_ExtractPairObjectJson(json, sym) : "";
      if(seg == "") {
         // Fail-closed on truncated or malformed HTTP 200 payload missing this symbol
         g_states[i].symbol       = sym;
         g_states[i].stale        = true;
         g_states[i].propSafe     = false;
         g_states[i].safeToTrade  = false;
         g_states[i].status       = "STALE";
         g_states[i].impulseLevel = 0;
         g_states[i].vetoRemSec   = 0;
         g_states[i].propWaitSec  = 0;
         g_states[i].nextEventSec = -1;
         g_states[i].surpriseZ    = 0.0;
         FNR_PublishGlobalVars(i);
         continue;
      }
      parsedCount++;

      g_states[i].symbol   = sym;
      g_states[i].stale    = feedStale;
      bool hasUnlockedField = FNR_HasCompleteBoolField(seg, "unlocked");
      g_states[i].unlocked = hasUnlockedField ? FNR_ExtractBoolField(seg, "unlocked", false) : false;

      if(!hasUnlockedField) {
         // Fail-closed if HTTP 200 payload was truncated mid-object before complete "unlocked" boolean
         g_states[i].stale        = true;
         g_states[i].propSafe     = false;
         g_states[i].safeToTrade  = false;
         g_states[i].status       = "STALE";
         g_states[i].vetoReason   = "";
         g_states[i].impulseLevel = 0;
         g_states[i].vetoRemSec   = 0;
         g_states[i].propWaitSec  = 0;
         g_states[i].nextEventSec = -1;
         g_states[i].surpriseZ    = 0.0;
      } else if(!g_states[i].unlocked) {
         g_states[i].propSafe     = false;
         g_states[i].safeToTrade  = false;
         g_states[i].status       = "LOCKED";
         g_states[i].vetoReason   = "";
         g_states[i].impulseLevel = 0;
         g_states[i].vetoRemSec   = 0;
         g_states[i].propWaitSec  = 0;
         g_states[i].nextEventSec = FNR_ExtractIntField(seg, "next_event_sec", -1);
         g_states[i].nextEventAt  = 0;
         g_states[i].propHoldUntil = 0;
         g_states[i].surpriseZ    = 0.0;
      } else if(!FNR_HasCompleteBoolField(seg, "prop_safe_to_trade")) {
         // Fail-closed if unlocked pair JSON object was truncated before complete live safety boolean
         g_states[i].stale        = true;
         g_states[i].propSafe     = false;
         g_states[i].safeToTrade  = false;
         g_states[i].status       = "STALE";
         g_states[i].vetoReason   = "";
         g_states[i].impulseLevel = 0;
         g_states[i].vetoRemSec   = 0;
         g_states[i].propWaitSec  = 0;
         g_states[i].nextEventSec = -1;
         g_states[i].surpriseZ    = 0.0;
      } else {
         string rawSt = FNR_ExtractStringField(seg, "status");
         if(rawSt != "CLEAR" && rawSt != "BUY" && rawSt != "SELL" && rawSt != "PRE_NEWS" && rawSt != "VETO") {
            g_states[i].stale        = true;
            g_states[i].propSafe     = false;
            g_states[i].safeToTrade  = false;
            g_states[i].status       = "STALE";
            g_states[i].vetoReason   = "";
            g_states[i].impulseLevel = 0;
            g_states[i].vetoRemSec   = 0;
            g_states[i].propWaitSec  = 0;
            g_states[i].nextEventSec = -1;
            g_states[i].surpriseZ    = 0.0;
         } else {
            g_states[i].status       = feedStale ? "STALE" : rawSt;
            g_states[i].vetoReason   = FNR_ExtractStringField(seg, "veto_reason");
            g_states[i].propSafe     = !feedStale && FNR_ExtractBoolField(seg, "prop_safe_to_trade", false);
            g_states[i].safeToTrade  = !feedStale && FNR_ExtractBoolField(seg, "safe_to_trade", false);
            int impLvl = FNR_ExtractIntField(seg, "impulse_level", 0);
            if(impLvl < 0) impLvl = 0;
            if(impLvl > 4) impLvl = 4;
            g_states[i].impulseLevel = impLvl;
            g_states[i].vetoRemSec   = MathMax(0, FNR_ExtractIntField(seg, "veto_remaining_sec", 0));
            g_states[i].propWaitSec  = MathMax(0, FNR_ExtractIntField(seg, "prop_wait_sec", g_states[i].vetoRemSec));
            g_states[i].propHoldUntil = (g_states[i].propWaitSec > 0) ? (pollStartGmt + g_states[i].propWaitSec) : 0;
            g_states[i].nextEventSec = FNR_ExtractIntField(seg, "next_event_sec", -1);
            g_states[i].nextEventAt  = (g_states[i].nextEventSec > 0) ? (pollStartGmt + g_states[i].nextEventSec) : 0;
            g_states[i].surpriseZ    = FNR_ExtractDoubleField(seg, "surprise_z", 0.0);

            bool localHoldNow = FNR_IsLocalEventWindowActive(g_states[i].nextEventAt, syncNowGmt) ||
                                FNR_IsLocalPropHoldActive(g_states[i].propHoldUntil, syncNowGmt);
            if(!g_states[i].stale && (!g_states[i].propSafe || localHoldNow)) {
               FNR_SweepPendingOrdersForPair(sym);
            }

            if(g_hasSyncedOnce && !g_states[i].stale && g_states[i].status != g_prevStatus[i]) {
               if(g_states[i].status == "PRE_NEWS" || g_states[i].status == "VETO") {
                  string msg = "ForexNewsRadar [" + sym + "]: " + g_states[i].status +
                               (g_states[i].vetoReason != "" ? (" (" + g_states[i].vetoReason + ")") : "") +
                               " - Prop Hold " + IntegerToString(g_states[i].propWaitSec) + "s";
                  if(InpSendMobilePush) SendNotification(msg);
                  if(InpPopupAlert)     Alert(msg);
               }
            }
            g_prevStatus[i] = g_states[i].status;
         }
      }

      FNR_PublishGlobalVars(i);
   }

   if(parsedCount == 0) {
      Print("ForexNewsRadar PropShield: Malformed HTTP 200 payload (0 pairs parsed) - fail-closed active.");
      g_lastHttpCode = -2;
      for(int k = 0; k < 18; k++) {
         g_states[k].stale        = true;
         g_states[k].propSafe     = false;
         g_states[k].safeToTrade  = false;
         g_states[k].status       = "STALE";
         g_states[k].impulseLevel = 0;
      }
      FNR_ResetGlobalVarsFailClosed(false);
      FNR_RunLocalTimerGuard();
      FNR_RefreshAllOpenCharts();
      return;
   }

   g_lastOkSyncGmt = syncNowGmt;
   if(!GlobalVariableCheck("FNR_HUB_FAILCLOSED")) GlobalVariableTemp("FNR_HUB_FAILCLOSED");
   if(!GlobalVariableCheck("FNR_HEARTBEAT_TS"))   GlobalVariableTemp("FNR_HEARTBEAT_TS");
   GlobalVariableSet("FNR_HUB_FAILCLOSED", feedStale ? 1.0 : 0.0);
   GlobalVariableSet("FNR_HEARTBEAT_TS", (double)g_lastOkSyncGmt);
   FNR_WriteExactOwnerLease(g_lastOkSyncGmt);
   g_hasSyncedOnce = true;
   FNR_RefreshAllOpenCharts();
}

int OnInit() {
   g_hasSyncedOnce  = false;
   g_hubFailClosed  = true;
   g_isHubOwner     = false;
   g_authRejected   = false;
   g_shortKeyWarned = false;
   g_authBackoffGmt = 0;
   g_rateBackoffGmt = 0;
   g_lastPollStart  = 0;
   g_nextPollGmt    = 0;
   g_lastHttpCode   = 0;
   g_lastWebErr     = 0;
   g_lastOkSyncGmt  = 0;
   for(int i = 0; i < 18; i++) {
      g_states[i].symbol       = G_CANONICAL_PAIRS[i];
      g_states[i].unlocked     = (i == 0);
      g_states[i].stale        = false;
      g_states[i].propSafe     = false;
      g_states[i].safeToTrade  = false;
      g_states[i].status       = "INIT";
      g_states[i].vetoReason   = "";
      g_states[i].impulseLevel = 0;
      g_states[i].vetoRemSec   = 0;
      g_states[i].propWaitSec  = 0;
      g_states[i].nextEventSec = -1;
      g_states[i].nextEventAt  = 0;
      g_states[i].propHoldUntil = 0;
      g_states[i].surpriseZ    = 0.0;
      g_prevStatus[i]          = "";
      g_delWindowGmt[i]        = 0;
      g_delCountInMin[i]       = 0;
      g_delCapWarned[i]        = false;
   }

   if(MQLInfoInteger(MQL_TESTER)) {
      Print("ForexNewsRadar PropShield: Strategy Tester detected - live WebRequest bypassed.");
      return(INIT_SUCCEEDED);
   }

   // Exact 64-bit Multi-Chart Singleton Guard + synchronous lease write in OnInit (zero 100ms dual-chart race)
   if(FNR_IsAnotherHubOwnerAlive()) {
      g_isHubOwner = false;
      Print("ForexNewsRadar PropShield: Another Master Hub instance is already active. Standing down on chart ",
            ChartID(), " (attach PropShield.mq5 to ONE chart only).");
      return(INIT_SUCCEEDED);
   }

   g_isHubOwner = true;
   FNR_WriteExactOwnerLease(TimeGMT());

   // Non-blocking OnInit: 100ms initial poll, then 1s local tick (HTTP strictly once per g_pollSec = 10..30s)
   int sec = MathMin(30, MathMax(10, InpPollSeconds));
   g_pollSec = sec;
   g_fastInitArmed = true;
   if(!EventSetMillisecondTimer(100)) {
      g_fastInitArmed = false;
      if(!EventSetTimer(1)) {
         Print("ForexNewsRadar PropShield: Failed to arm timer - fail-closed active.");
         return(INIT_FAILED);
      }
      FNR_PollCompactMatrix();
      g_nextPollGmt = TimeGMT() + g_pollSec;
   }
   return(INIT_SUCCEEDED);
}

void OnTimer() {
   if(!g_isHubOwner) return;
   datetime nowGmt = TimeGMT();
   if(g_fastInitArmed) {
      g_fastInitArmed = false;
      EventKillTimer();
      EventSetTimer(1);
      FNR_PollCompactMatrix();
      g_nextPollGmt = TimeGMT() + g_pollSec;
      return;
   }
   if(g_nextPollGmt == 0 || nowGmt >= g_nextPollGmt || (g_nextPollGmt - nowGmt) > (g_pollSec + 15)) {
      FNR_PollCompactMatrix();
      g_nextPollGmt = TimeGMT() + g_pollSec;
      return;
   }
   // 1-second local precision tick: enforces T-5m local guard + live countdown HUD without extra HTTP load
   FNR_RunLocalTimerGuard();
   if(g_hasSyncedOnce) {
      if(!g_hubFailClosed) {
         for(int i = 0; i < 18; i++) {
            if(g_states[i].unlocked && (g_states[i].propWaitSec > 0 || g_states[i].vetoRemSec > 0)) {
               FNR_PublishGlobalVars(i);
            }
         }
      }
      FNR_RefreshAllOpenCharts();
   }
}

void OnTradeTransaction(
   const MqlTradeTransaction &trans,
   const MqlTradeRequest     &request,
   const MqlTradeResult      &result
) {
   if(!InpDeletePendingOnVeto || MQLInfoInteger(MQL_TESTER) || !g_isHubOwner) return;
   if(trans.type != TRADE_TRANSACTION_ORDER_ADD) return;
   if(!g_hasSyncedOnce) return;
   datetime nowGmt = TimeGMT();
   bool syncFresh = FNR_IsTimestampFresh(g_lastOkSyncGmt, nowGmt, 45);
   if(!syncFresh && !g_hubFailClosed) return;
   string canon = FNR_NormalizeSymbol(trans.symbol);
   int idx = FNR_FindPairIndex(canon);
   if(idx < 0) return;
   bool localHold = FNR_IsLocalEventWindowActive(g_states[idx].nextEventAt, nowGmt) ||
                    FNR_IsLocalPropHoldActive(g_states[idx].propHoldUntil, nowGmt);
   // Never delete normal pending orders on a quiet CLEAR day due to a single transient 502;
   // always protect immediately during live VETO/PRE_NEWS/prop-hold or local T-5m / active post-news propHoldUntil window.
   bool protectActive =
      (!g_hubFailClosed && !g_states[idx].stale && g_states[idx].unlocked && (!g_states[idx].propSafe || localHold)) ||
      (g_hubFailClosed && (g_states[idx].status == "PRE_NEWS" || g_states[idx].status == "VETO" || localHold));
   if(protectActive) {
      FNR_SweepPendingOrdersForPair(canon);
   }
}

void OnDeinit(const int reason) {
   EventKillTimer();
   if(!g_isHubOwner) return;
   FNR_ResetGlobalVarsFailClosed(true);
   if(FNR_IsThisChartOwner()) {
      if(GlobalVariableCheck("FNR_HUB_OWNER_HI"))    GlobalVariableDel("FNR_HUB_OWNER_HI");
      if(GlobalVariableCheck("FNR_HUB_OWNER_LO"))    GlobalVariableDel("FNR_HUB_OWNER_LO");
      if(GlobalVariableCheck("FNR_HUB_OWNER_CHART")) GlobalVariableDel("FNR_HUB_OWNER_CHART");
   }
   FNR_ClearAllOpenChartHuds();
}
//+------------------------------------------------------------------+
