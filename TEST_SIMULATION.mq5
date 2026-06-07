//+------------------------------------------------------------------+
//|                     XAUUSD Hedge Bot - SIMULATION TEST            |
//|                  Simulate 100 bars to check for bugs              |
//+------------------------------------------------------------------+

#property strict

//--- TEST PARAMETERS
input double   TestLot            = 0.1;
input double   TestMultiplier     = 1.5;
input int      TestMaxOrders      = 20;
input double   TestMinProfit      = 2.0;
input double   TestAsymmetricRatio = 1.2;

//--- STRUCTURES
struct TradeInfo {
    ulong   ticket;
    int     side;
    double  entry_price;
    double  volume;
    double  initial_volume;
    datetime open_time;
    double  current_profit;
    int     status;
};

//--- GLOBALS
TradeInfo BuyTrades[];
TradeInfo SellTrades[];

double g_BaseLot;
double g_LotMultiplier;
int g_MaxOrders;
double g_MinProfitToClose;
double g_MinAsymmetricRatio;

//--- TEST VARIABLES
int g_TestTick = 0;
double g_SimPrice = 2050.0;  // XAUUSD starting price
double g_PriceChangePerTick = 0.5;  // ±0.5 per tick (simulate volatility)
ulong g_TicketCounter = 1000;

//+------------------------------------------------------------------+
//| OnStart - Run full simulation                                    |
//+------------------------------------------------------------------+
void OnStart() {
    Print("\n╔════════════════════════════════════════╗");
    Print("║     XAUUSD Hedge Bot - SIM TEST       ║");
    Print("╠════════════════════════════════════════╣");
    Print("║ Timeframe: 100 simulated bars          ║");
    Print("║ Starting Price: ", DoubleToString(g_SimPrice, 2));
    Print("║ Base Lot: ", DoubleToString(TestLot, 2));
    Print("║ Multiplier: ", DoubleToString(TestMultiplier, 2), "x");
    Print("╚════════════════════════════════════════╝");
    
    // Initialize
    g_BaseLot = TestLot;
    g_LotMultiplier = TestMultiplier;
    g_MaxOrders = TestMaxOrders;
    g_MinProfitToClose = TestMinProfit;
    g_MinAsymmetricRatio = TestAsymmetricRatio;
    
    ArrayResize(BuyTrades, 0);
    ArrayResize(SellTrades, 0);
    
    // Run simulation
    for(int bar = 0; bar < 100; bar++) {
        SimulateBar(bar);
    }
    
    Print("\n╔════════════════════════════════════════╗");
    Print("║     SIMULATION COMPLETE                ║");
    Print("╚════════════════════════════════════════╝");
    
    PrintFinalStats();
}

//+------------------------------------------------------------------+
//| Simulate one bar                                                 |
//+------------------------------------------------------------------+
void SimulateBar(int bar) {
    g_TestTick++;
    
    // Simulate price movement: alternating up/down with some randomness
    double trend = (bar % 4 < 2) ? 1 : -1;  // Trend change every 2 bars
    double random = (MathRand() % 100 - 50) / 100.0;  // -0.5 to +0.5
    double price_change = trend * g_PriceChangePerTick * (1 + random);
    g_SimPrice += price_change;
    
    Print("\n" + StringFormat("═══════════ BAR #%03d ═══════════", bar));
    Print("Price: ", DoubleToString(g_SimPrice, 2), " | Change: ", 
          DoubleToString(price_change, 2));
    
    // Step 1: Update profits
    UpdateAllProfits();
    
    // Step 2: Display status
    DisplayStatus();
    
    // Step 3: Pruning logic 1 - Intra
    Print("\n>>> Pruning 1: Intra-Directional");
    PruneIntraDirectional();
    
    // Step 4: Pruning logic 2 - Asymmetric
    Print(">>> Pruning 2: Asymmetric N-to-1");
    PruneAsymmetricNtoOne();
    
    // Step 5: Pruning logic 3 - Partial
    Print(">>> Pruning 3: Partial Close");
    PrunePartialClose();
    
    // Step 6: Open new trades
    Print(">>> Entry: Check New Trades");
    CheckAndOpenNewTrade();
}

//+------------------------------------------------------------------+
//| Update all trades' P&L                                           |
//+------------------------------------------------------------------+
void UpdateAllProfits() {
    double bid = g_SimPrice - 0.05;  // Simulate bid/ask spread
    double ask = g_SimPrice + 0.05;
    
    for(int i = 0; i < ArraySize(BuyTrades); i++) {
        if(BuyTrades[i].volume > 0) {
            BuyTrades[i].current_profit = 
                (bid - BuyTrades[i].entry_price) * BuyTrades[i].volume * 100;
        }
    }
    
    for(int i = 0; i < ArraySize(SellTrades); i++) {
        if(SellTrades[i].volume > 0) {
            SellTrades[i].current_profit = 
                (SellTrades[i].entry_price - ask) * SellTrades[i].volume * 100;
        }
    }
}

//+------------------------------------------------------------------+
//| Display portfolio status                                         |
//+------------------------------------------------------------------+
void DisplayStatus() {
    double buy_vol = 0, sell_vol = 0;
    double buy_pnl = 0, sell_pnl = 0;
    
    for(int i = 0; i < ArraySize(BuyTrades); i++) {
        buy_vol += BuyTrades[i].volume;
        buy_pnl += BuyTrades[i].current_profit;
    }
    
    for(int i = 0; i < ArraySize(SellTrades); i++) {
        sell_vol += SellTrades[i].volume;
        sell_pnl += SellTrades[i].current_profit;
    }
    
    Print("┌────────────────────────────────────────┐");
    Print("│ Portfolio");
    Print("├────────────────────────────────────────┤");
    Print("│ Buy:  ", StringFormat("%2d", ArraySize(BuyTrades)), 
          " | Vol: ", DoubleToString(buy_vol, 2),
          " | P&L: $", DoubleToString(buy_pnl, 2));
    Print("│ Sell: ", StringFormat("%2d", ArraySize(SellTrades)), 
          " | Vol: ", DoubleToString(sell_vol, 2),
          " | P&L: $", DoubleToString(sell_pnl, 2));
    Print("│ Total: ", buy_vol + sell_vol, " | P&L: $", DoubleToString(buy_pnl + sell_pnl, 2));
    Print("└────────────────────────────────────────┘");
}

//+------------------------------------------------------------------+
//| Pruning 1: Intra-Directional                                     |
//+------------------------------------------------------------------+
void PruneIntraDirectional() {
    // BUY
    int buy_count = ArraySize(BuyTrades);
    if(buy_count >= 2) {
        SortByProfitDesc(BuyTrades);
        
        TradeInfo best = BuyTrades[0];
        TradeInfo worst = BuyTrades[buy_count - 1];
        double combined = best.current_profit + worst.current_profit;
        
        Print("[BUY] Best: $", DoubleToString(best.current_profit, 2),
              " + Worst: $", DoubleToString(worst.current_profit, 2),
              " = $", DoubleToString(combined, 2));
        
        if(combined >= g_MinProfitToClose && best.current_profit > 0) {
            Print("✅ Close Buy #", best.ticket, " + Buy #", worst.ticket);
            RemoveFromArray(BuyTrades, best.ticket);
            RemoveFromArray(BuyTrades, worst.ticket);
        }
    }
    
    // SELL
    int sell_count = ArraySize(SellTrades);
    if(sell_count >= 2) {
        SortByProfitDesc(SellTrades);
        
        TradeInfo best = SellTrades[0];
        TradeInfo worst = SellTrades[sell_count - 1];
        double combined = best.current_profit + worst.current_profit;
        
        Print("[SELL] Best: $", DoubleToString(best.current_profit, 2),
              " + Worst: $", DoubleToString(worst.current_profit, 2),
              " = $", DoubleToString(combined, 2));
        
        if(combined >= g_MinProfitToClose && best.current_profit > 0) {
            Print("✅ Close Sell #", best.ticket, " + Sell #", worst.ticket);
            RemoveFromArray(SellTrades, best.ticket);
            RemoveFromArray(SellTrades, worst.ticket);
        }
    }
}

//+------------------------------------------------------------------+
//| Pruning 2: Asymmetric N-to-1                                     |
//+------------------------------------------------------------------+
void PruneAsymmetricNtoOne() {
    double avg_buy = CalcAvgProfit(BuyTrades);
    double avg_sell = CalcAvgProfit(SellTrades);
    
    Print("[TREND] Buy: $", DoubleToString(avg_buy, 2),
          " | Sell: $", DoubleToString(avg_sell, 2));
    
    // UPTREND
    if(avg_buy > avg_sell && ArraySize(BuyTrades) >= 3 && ArraySize(SellTrades) >= 1) {
        Print("🔼 UPTREND");
        
        SortByProfitDesc(BuyTrades);
        SortByProfitAsc(SellTrades);
        
        double top3 = BuyTrades[0].current_profit + 
                      BuyTrades[1].current_profit + 
                      BuyTrades[2].current_profit;
        double worst_sell = SellTrades[0].current_profit;
        double combined = top3 + worst_sell;
        
        Print("[TOP3 BUY] $", DoubleToString(top3, 2),
              " + [WORST SELL] $", DoubleToString(worst_sell, 2),
              " = $", DoubleToString(combined, 2));
        
        if(combined >= g_MinProfitToClose * g_MinAsymmetricRatio) {
            Print("✅ Close 4: Buy #", BuyTrades[0].ticket, 
                  " + Buy #", BuyTrades[1].ticket,
                  " + Buy #", BuyTrades[2].ticket,
                  " + Sell #", SellTrades[0].ticket);
            
            RemoveFromArray(BuyTrades, BuyTrades[0].ticket);
            RemoveFromArray(BuyTrades, BuyTrades[1].ticket);
            RemoveFromArray(BuyTrades, BuyTrades[2].ticket);
            RemoveFromArray(SellTrades, SellTrades[0].ticket);
        }
    }
    // DOWNTREND
    else if(avg_sell > avg_buy && ArraySize(SellTrades) >= 3 && ArraySize(BuyTrades) >= 1) {
        Print("🔽 DOWNTREND");
        
        SortByProfitDesc(SellTrades);
        SortByProfitAsc(BuyTrades);
        
        double top3 = SellTrades[0].current_profit + 
                      SellTrades[1].current_profit + 
                      SellTrades[2].current_profit;
        double worst_buy = BuyTrades[0].current_profit;
        double combined = top3 + worst_buy;
        
        Print("[TOP3 SELL] $", DoubleToString(top3, 2),
              " + [WORST BUY] $", DoubleToString(worst_buy, 2),
              " = $", DoubleToString(combined, 2));
        
        if(combined >= g_MinProfitToClose * g_MinAsymmetricRatio) {
            Print("✅ Close 4: Sell #", SellTrades[0].ticket, 
                  " + Sell #", SellTrades[1].ticket,
                  " + Sell #", SellTrades[2].ticket,
                  " + Buy #", BuyTrades[0].ticket);
            
            RemoveFromArray(SellTrades, SellTrades[0].ticket);
            RemoveFromArray(SellTrades, SellTrades[1].ticket);
            RemoveFromArray(SellTrades, SellTrades[2].ticket);
            RemoveFromArray(BuyTrades, BuyTrades[0].ticket);
        }
    }
}

//+------------------------------------------------------------------+
//| Pruning 3: Partial Close                                         |
//+------------------------------------------------------------------+
void PrunePartialClose() {
    TradeInfo worst;
    int worst_idx = -1;
    double worst_pnl = 0;
    bool is_buy = false;
    
    // Find worst
    for(int i = 0; i < ArraySize(BuyTrades); i++) {
        if(BuyTrades[i].current_profit < worst_pnl) {
            worst_pnl = BuyTrades[i].current_profit;
            worst = BuyTrades[i];
            worst_idx = i;
            is_buy = true;
        }
    }
    
    for(int i = 0; i < ArraySize(SellTrades); i++) {
        if(SellTrades[i].current_profit < worst_pnl) {
            worst_pnl = SellTrades[i].current_profit;
            worst = SellTrades[i];
            worst_idx = i;
            is_buy = false;
        }
    }
    
    if(worst_pnl > -10 || worst_idx < 0) {
        Print("[PARTIAL] No significant loss");
        return;
    }
    
    // Find best opposite
    TradeInfo best;
    int best_idx = -1;
    double best_pnl = -999999;
    
    if(is_buy) {
        for(int i = 0; i < ArraySize(SellTrades); i++) {
            if(SellTrades[i].current_profit > best_pnl) {
                best_pnl = SellTrades[i].current_profit;
                best = SellTrades[i];
                best_idx = i;
            }
        }
    } else {
        for(int i = 0; i < ArraySize(BuyTrades); i++) {
            if(BuyTrades[i].current_profit > best_pnl) {
                best_pnl = BuyTrades[i].current_profit;
                best = BuyTrades[i];
                best_idx = i;
            }
        }
    }
    
    if(best_idx < 0 || best_pnl <= 0) {
        Print("[PARTIAL] No profit to use");
        return;
    }
    
    double bid = g_SimPrice - 0.05;
    double ask = g_SimPrice + 0.05;
    
    double pips_loss;
    if(is_buy) {
        pips_loss = (worst.entry_price - bid) * 10000;
    } else {
        pips_loss = (ask - worst.entry_price) * 10000;
    }
    
    double ratio = best_pnl / (pips_loss * worst.volume * 10);
    ratio = MathMin(ratio, 0.5);
    
    double vol_close = worst.volume * ratio;
    
    Print("[PARTIAL] ", (is_buy ? "Buy" : "Sell"), " #", worst.ticket,
          " | Profit: $", DoubleToString(best_pnl, 2),
          " | Close: ", DoubleToString(vol_close, 2), " lot");
    
    if(is_buy) {
        BuyTrades[worst_idx].volume -= vol_close;
        BuyTrades[worst_idx].status = 1;
    } else {
        SellTrades[worst_idx].volume -= vol_close;
        SellTrades[worst_idx].status = 1;
    }
}

//+------------------------------------------------------------------+
//| FIX: Compute DCA level from trades array                         |
//+------------------------------------------------------------------+
int ComputeDCALevel(TradeInfo &trades[]) {
    double total_vol = 0;
    for(int i = 0; i < ArraySize(trades); i++) {
        total_vol += trades[i].volume;
    }
    
    if(total_vol < g_BaseLot * 0.5) {
        return 0;
    }
    
    double sum = 0;
    for(int level = 0; level <= g_MaxOrders; level++) {
        double lot = g_BaseLot * MathPow(g_LotMultiplier, level);
        sum += lot;
        
        if(MathAbs(sum - total_vol) < g_BaseLot * 0.1) {
            Print("[DCA] Level: ", level, " | Sum: ", DoubleToString(sum, 2),
                  " | Total: ", DoubleToString(total_vol, 2));
            return level;
        }
        
        if(sum > total_vol) {
            Print("[DCA] Level: ", level - 1, " (partial) | Sum: ", 
                  DoubleToString(sum, 2), " | Total: ", DoubleToString(total_vol, 2));
            return level - 1;
        }
    }
    
    return g_MaxOrders;
}

//+------------------------------------------------------------------+
//| Check and open new trades                                        |
//+------------------------------------------------------------------+
void CheckAndOpenNewTrade() {
    double total_vol = CalcTotalVolume(BuyTrades) + CalcTotalVolume(SellTrades);
    
    if(total_vol >= g_BaseLot * g_MaxOrders * 2) {
        Print("[ENTRY] ❌ Volume limit");
        return;
    }
    
    int total_orders = ArraySize(BuyTrades) + ArraySize(SellTrades);
    if(total_orders >= g_MaxOrders * 2) {
        Print("[ENTRY] ❌ Order limit");
        return;
    }
    
    // CRITICAL FIX: Compute level from arrays, not counter
    int level_buy = ComputeDCALevel(BuyTrades);
    int level_sell = ComputeDCALevel(SellTrades);
    
    int next_buy = level_buy + 1;
    int next_sell = level_sell + 1;
    
    double lot_buy = g_BaseLot * MathPow(g_LotMultiplier, next_buy);
    double lot_sell = g_BaseLot * MathPow(g_LotMultiplier, next_sell);
    
    Print("[ENTRY] ✅ Open pair");
    Print("  Buy:  Level ", next_buy, " | Lot: ", DoubleToString(lot_buy, 2));
    Print("  Sell: Level ", next_sell, " | Lot: ", DoubleToString(lot_sell, 2));
    
    OpenTrade(1, lot_buy);    // Buy
    OpenTrade(-1, lot_sell);  // Sell
}

//+------------------------------------------------------------------+
//| Open trade (simulation)                                          |
//+------------------------------------------------------------------+
void OpenTrade(int side, double lot) {
    TradeInfo t;
    t.ticket = g_TicketCounter++;
    t.side = side;
    t.entry_price = g_SimPrice;
    t.volume = lot;
    t.initial_volume = lot;
    t.open_time = TimeCurrent();
    t.current_profit = 0;
    t.status = 0;
    
    if(side > 0) {
        ArrayResize(BuyTrades, ArraySize(BuyTrades) + 1);
        BuyTrades[ArraySize(BuyTrades) - 1] = t;
        Print("  📈 BUY #", t.ticket, " @ ", DoubleToString(g_SimPrice, 2),
              " | Lot: ", DoubleToString(lot, 2));
    } else {
        ArrayResize(SellTrades, ArraySize(SellTrades) + 1);
        SellTrades[ArraySize(SellTrades) - 1] = t;
        Print("  📉 SELL #", t.ticket, " @ ", DoubleToString(g_SimPrice, 2),
              " | Lot: ", DoubleToString(lot, 2));
    }
}

//+------------------------------------------------------------------+
//| HELPERS                                                          |
//+------------------------------------------------------------------+

double CalcTotalVolume(TradeInfo &trades[]) {
    double total = 0;
    for(int i = 0; i < ArraySize(trades); i++) {
        total += trades[i].volume;
    }
    return total;
}

double CalcAvgProfit(TradeInfo &trades[]) {
    if(ArraySize(trades) == 0) return 0;
    double total = 0;
    for(int i = 0; i < ArraySize(trades); i++) {
        total += trades[i].current_profit;
    }
    return total / ArraySize(trades);
}

void SortByProfitDesc(TradeInfo &trades[]) {
    int n = ArraySize(trades);
    for(int i = 0; i < n - 1; i++) {
        for(int j = i + 1; j < n; j++) {
            if(trades[i].current_profit < trades[j].current_profit) {
                TradeInfo temp = trades[i];
                trades[i] = trades[j];
                trades[j] = temp;
            }
        }
    }
}

void SortByProfitAsc(TradeInfo &trades[]) {
    int n = ArraySize(trades);
    for(int i = 0; i < n - 1; i++) {
        for(int j = i + 1; j < n; j++) {
            if(trades[i].current_profit > trades[j].current_profit) {
                TradeInfo temp = trades[i];
                trades[i] = trades[j];
                trades[j] = temp;
            }
        }
    }
}

void RemoveFromArray(TradeInfo &trades[], ulong ticket) {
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

void PrintFinalStats() {
    double final_buy_pnl = 0, final_sell_pnl = 0;
    
    for(int i = 0; i < ArraySize(BuyTrades); i++) {
        final_buy_pnl += BuyTrades[i].current_profit;
    }
    for(int i = 0; i < ArraySize(SellTrades); i++) {
        final_sell_pnl += SellTrades[i].current_profit;
    }
    
    Print("\n╔════════════════════════════════════════╗");
    Print("║ FINAL STATISTICS                       ║");
    Print("╠════════════════════════════════════════╣");
    Print("║ Final Price: ", DoubleToString(g_SimPrice, 2));
    Print("║ Open Buy Orders: ", ArraySize(BuyTrades),
          " | P&L: $", DoubleToString(final_buy_pnl, 2));
    Print("║ Open Sell Orders: ", ArraySize(SellTrades),
          " | P&L: $", DoubleToString(final_sell_pnl, 2));
    Print("║ Total P&L: $", DoubleToString(final_buy_pnl + final_sell_pnl, 2));
    Print("║ Total Orders Processed: ", g_TicketCounter - 1000);
    Print("╚════════════════════════════════════════╝");
}

//+------------------------------------------------------------------+
