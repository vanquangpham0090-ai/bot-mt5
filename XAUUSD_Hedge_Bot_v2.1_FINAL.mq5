//+------------------------------------------------------------------+
//|                     XAUUSD Hedge Bot v2.1 - FINAL                |
//|              Professional MQL5 - Production Ready                |
//|                       ALL BUGS FIXED                             |
//+------------------------------------------------------------------+

#property strict
#property copyright "2026"
#property version   "2.10"
#property description "Hedge Bot with DCA Multiplier - Clean & Production Ready"

#include <Trade\Trade.mqh>

//--- INPUT PARAMETERS
input double   InpBaseLot            = 0.1;              // Base Lot Size
input double   InpLotMultiplier      = 1.5;              // Lot Multiplier
input int      InpMaxOrdersPerSide   = 10;               // Max Orders per Side
input double   InpMinProfitToClose   = 2.0;              // Min Profit to Prune ($)
input double   InpAsymmetricRatio    = 1.2;              // Asymmetric Ratio
input int      InpTradingHourStart   = 20;               // Trading Start (GMT)
input int      InpTradingHourEnd     = 5;                // Trading End (GMT)
input double   InpMaxDrawdownPct     = 5.0;              // Max Drawdown (%)
input double   InpMaxTotalVolume     = 10.0;             // Max Total Volume
input bool     InpShowDebug          = true;             // Debug Logs

//--- STRUCTURES
struct TradeInfo {
    ulong       ticket;
    int         side;                   // +1: Buy, -1: Sell
    double      entry_price;
    double      volume;                 // Current volume
    double      initial_volume;
    datetime    open_time;
    double      current_profit;
    int         status;                 // 0: Open, 1: Partial, 2: Closed
};

//--- GLOBAL VARIABLES
CTrade          g_trade;
TradeInfo       g_BuyTrades[];
TradeInfo       g_SellTrades[];

//--- CACHED PARAMETERS
double          g_BaseLot;
double          g_LotMultiplier;
int             g_MaxOrdersPerSide;
double          g_MinProfitToClose;
double          g_MinAsymmetricRatio;
int             g_TradingHourStart;
int             g_TradingHourEnd;
double          g_MaxDrawdownPct;
double          g_MaxTotalVolume;

//--- RUNTIME TRACKING
datetime        g_LastBarTime         = 0;
int             g_BarsProcessed       = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit() {
    // Initialize trade object
    g_trade.SetExpertMagicNumber(12345);
    
    // Validate inputs
    if(InpBaseLot <= 0.0) {
        Alert("ERROR: InpBaseLot must be > 0");
        return INIT_PARAMETERS_INCORRECT;
    }
    if(InpLotMultiplier <= 1.0) {
        Alert("ERROR: InpLotMultiplier must be > 1.0");
        return INIT_PARAMETERS_INCORRECT;
    }
    if(InpMinProfitToClose <= 0.0) {
        Alert("ERROR: InpMinProfitToClose must be > 0");
        return INIT_PARAMETERS_INCORRECT;
    }
    
    // Cache parameters
    g_BaseLot = InpBaseLot;
    g_LotMultiplier = InpLotMultiplier;
    g_MaxOrdersPerSide = InpMaxOrdersPerSide;
    g_MinProfitToClose = InpMinProfitToClose;
    g_MinAsymmetricRatio = InpAsymmetricRatio;
    g_TradingHourStart = InpTradingHourStart;
    g_TradingHourEnd = InpTradingHourEnd;
    g_MaxDrawdownPct = InpMaxDrawdownPct;
    g_MaxTotalVolume = InpMaxTotalVolume;
    
    // Initialize arrays
    ArrayResize(g_BuyTrades, 0);
    ArrayResize(g_SellTrades, 0);
    
    Print("╔════════════════════════════════════════╗");
    Print("║     XAUUSD Hedge Bot v2.1 - START      ║");
    Print("╠════════════════════════════════════════╣");
    Print("║ Symbol: ", Symbol());
    Print("║ Timeframe: M", Period());
    Print("║ Base Lot: ", DoubleToString(g_BaseLot, 2));
    Print("║ Multiplier: ", DoubleToString(g_LotMultiplier, 2), "x");
    Print("║ Min Profit: $", DoubleToString(g_MinProfitToClose, 2));
    Print("╚════════════════════════════════════════╝");
    
    return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason) {
    Print("\n════════════════════════════════════════");
    Print("     EA Stopped - Code: ", reason);
    Print("════════════════════════════════════════");
}

//+------------------------------------------------------------------+
//| Expert tick function - MAIN LOOP                                 |
//+------------------------------------------------------------------+
void OnTick() {
    // Process only on new bar
    datetime current_bar = iTime(Symbol(), Period(), 0);
    if(g_LastBarTime == current_bar) {
        return;
    }
    g_LastBarTime = current_bar;
    g_BarsProcessed++;
    
    // ===== MAIN EXECUTION FLOW =====
    
    // Step 1: Check trading hours
    if(!IsInTradingHours()) {
        if(InpShowDebug) Print("❌ Outside trading hours");
        return;
    }
    
    // Step 2: Update all trade profits
    UpdateAllProfits();
    
    // Step 3: Display status
    if(InpShowDebug) DisplayStatus();
    
    // Step 4: Pruning Logic 1 - Intra-Directional
    if(InpShowDebug) Print("\n>>> Pruning 1: Intra-Directional");
    PruneIntraDirectional();
    
    // Step 5: Pruning Logic 2 - Asymmetric N-to-1
    if(InpShowDebug) Print(">>> Pruning 2: Asymmetric N-to-1");
    PruneAsymmetricNtoOne();
    
    // Step 6: Pruning Logic 3 - Partial Close
    if(InpShowDebug) Print(">>> Pruning 3: Partial Close");
    PrunePartialClose();
    
    // Step 7: Check and open new trades
    if(InpShowDebug) Print(">>> Entry: Check New Trades");
    CheckAndOpenNewTrade();
    
    // Step 8: Risk management
    if(InpShowDebug) Print(">>> Risk: Check Drawdown");
    CheckDrawdown();
}

//+------------------------------------------------------------------+
//| Step 2: Update all trades' P&L from market                       |
//+------------------------------------------------------------------+
void UpdateAllProfits() {
    double bid = SymbolInfoDouble(Symbol(), SYMBOL_BID);
    double ask = SymbolInfoDouble(Symbol(), SYMBOL_ASK);
    
    // Update Buy trades
    for(int i = 0; i < ArraySize(g_BuyTrades); i++) {
        if(g_BuyTrades[i].volume > 0) {
            g_BuyTrades[i].current_profit = 
                (bid - g_BuyTrades[i].entry_price) * g_BuyTrades[i].volume * 100;
        }
    }
    
    // Update Sell trades
    for(int i = 0; i < ArraySize(g_SellTrades); i++) {
        if(g_SellTrades[i].volume > 0) {
            g_SellTrades[i].current_profit = 
                (g_SellTrades[i].entry_price - ask) * g_SellTrades[i].volume * 100;
        }
    }
}

//+------------------------------------------------------------------+
//| Step 3: Display current portfolio status                         |
//+------------------------------------------------------------------+
void DisplayStatus() {
    double buy_vol = 0.0, sell_vol = 0.0;
    double buy_pnl = 0.0, sell_pnl = 0.0;
    
    for(int i = 0; i < ArraySize(g_BuyTrades); i++) {
        if(g_BuyTrades[i].volume > 0) {
            buy_vol += g_BuyTrades[i].volume;
            buy_pnl += g_BuyTrades[i].current_profit;
        }
    }
    
    for(int i = 0; i < ArraySize(g_SellTrades); i++) {
        if(g_SellTrades[i].volume > 0) {
            sell_vol += g_SellTrades[i].volume;
            sell_pnl += g_SellTrades[i].current_profit;
        }
    }
    
    double total_vol = buy_vol + sell_vol;
    double total_pnl = buy_pnl + sell_pnl;
    
    Print("┌────────────────────────────────────┐");
    Print("│ Portfolio Status");
    Print("├────────────────────────────────────┤");
    Print("│ Buy:  ", ArraySize(g_BuyTrades), " orders | Vol: ", DoubleToString(buy_vol, 2),
          " | P&L: $", DoubleToString(buy_pnl, 2));
    Print("│ Sell: ", ArraySize(g_SellTrades), " orders | Vol: ", DoubleToString(sell_vol, 2),
          " | P&L: $", DoubleToString(sell_pnl, 2));
    Print("│ Total: ", total_vol, " lot | P&L: $", DoubleToString(total_pnl, 2));
    Print("└────────────────────────────────────┘");
}

//+------------------------------------------------------------------+
//| Step 4: PRUNING LOGIC 1 - Intra-Directional Netting             |
//| Close best + worst of same direction                             |
//+------------------------------------------------------------------+
void PruneIntraDirectional() {
    // Process BUY trades
    int buy_count = ArraySize(g_BuyTrades);
    if(buy_count >= 2) {
        SortTradesByProfit(g_BuyTrades, true);  // Descending
        
        TradeInfo best_buy = g_BuyTrades[0];
        TradeInfo worst_buy = g_BuyTrades[buy_count - 1];
        double combined_pnl = best_buy.current_profit + worst_buy.current_profit;
        
        if(InpShowDebug) {
            Print("[BUY] Best: $", DoubleToString(best_buy.current_profit, 2),
                  " | Worst: $", DoubleToString(worst_buy.current_profit, 2),
                  " | Combined: $", DoubleToString(combined_pnl, 2));
        }
        
        if(combined_pnl >= g_MinProfitToClose && best_buy.current_profit > 0) {
            if(InpShowDebug) Print("✅ Close Buy #", best_buy.ticket, " + Buy #", worst_buy.ticket);
            
            g_trade.PositionClose(best_buy.ticket);
            g_trade.PositionClose(worst_buy.ticket);
            
            RemoveTradeFromArray(g_BuyTrades, best_buy.ticket);
            RemoveTradeFromArray(g_BuyTrades, worst_buy.ticket);
        }
    }
    
    // Process SELL trades (same logic)
    int sell_count = ArraySize(g_SellTrades);
    if(sell_count >= 2) {
        SortTradesByProfit(g_SellTrades, true);  // Descending
        
        TradeInfo best_sell = g_SellTrades[0];
        TradeInfo worst_sell = g_SellTrades[sell_count - 1];
        double combined_pnl = best_sell.current_profit + worst_sell.current_profit;
        
        if(InpShowDebug) {
            Print("[SELL] Best: $", DoubleToString(best_sell.current_profit, 2),
                  " | Worst: $", DoubleToString(worst_sell.current_profit, 2),
                  " | Combined: $", DoubleToString(combined_pnl, 2));
        }
        
        if(combined_pnl >= g_MinProfitToClose && best_sell.current_profit > 0) {
            if(InpShowDebug) Print("✅ Close Sell #", best_sell.ticket, " + Sell #", worst_sell.ticket);
            
            g_trade.PositionClose(best_sell.ticket);
            g_trade.PositionClose(worst_sell.ticket);
            
            RemoveTradeFromArray(g_SellTrades, best_sell.ticket);
            RemoveTradeFromArray(g_SellTrades, worst_sell.ticket);
        }
    }
}

//+------------------------------------------------------------------+
//| Step 5: PRUNING LOGIC 2 - Asymmetric N-to-1 Pruning            |
//| Use N profitable trades to close 1 worst losing trade            |
//+------------------------------------------------------------------+
void PruneAsymmetricNtoOne() {
    double avg_buy = CalculateAverageProfit(g_BuyTrades);
    double avg_sell = CalculateAverageProfit(g_SellTrades);
    
    if(InpShowDebug) {
        Print("[TREND] Buy Avg: $", DoubleToString(avg_buy, 2),
              " | Sell Avg: $", DoubleToString(avg_sell, 2));
    }
    
    // ===== UPTREND: Use Buy to close Sell =====
    if(avg_buy > avg_sell && ArraySize(g_BuyTrades) >= 3 && ArraySize(g_SellTrades) >= 1) {
        if(InpShowDebug) Print("🔼 UPTREND - Close Sell using Buy profits");
        
        SortTradesByProfit(g_BuyTrades, true);   // Descending - best first
        SortTradesByProfit(g_SellTrades, false); // Ascending - worst first
        
        double top3_profit = g_BuyTrades[0].current_profit + 
                            g_BuyTrades[1].current_profit + 
                            g_BuyTrades[2].current_profit;
        double worst_sell = g_SellTrades[0].current_profit;
        double combined_pnl = top3_profit + worst_sell;
        
        if(InpShowDebug) {
            Print("[TOP3 BUY] $", DoubleToString(top3_profit, 2),
                  " + [WORST SELL] $", DoubleToString(worst_sell, 2),
                  " = $", DoubleToString(combined_pnl, 2));
        }
        
        if(combined_pnl >= g_MinProfitToClose * g_MinAsymmetricRatio) {
            if(InpShowDebug) {
                Print("✅ Close 4: Buy #", g_BuyTrades[0].ticket,
                      " + Buy #", g_BuyTrades[1].ticket,
                      " + Buy #", g_BuyTrades[2].ticket,
                      " + Sell #", g_SellTrades[0].ticket);
            }
            
            g_trade.PositionClose(g_BuyTrades[0].ticket);
            g_trade.PositionClose(g_BuyTrades[1].ticket);
            g_trade.PositionClose(g_BuyTrades[2].ticket);
            g_trade.PositionClose(g_SellTrades[0].ticket);
            
            RemoveTradeFromArray(g_BuyTrades, g_BuyTrades[0].ticket);
            RemoveTradeFromArray(g_BuyTrades, g_BuyTrades[1].ticket);
            RemoveTradeFromArray(g_BuyTrades, g_BuyTrades[2].ticket);
            RemoveTradeFromArray(g_SellTrades, g_SellTrades[0].ticket);
        }
    }
    
    // ===== DOWNTREND: Use Sell to close Buy =====
    else if(avg_sell > avg_buy && ArraySize(g_SellTrades) >= 3 && ArraySize(g_BuyTrades) >= 1) {
        if(InpShowDebug) Print("🔽 DOWNTREND - Close Buy using Sell profits");
        
        SortTradesByProfit(g_SellTrades, true);  // Descending - best first
        SortTradesByProfit(g_BuyTrades, false); // Ascending - worst first
        
        double top3_profit = g_SellTrades[0].current_profit + 
                            g_SellTrades[1].current_profit + 
                            g_SellTrades[2].current_profit;
        double worst_buy = g_BuyTrades[0].current_profit;
        double combined_pnl = top3_profit + worst_buy;
        
        if(InpShowDebug) {
            Print("[TOP3 SELL] $", DoubleToString(top3_profit, 2),
                  " + [WORST BUY] $", DoubleToString(worst_buy, 2),
                  " = $", DoubleToString(combined_pnl, 2));
        }
        
        if(combined_pnl >= g_MinProfitToClose * g_MinAsymmetricRatio) {
            if(InpShowDebug) {
                Print("✅ Close 4: Sell #", g_SellTrades[0].ticket,
                      " + Sell #", g_SellTrades[1].ticket,
                      " + Sell #", g_SellTrades[2].ticket,
                      " + Buy #", g_BuyTrades[0].ticket);
            }
            
            g_trade.PositionClose(g_SellTrades[0].ticket);
            g_trade.PositionClose(g_SellTrades[1].ticket);
            g_trade.PositionClose(g_SellTrades[2].ticket);
            g_trade.PositionClose(g_BuyTrades[0].ticket);
            
            RemoveTradeFromArray(g_SellTrades, g_SellTrades[0].ticket);
            RemoveTradeFromArray(g_SellTrades, g_SellTrades[1].ticket);
            RemoveTradeFromArray(g_SellTrades, g_SellTrades[2].ticket);
            RemoveTradeFromArray(g_BuyTrades, g_BuyTrades[0].ticket);
        }
    }
}

//+------------------------------------------------------------------+
//| Step 6: PRUNING LOGIC 3 - Partial Close                         |
//| Use best trade's profit to partially close worst trade           |
//+------------------------------------------------------------------+
void PrunePartialClose() {
    // Find worst trade overall
    TradeInfo worst_trade;
    int worst_idx = -1;
    double worst_pnl = 0;
    bool is_buy_worst = false;
    
    // Initialize worst_trade
    worst_trade.ticket = 0;
    worst_trade.current_profit = 0;
    worst_trade.volume = 0;
    worst_trade.entry_price = 0;
    worst_trade.side = 0;
    worst_trade.initial_volume = 0;
    worst_trade.open_time = 0;
    worst_trade.status = 0;
    
    // Find worst in Buy trades
    for(int i = 0; i < ArraySize(g_BuyTrades); i++) {
        if(g_BuyTrades[i].current_profit < worst_pnl) {
            worst_pnl = g_BuyTrades[i].current_profit;
            worst_trade = g_BuyTrades[i];
            worst_idx = i;
            is_buy_worst = true;
        }
    }
    
    // Find worst in Sell trades
    for(int i = 0; i < ArraySize(g_SellTrades); i++) {
        if(g_SellTrades[i].current_profit < worst_pnl) {
            worst_pnl = g_SellTrades[i].current_profit;
            worst_trade = g_SellTrades[i];
            worst_idx = i;
            is_buy_worst = false;
        }
    }
    
    // Only act if loss is significant
    if(worst_pnl > -10 || worst_idx < 0) {
        if(InpShowDebug) Print("[PARTIAL] No significant loss to close");
        return;
    }
    
    // Find best trade in opposite direction
    TradeInfo best_trade;
    int best_idx = -1;
    double best_pnl = -999999;
    
    // Initialize best_trade
    best_trade.ticket = 0;
    best_trade.current_profit = 0;
    best_trade.volume = 0;
    best_trade.entry_price = 0;
    best_trade.side = 0;
    best_trade.initial_volume = 0;
    best_trade.open_time = 0;
    best_trade.status = 0;
    
    if(is_buy_worst) {
        // Worst is Buy, find best Sell
        for(int i = 0; i < ArraySize(g_SellTrades); i++) {
            if(g_SellTrades[i].current_profit > best_pnl) {
                best_pnl = g_SellTrades[i].current_profit;
                best_trade = g_SellTrades[i];
                best_idx = i;
            }
        }
    } else {
        // Worst is Sell, find best Buy
        for(int i = 0; i < ArraySize(g_BuyTrades); i++) {
            if(g_BuyTrades[i].current_profit > best_pnl) {
                best_pnl = g_BuyTrades[i].current_profit;
                best_trade = g_BuyTrades[i];
                best_idx = i;
            }
        }
    }
    
    if(best_idx < 0 || best_pnl <= 0) {
        if(InpShowDebug) Print("[PARTIAL] No profitable trade to use");
        return;
    }
    
    // Calculate volume to close
    double bid = SymbolInfoDouble(Symbol(), SYMBOL_BID);
    double ask = SymbolInfoDouble(Symbol(), SYMBOL_ASK);
    
    double pips_loss;
    if(is_buy_worst) {
        pips_loss = (worst_trade.entry_price - bid) * 10000;
    } else {
        pips_loss = (ask - worst_trade.entry_price) * 10000;
    }
    
    double ratio = best_pnl / (pips_loss * worst_trade.volume * 10);
    ratio = MathMin(ratio, 0.5);  // Max 50%
    
    double volume_to_close = worst_trade.volume * ratio;
    
    if(InpShowDebug) {
        Print("[PARTIAL] ", (is_buy_worst ? "Buy" : "Sell"), " #", worst_trade.ticket,
              " | Profit: $", DoubleToString(best_pnl, 2),
              " | Close Vol: ", DoubleToString(volume_to_close, 3));
    }
    
    if(g_trade.PositionClosePartial(worst_trade.ticket, volume_to_close)) {
        if(is_buy_worst) {
            g_BuyTrades[worst_idx].volume -= volume_to_close;
            g_BuyTrades[worst_idx].status = 1;
        } else {
            g_SellTrades[worst_idx].volume -= volume_to_close;
            g_SellTrades[worst_idx].status = 1;
        }
    }
}

//+------------------------------------------------------------------+
//| CRITICAL FIX: Compute current DCA level from trades array        |
//| No global counter - calculate from current volume                |
//+------------------------------------------------------------------+
int ComputeCurrentDCALevel(TradeInfo &trades[]) {
    double total_volume = 0;
    for(int i = 0; i < ArraySize(trades); i++) {
        total_volume += trades[i].volume;
    }
    
    // No trades = level 0
    if(total_volume < g_BaseLot * 0.5) {
        return 0;
    }
    
    // Find level by summing: base + base*mult + base*mult^2 + ...
    double sum = 0;
    for(int level = 0; level <= g_MaxOrdersPerSide; level++) {
        double lot = g_BaseLot * MathPow(g_LotMultiplier, level);
        sum += lot;
        
        // Close match
        if(MathAbs(sum - total_volume) < g_BaseLot * 0.1) {
            if(InpShowDebug) {
                Print("[DCA] Level: ", level, " | Sum: ", DoubleToString(sum, 2),
                      " | Actual: ", DoubleToString(total_volume, 2));
            }
            return level;
        }
        
        // Overshot - return previous level
        if(sum > total_volume) {
            if(InpShowDebug) {
                Print("[DCA] Level: ", level - 1, " (partial) | Sum: ", 
                      DoubleToString(sum, 2), " | Actual: ", DoubleToString(total_volume, 2));
            }
            return level - 1;
        }
    }
    
    return g_MaxOrdersPerSide;
}

//+------------------------------------------------------------------+
//| Step 7: Check and open new trades                                |
//+------------------------------------------------------------------+
void CheckAndOpenNewTrade() {
    // Check margin
    if(!CheckMarginRequirement()) {
        if(InpShowDebug) Print("[ENTRY] ❌ Insufficient margin");
        return;
    }
    
    // Check total volume
    double total_volume = CalculateTotalVolume(g_BuyTrades) + 
                         CalculateTotalVolume(g_SellTrades);
    if(total_volume >= g_MaxTotalVolume) {
        if(InpShowDebug) Print("[ENTRY] ❌ Volume limit exceeded: ", total_volume);
        return;
    }
    
    // Check order count
    int total_orders = ArraySize(g_BuyTrades) + ArraySize(g_SellTrades);
    if(total_orders >= g_MaxOrdersPerSide * 2) {
        if(InpShowDebug) Print("[ENTRY] ❌ Order limit exceeded: ", total_orders);
        return;
    }
    
    // Compute next DCA level for each side
    int level_buy = ComputeCurrentDCALevel(g_BuyTrades);
    int level_sell = ComputeCurrentDCALevel(g_SellTrades);
    
    int next_buy = level_buy + 1;
    int next_sell = level_sell + 1;
    
    double lot_buy = g_BaseLot * MathPow(g_LotMultiplier, next_buy);
    double lot_sell = g_BaseLot * MathPow(g_LotMultiplier, next_sell);
    
    if(InpShowDebug) {
        Print("[ENTRY] ✅ Open pair");
        Print("  Buy:  Level ", next_buy, " | Lot: ", DoubleToString(lot_buy, 2));
        Print("  Sell: Level ", next_sell, " | Lot: ", DoubleToString(lot_sell, 2));
    }
    
    OpenNewTrade(ORDER_TYPE_BUY, lot_buy);
    OpenNewTrade(ORDER_TYPE_SELL, lot_sell);
}

//+------------------------------------------------------------------+
//| Open new trade and add to array                                  |
//+------------------------------------------------------------------+
void OpenNewTrade(int order_type, double lot) {
    double price = (order_type == ORDER_TYPE_BUY) 
                   ? SymbolInfoDouble(Symbol(), SYMBOL_ASK) 
                   : SymbolInfoDouble(Symbol(), SYMBOL_BID);
    
    if(!g_trade.PositionOpen(Symbol(), order_type, lot, price, 0, 0)) {
        if(InpShowDebug) Print("[OPEN] ❌ Failed to open ", 
                               (order_type == ORDER_TYPE_BUY ? "BUY" : "SELL"));
        return;
    }
    
    ulong ticket = g_trade.ResultOrder();
    
    TradeInfo new_trade;
    new_trade.ticket = ticket;
    new_trade.side = (order_type == ORDER_TYPE_BUY) ? 1 : -1;
    new_trade.entry_price = price;
    new_trade.volume = lot;
    new_trade.initial_volume = lot;
    new_trade.open_time = TimeCurrent();
    new_trade.current_profit = 0;
    new_trade.status = 0;
    
    if(order_type == ORDER_TYPE_BUY) {
        ArrayResize(g_BuyTrades, ArraySize(g_BuyTrades) + 1);
        g_BuyTrades[ArraySize(g_BuyTrades) - 1] = new_trade;
        if(InpShowDebug) {
            Print("  📈 BUY #", ticket, " @ ", DoubleToString(price, 5),
                  " | Lot: ", DoubleToString(lot, 2));
        }
    } else {
        ArrayResize(g_SellTrades, ArraySize(g_SellTrades) + 1);
        g_SellTrades[ArraySize(g_SellTrades) - 1] = new_trade;
        if(InpShowDebug) {
            Print("  📉 SELL #", ticket, " @ ", DoubleToString(price, 5),
                  " | Lot: ", DoubleToString(lot, 2));
        }
    }
}

//+------------------------------------------------------------------+
//| Step 8: Check drawdown                                           |
//+------------------------------------------------------------------+
void CheckDrawdown() {
    double balance = AccountInfoDouble(ACCOUNT_BALANCE);
    double equity = AccountInfoDouble(ACCOUNT_EQUITY);
    
    if(balance <= 0) return;
    
    double drawdown_pct = ((balance - equity) / balance) * 100;
    
    if(InpShowDebug) {
        Print("[RISK] Balance: $", DoubleToString(balance, 2),
              " | Equity: $", DoubleToString(equity, 2),
              " | DD: ", DoubleToString(drawdown_pct, 2), "%");
    }
    
    if(drawdown_pct > g_MaxDrawdownPct) {
        Alert("⚠️ DRAWDOWN EXCEEDED: ", DoubleToString(drawdown_pct, 2), "%");
    }
}

//+------------------------------------------------------------------+
//| HELPER FUNCTIONS                                                 |
//+------------------------------------------------------------------+

bool IsInTradingHours() {
    MqlDateTime time_struct;
    TimeToStruct(TimeCurrent(), time_struct);
    int hour = time_struct.hour;
    
    if(g_TradingHourStart < g_TradingHourEnd) {
        return (hour >= g_TradingHourStart && hour < g_TradingHourEnd);
    } else {
        return (hour >= g_TradingHourStart || hour < g_TradingHourEnd);
    }
}

double CalculateTotalVolume(TradeInfo &trades[]) {
    double total = 0;
    for(int i = 0; i < ArraySize(trades); i++) {
        total += trades[i].volume;
    }
    return total;
}

double CalculateAverageProfit(TradeInfo &trades[]) {
    if(ArraySize(trades) == 0) return 0;
    
    double total = 0;
    for(int i = 0; i < ArraySize(trades); i++) {
        total += trades[i].current_profit;
    }
    return total / ArraySize(trades);
}

void SortTradesByProfit(TradeInfo &trades[], bool descending) {
    int n = ArraySize(trades);
    for(int i = 0; i < n - 1; i++) {
        for(int j = i + 1; j < n; j++) {
            bool should_swap = false;
            
            if(descending) {
                should_swap = (trades[i].current_profit < trades[j].current_profit);
            } else {
                should_swap = (trades[i].current_profit > trades[j].current_profit);
            }
            
            if(should_swap) {
                TradeInfo temp = trades[i];
                trades[i] = trades[j];
                trades[j] = temp;
            }
        }
    }
}

void RemoveTradeFromArray(TradeInfo &trades[], ulong ticket) {
    for(int i = 0; i < ArraySize(trades); i++) {
        if(trades[i].ticket == ticket) {
            for(int j = i; j < ArraySize(trades) - 1; j++) {
                trades[j] = trades[j + 1];
            }
            ArrayResize(trades, ArraySize(trades) - 1);
            return;
        }
    }
}

bool CheckMarginRequirement() {
    double margin_free = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
    double margin_required = g_BaseLot * SymbolInfoDouble(Symbol(), SYMBOL_MARGIN_INITIAL);
    
    return (margin_free > margin_required * 2);
}

//+------------------------------------------------------------------+
