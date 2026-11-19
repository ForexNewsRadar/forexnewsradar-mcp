//+------------------------------------------------------------------+
//|                                   ForexNewsRadar_PropShield.mq5  |
//|                          ForexNewsRadar (https://forexnewsradar.com)
//|      Zero-DLL Multi-Chart Prop-Firm News Shield & Master Hub EA  |
//+------------------------------------------------------------------+
#property copyright   "ForexNewsRadar (forexnewsradar.com)"
#property link        "https://forexnewsradar.com"
#property version     "4.65"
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
   string symbol;
   bool   unlocked;
   bool   stale;
   bool   propSafe;
   bool   safeToTrade;
   string status;
   string vetoReason;
   int    propWaitSec;
   int    nextEventSec;
};

PairShieldState g_states[18];
string          g_prevStatus[18];
datetime        g_delWindowGmt[18];
int             g_delCountInMin[18];
bool            g_delCapWarned[18];
bool            g_hasSyncedOnce = false;
int             g_lastHttpCode  = 0;
datetime        g_lastOkSyncGmt = 0;

string FNR_NormalizeSymbol(const string rawSym) {
   string up = rawSym;
   StringToUpper(up);
   string letters = "";
   int n = StringLen(up);
   for(int i = 0; i < n; i++) {
      ushort ch = StringGetCharacter(up, i);
      if(ch >= 'A' && ch <= 'Z') {
         letters += ShortToString(ch);
         if(StringLen(letters) == 6) break;
      }
   }
   for(int k = 0; k < 18; k++) {
      if(letters == G_CANONICAL_PAIRS[k]) return G_CANONICAL_PAIRS[k];
      if(StringFind(up, G_CANONICAL_PAIRS[k]) >= 0) return G_CANONICAL_PAIRS[k];
   }
   if(StringFind(up, "GOLD") >= 0)   return "XAUUSD";
   if(StringFind(up, "SILVER") >= 0) return "XAGUSD";
   return "";
}

int FNR_FindPairIndex(const string canonicalSym) {
   for(int i = 0; i < 18; i++) {
      if(G_CANONICAL_PAIRS[i] == canonicalSym) return i;
   }
   return -1;
}

string FNR_ExtractStringField(const string segment, const string key) {
   string needle = "\"" + key + "\":\"";
   int p = StringFind(segment, needle);
   if(p < 0) return "";
   int start = p + StringLen(needle);
   int end = StringFind(segment, "\"", start);
   if(end < 0) return "";
   return StringSubstr(segment, start, end - start);
}

int FNR_ExtractIntField(const string segment, const string key, const int fallbackVal) {
   string needle = "\"" + key + "\":";
   int p = StringFind(segment, needle);
   if(p < 0) return fallbackVal;
   int cur = p + StringLen(needle);
   if(StringSubstr(segment, cur, 4) == "null") return fallbackVal;
   string numStr = "";
   int len = StringLen(segment);
   while(cur < len) {
      ushort ch = StringGetCharacter(segment, cur);
      if((ch >= '0' && ch <= '9') || ch == '-') {
         numStr += ShortToString(ch);
         cur++;
      } else {
         break;
      }
   }
   if(StringLen(numStr) == 0) return fallbackVal;
   return (int)StringToInteger(numStr);
}

bool FNR_ExtractBoolField(const string segment, const string key, const bool fallbackVal) {
   string needle = "\"" + key + "\":";
   int p = StringFind(segment, needle);
   if(p < 0) return fallbackVal;
   int cur = p + StringLen(needle);
   if(StringSubstr(segment, cur, 4) == "true")  return true;
   if(StringSubstr(segment, cur, 5) == "false") return false;
   return fallbackVal;
}

void FNR_PublishGlobalVars(const int idx) {
   string sym = g_states[idx].symbol;
   string gvSafe   = "FNR_PROP_SAFE_" + sym;
   string gvWait   = "FNR_WAIT_SEC_" + sym;
   string gvBias   = "FNR_BIAS_" + sym;
   string gvUnlock = "FNR_UNLOCKED_" + sym;

   if(!GlobalVariableCheck(gvSafe))   GlobalVariableTemp(gvSafe);
   if(!GlobalVariableCheck(gvWait))   GlobalVariableTemp(gvWait);
   if(!GlobalVariableCheck(gvBias))   GlobalVariableTemp(gvBias);
   if(!GlobalVariableCheck(gvUnlock)) GlobalVariableTemp(gvUnlock);

   double safeVal = (g_states[idx].unlocked && !g_states[idx].stale && g_states[idx].propSafe) ? 1.0 : 0.0;
   double biasVal = 0.0;
   if(g_states[idx].status == "BUY")  biasVal = 1.0;
   if(g_states[idx].status == "SELL") biasVal = -1.0;

   GlobalVariableSet(gvSafe, safeVal);
   GlobalVariableSet(gvWait, (double)g_states[idx].propWaitSec);
   GlobalVariableSet(gvBias, biasVal);
   GlobalVariableSet(gvUnlock, g_states[idx].unlocked ? 1.0 : 0.0);
}

void FNR_SweepPendingOrdersForPair(const string canonicalSym) {
   if(!InpDeletePendingOnVeto) return;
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
         if(trade.OrderDelete(ticket)) {
            g_delCountInMin[pairIdx]++;
            Print("ForexNewsRadar PropShield: Deleted pending order #", ticket, " on ", ordSym,
                  " due to active VETO/PRE_NEWS (", g_delCountInMin[pairIdx], "/", maxPerMin, " this min).");
            if(g_delCountInMin[pairIdx] >= maxPerMin && !g_delCapWarned[pairIdx]) {
               g_delCapWarned[pairIdx] = true;
               string capMsg = "ForexNewsRadar PropShield [" + canonicalSym + "]: Reached " +
                               IntegerToString(maxPerMin) + "/min OrderDelete cap — pausing 60s to prevent prop-firm Server Hyperactivity ban.";
               Print(capMsg);
               if(InpSendMobilePush) SendNotification(capMsg);
               if(InpPopupAlert)     Alert(capMsg);
            }
         }
      }
   }
}

void FNR_RenderHudOnChart(const long chartId) {
   string rawSym = ChartSymbol(chartId);
   string canon  = FNR_NormalizeSymbol(rawSym);
   string objMain = "FNR_HUD_MAIN";
   string objSub  = "FNR_HUD_SUB";

   if(canon == "") {
      ObjectDelete(chartId, objMain);
      ObjectDelete(chartId, objSub);
      return;
   }

   int idx = FNR_FindPairIndex(canon);
   if(idx < 0) return;

   string line1 = "";
   string line2 = "";
   color  col1  = clrSilver;
   color  col2  = clrGray;

   if(g_lastHttpCode == -1) {
      line1 = "FNR SHIELD: WEBREQUEST BLOCKED (ERR 4014)";
      line2 = "Whitelist " + InpBaseUrl + " in Tools -> Options -> Expert Advisors";
      col1  = clrOrangeRed;
   } else if(!g_hasSyncedOnce || g_lastHttpCode != 200) {
      line1 = "FNR SHIELD: SYNCING (" + IntegerToString(g_lastHttpCode) + ")";
      line2 = "Fail-Closed Hold Active · Checking " + InpBaseUrl;
      col1  = clrGoldenrod;
   } else if(!g_states[idx].unlocked) {
      line1 = "FNR SHIELD: " + canon + " PRO GATE (402 LOCKED)";
      string nextTxt = (g_states[idx].nextEventSec > 0)
         ? ("Next News in " + IntegerToString((int)MathCeil(g_states[idx].nextEventSec / 60.0)) + "m · ")
         : "";
      line2 = nextTxt + "Unlock All 18 Pairs ($29) -> forexnewsradar.com";
      col1  = clrGold;
   } else if(g_states[idx].stale) {
      line1 = "FNR SHIELD: HEARTBEAT STALE · HOLD";
      line2 = "Fail-closed protection active until live wire resumes";
      col1  = clrOrangeRed;
   } else if(!g_states[idx].propSafe) {
      string reason = "";
      if(g_states[idx].status == "PRE_NEWS") {
         reason = "T-5m PRE-NEWS SHIELD";
      } else if(g_states[idx].vetoReason != "") {
         reason = "VETO · " + g_states[idx].vetoReason;
      } else {
         reason = "PROP 5m HOLD (" + g_states[idx].status + ")";
      }
      line1 = "DO NOT TRADE · " + reason;
      line2 = "Prop Hold: " + IntegerToString(g_states[idx].propWaitSec) + "s remaining · Safe=FALSE";
      col1  = clrOrangeRed;
   } else if(g_states[idx].status == "BUY") {
      line1 = "FNR RADAR: BUY / LONG BIAS (" + canon + ")";
      line2 = "Prop Window Clear · Safe=TRUE · 15s Sync";
      col1  = clrMediumSeaGreen;
   } else if(g_states[idx].status == "SELL") {
      line1 = "FNR RADAR: SELL / SHORT BIAS (" + canon + ")";
      line2 = "Prop Window Clear · Safe=TRUE · 15s Sync";
      col1  = clrTomato;
   } else {
      line1 = "FNR SHIELD: CLEAR · PROP SAFE (" + canon + ")";
      string nextInfo = (g_states[idx].nextEventSec > 0)
         ? ("Next Tier-1 Catalyst in " + IntegerToString((int)MathCeil(g_states[idx].nextEventSec / 60.0)) + "m")
         : "T-5m Pre-News & Whipsaw VETO Armed";
      line2 = nextInfo;
      col1  = clrMediumSeaGreen;
   }

   if(ObjectFind(chartId, objMain) < 0) {
      ObjectCreate(chartId, objMain, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(chartId, objMain, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(chartId, objMain, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
      ObjectSetInteger(chartId, objMain, OBJPROP_XDISTANCE, 14);
      ObjectSetInteger(chartId, objMain, OBJPROP_YDISTANCE, 18);
      ObjectSetString(chartId, objMain, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(chartId, objMain, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(chartId, objMain, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(chartId, objMain, OBJPROP_HIDDEN, true);
   }
   ObjectSetString(chartId, objMain, OBJPROP_TEXT, line1);
   ObjectSetInteger(chartId, objMain, OBJPROP_COLOR, col1);

   if(ObjectFind(chartId, objSub) < 0) {
      ObjectCreate(chartId, objSub, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(chartId, objSub, OBJPROP_CORNER, CORNER_RIGHT_UPPER);
      ObjectSetInteger(chartId, objSub, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
      ObjectSetInteger(chartId, objSub, OBJPROP_XDISTANCE, 14);
      ObjectSetInteger(chartId, objSub, OBJPROP_YDISTANCE, 35);
      ObjectSetString(chartId, objSub, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(chartId, objSub, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(chartId, objSub, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(chartId, objSub, OBJPROP_HIDDEN, true);
   }
   ObjectSetString(chartId, objSub, OBJPROP_TEXT, line2);
   ObjectSetInteger(chartId, objSub, OBJPROP_COLOR, col2);
   ChartRedraw(chartId);
}

void FNR_RefreshAllOpenCharts() {
   if(!InpDrawCrossChartHud) return;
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

void FNR_ResetGlobalVarsFailClosed() {
   for(int i = 0; i < 18; i++) {
      string sym = G_CANONICAL_PAIRS[i];
      string gvSafe = "FNR_PROP_SAFE_" + sym;
      if(!GlobalVariableCheck(gvSafe)) GlobalVariableTemp(gvSafe);
      GlobalVariableSet(gvSafe, 0.0);
   }
   if(GlobalVariableCheck("FNR_HEARTBEAT_TS")) {
      GlobalVariableDel("FNR_HEARTBEAT_TS");
   }
}

void FNR_PollCompactMatrix() {
   if(MQLInfoInteger(MQL_TESTER)) return;

   string cleanBase = FNR_CleanBaseUrl();
   string url = cleanBase + "/api/v1/pairs?compact=1";
   string headers = "Accept: application/json\r\n";
   string cleanKey = InpApiKey;
   StringTrimLeft(cleanKey);
   StringTrimRight(cleanKey);
   if(StringLen(cleanKey) > 10) {
      headers += "Authorization: Bearer " + cleanKey + "\r\n";
   }

   char post[], result[];
   string resHeaders = "";
   ResetLastError();
   int code = WebRequest("GET", url, headers, 5000, post, result, resHeaders);
   g_lastHttpCode = code;

   if(code != 200) {
      if(code == -1) {
         Print("ForexNewsRadar PropShield: WebRequest error ", GetLastError(),
               ". Add ", cleanBase, " to Tools -> Options -> Expert Advisors -> Allow WebRequest.");
      }
      if(code == 401 || code == 403 || !g_hasSyncedOnce || (g_lastOkSyncGmt > 0 && (TimeGMT() - g_lastOkSyncGmt) > 45)) {
         for(int k = 0; k < 18; k++) {
            g_states[k].propSafe    = false;
            g_states[k].safeToTrade = false;
            if(code == 401 || code == 403) g_states[k].unlocked = (k == 0);
         }
         FNR_ResetGlobalVarsFailClosed();
      }
      FNR_RefreshAllOpenCharts();
      return;
   }

   string json = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   bool feedStale = (StringFind(json, "\"stale\":true") >= 0);

   for(int i = 0; i < 18; i++) {
      string sym = G_CANONICAL_PAIRS[i];
      string anchor = "\"symbol\":\"" + sym + "\"";
      int pos = StringFind(json, anchor);
      if(pos < 0) continue;

      int nextRank = StringFind(json, "\"rank\":", pos + 10);
      int segLen = (nextRank > pos) ? (nextRank - pos) : (StringLen(json) - pos);
      string seg = StringSubstr(json, pos, segLen);

      g_states[i].symbol   = sym;
      g_states[i].stale    = feedStale;
      g_states[i].unlocked = FNR_ExtractBoolField(seg, "unlocked", sym == "EURUSD");

      if(!g_states[i].unlocked) {
         g_states[i].propSafe     = false;
         g_states[i].safeToTrade  = false;
         g_states[i].status       = "LOCKED";
         g_states[i].vetoReason   = "";
         g_states[i].propWaitSec  = 0;
         g_states[i].nextEventSec = FNR_ExtractIntField(seg, "next_event_sec", -1);
      } else {
         g_states[i].status       = FNR_ExtractStringField(seg, "status");
         g_states[i].vetoReason   = FNR_ExtractStringField(seg, "veto_reason");
         g_states[i].propSafe     = FNR_ExtractBoolField(seg, "prop_safe_to_trade", false);
         g_states[i].safeToTrade  = FNR_ExtractBoolField(seg, "safe_to_trade", false);
         g_states[i].propWaitSec  = FNR_ExtractIntField(seg, "prop_wait_sec",
                                      FNR_ExtractIntField(seg, "veto_remaining_sec", 0));
         g_states[i].nextEventSec = FNR_ExtractIntField(seg, "next_event_sec", -1);

         if(!g_states[i].stale && !g_states[i].propSafe) {
            FNR_SweepPendingOrdersForPair(sym);
         }

         if(g_hasSyncedOnce && g_states[i].status != g_prevStatus[i]) {
            if(g_states[i].status == "PRE_NEWS" || g_states[i].status == "VETO") {
               string msg = "ForexNewsRadar [" + sym + "]: " + g_states[i].status +
                            (g_states[i].vetoReason != "" ? (" (" + g_states[i].vetoReason + ")") : "") +
                            " — Prop Hold " + IntegerToString(g_states[i].propWaitSec) + "s";
               if(InpSendMobilePush) SendNotification(msg);
               if(InpPopupAlert)     Alert(msg);
            }
         }
         g_prevStatus[i] = g_states[i].status;
      }

      FNR_PublishGlobalVars(i);
   }

   g_lastOkSyncGmt = TimeGMT();
   if(!GlobalVariableCheck("FNR_HEARTBEAT_TS")) GlobalVariableTemp("FNR_HEARTBEAT_TS");
   GlobalVariableSet("FNR_HEARTBEAT_TS", (double)g_lastOkSyncGmt);
   g_hasSyncedOnce = true;
   FNR_RefreshAllOpenCharts();
}

int OnInit() {
   g_hasSyncedOnce = false;
   g_lastOkSyncGmt = 0;
   for(int i = 0; i < 18; i++) {
      g_states[i].symbol       = G_CANONICAL_PAIRS[i];
      g_states[i].unlocked     = (i == 0);
      g_states[i].stale        = false;
      g_states[i].propSafe     = false;
      g_states[i].safeToTrade  = false;
      g_states[i].status       = "INIT";
      g_states[i].vetoReason   = "";
      g_states[i].propWaitSec  = 0;
      g_states[i].nextEventSec = -1;
      g_prevStatus[i]          = "";
      g_delWindowGmt[i]        = 0;
      g_delCountInMin[i]       = 0;
      g_delCapWarned[i]        = false;
   }

   if(MQLInfoInteger(MQL_TESTER)) {
      Print("ForexNewsRadar PropShield: Strategy Tester detected — live WebRequest bypassed.");
      return(INIT_SUCCEEDED);
   }

   int sec = MathMax(10, InpPollSeconds);
   EventSetTimer(sec);
   FNR_PollCompactMatrix();
   return(INIT_SUCCEEDED);
}

void OnTimer() {
   FNR_PollCompactMatrix();
}

void OnTradeTransaction(
   const MqlTradeTransaction &trans,
   const MqlTradeRequest     &request,
   const MqlTradeResult      &result
) {
   if(!InpDeletePendingOnVeto || MQLInfoInteger(MQL_TESTER)) return;
   if(trans.type != TRADE_TRANSACTION_ORDER_ADD) return;
   string canon = FNR_NormalizeSymbol(trans.symbol);
   int idx = FNR_FindPairIndex(canon);
   if(idx >= 0 && g_states[idx].unlocked && !g_states[idx].stale && !g_states[idx].propSafe) {
      FNR_SweepPendingOrdersForPair(canon);
   }
}

void OnDeinit(const int reason) {
   EventKillTimer();
   FNR_ResetGlobalVarsFailClosed();
   FNR_ClearAllOpenChartHuds();
}
//+------------------------------------------------------------------+
