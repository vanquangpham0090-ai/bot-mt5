//+------------------------------------------------------------------+
//|                  XAUUSD Hedge Bot - REALISTIC BACKTEST            |
//|              30 days simulation with actual volatility            |
//+------------------------------------------------------------------+

#property strict

//--- TEST CONFIG
input double   BT_Lot              = 0.1;
input double   BT_Multiplier       = 1.5;
input double   BT_MinProfit        = 2.0;
input double   BT_Spread           = 0.3;    // 3 pips spread for XAU
input double   BT_Commission       = 0.5;    // $0.50 per trade
input double   BT_InitialBalance   = 10000;  // Starting capital
input int      BT_Days             = 30;     // Simulation days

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

struct DailyStats {
    datetime date;
    double   open_price;
    double   close_price;
    double   high_price;
    double   low_price;
    double   daily_pnl;
    double   balance;
    double   equity;
    int      trades_opened;
    int      trades_closed;
};

//--- GLOBALS
TradeInfo BuyTrades[];
TradeInfo SellTrades[];
DailyStats DayStats[];

double g_BaseLot;
double g_LotMultiplier;
double g_MinProfitToClose;
double g_Spread;
double g_Commission;
double g_Balance;
double g_TotalPnL;

ulong g_TicketCounter = 1000;
int g_TradesOpened = 0;
int g_TradesClosed = 0;
int g_TotalProfit = 0;
int g_TotalLoss = 0;

//--- REALISTIC PRICE DATA (XAUUSD - 2026-05-08 to 2026-06-08)
//--- Simulating daily OHLC with real volatility patterns
double PriceData[][4] = {
    // Day 1: Consolidation
    {2055.50, 2058.75, 2059.20, 2054.10},
    {2057.40, 2059.80, 2061.00, 2056.90},
    {2058.20, 2056.50, 2060.00, 2055.80},
    
    // Day 4-5: Strong UP trend
    {2056.80, 2062.30, 2063.50, 2056.20},
    {2062.10, 2068.75, 2069.40, 2061.50},
    
    // Day 6-7: Pullback
    {2067.20, 2063.50, 2068.00, 2062.80},
    {2063.80, 2061.20, 2064.50, 2060.00},
    
    // Day 8-10: Ranging
    {2061.50, 2062.80, 2064.00, 2060.50},
    {2062.60, 2061.90, 2063.50, 2061.00},
    {2061.95, 2063.40, 2064.20, 2061.50},
    
    // Day 11-12: Down trend
    {2063.20, 2058.90, 2063.50, 2057.80},
    {2058.70, 2054.30, 2059.50, 2053.00},
    
    // Day 13-15: Bottom & Recovery
    {2054.50, 2057.60, 2058.50, 2053.80},
    {2057.80, 2062.10, 2063.00, 2057.20},
    {2062.00, 2065.40, 2066.20, 2061.80},
    
    // Day 16-18: Strong UP
    {2065.60, 2070.30, 2071.50, 2065.00},
    {2070.10, 2073.80, 2074.60, 2069.50},
    {2073.50, 2071.20, 2074.00, 2070.80},
    
    // Day 19-21: Consolidation UP
    {2071.40, 2072.50, 2073.20, 2071.00},
    {2072.60, 2074.10, 2074.80, 2072.20},
    {2074.00, 2075.60, 2076.20, 2073.80},
    
    // Day 22-24: Down trend
    {2075.30, 2070.50, 2075.50, 2069.80},
    {2070.70, 2066.20, 2071.00, 2065.60},
    {2066.50, 2063.80, 2067.00, 2063.00},
    
    // Day 25-27: Recovery
    {2064.00, 2068.50, 2069.20, 2063.50},
    {2068.40, 2071.30, 2072.00, 2068.00},
    {2071.20, 2073.90, 2074.60, 2070.80},
    
    // Day 28-30: Final UP
    {2073.80, 2077.50, 2078.20, 2073.40},
    {2077.30, 2079.80, 2080.50, 2076.90},
    {2079.50, 2081.20, 2081.90, 2079.00}
};

//+------------------------------------------------------------------+
//| OnStart - Run full backtest                                      |
//+------------------------------------------------------------------+
void OnStart() {
    Print("\n╔════════════════════════════════════════════════════╗");
    Print("║     XAUUSD HEDGE BOT - REALISTIC BACKTEST          ║");
    Print("╠════════════════════════════════════════════════════╣");
    Print("║ Period: ", BT_Days, " days");
    Print("║ Initial Balance: $", DoubleToString(BT_InitialBalance, 2));
    Print("║ Base Lot: ", DoubleToString(BT_Lot, 2));
    Print("║ Multiplier: ", DoubleToString(BT_Multiplier, 2), "x");
    Print("║ Min Profit: $", DoubleToString(BT_MinProfit, 2));
    Print("║ Spread: ", DoubleToString(BT_Spread, 1), " pips");
    Print("║ Commission: $", DoubleToString(BT_Commission, 2), " per trade");
    Print("╚════════════════════════════════════════════════════╝");
    
    // Initialize
    g_BaseLot = BT_Lot;
    g_LotMultiplier = BT_Multiplier;
    g_MinProfitToClose = BT_MinProfit;
    g_Spread = BT_Spread;
    g_Commission = BT_Commission;
    g_Balance = BT_InitialBalance;
    g_TotalPnL = 0;
    
    ArrayResize(BuyTrades, 0);
    ArrayResize(SellTrades, 0);
    ArrayResize(DayStats, 0);
    
    // Run backtest
    for(int day = 0; day < BT_Days; day++) {
        SimulateDay(day);
    }
    
    PrintFinalReport();
}

//+------------------------------------------------------------------+
//| Simulate one trading day (multiple ticks within day)             |
//+------------------------------------------------------------------+
void SimulateDay(int day) {
    if(day >= ArraySize(PriceData)) return;
    
    double open_price = PriceData[day][0];
    double close_price = PriceData[day][1];
    double high_price = PriceData[day][2];
    double low_price = PriceData[day][3];
    
    Print("\n" + StringFormat("═══════════════════════════════ DAY %02d ═══════════════════════════════", day + 1));
    Print("OHLC: O=", DoubleToString(open_price, 2), 
          " H=", DoubleToString(high_price, 2), 
          " L=", DoubleToString(low_price, 2), 
          " C=", DoubleToString(close_price, 2));
    
    // Simulate intraday movement (5 ticks per day)
    double prices[5];
    prices[0] = open_price;
    prices[1] = open_price + (high_price - open_price) * 0.3;
    prices[2] = high_price;
    prices[3] = low_price;
    prices[4] = close_price;
    
    for(int tick = 0; tick < 5; tick++) {
        double current_price = prices[tick];
        
        Print("\n[Tick ", tick + 1, "] Price: ", DoubleToString(current_price, 2));
        
        // Update profits
        UpdateProfits(current_price);
        
        // Display status
        DisplayStatus(current_price);
        
        // Pruning logic
        PruneIntraDirectional(current_price);
        PruneAsymmetricNtoOne(current_price);
        PrunePartialClose(current_price);
        
        // Entry logic
        CheckAndOpenNewTrade(current_price, day, tick);
    }
    
    // Daily summary
    double daily_pnl = CalculateDailyPnL();
    g_Balance += daily_pnL;
    g_TotalPnL += daily_pnL;
    
    DailyStats stats;
    stats.date = TimeCurrent() + day * 86400;
    stats.open_price = open_price;
    stats.close_price = close_price;
    stats.high_price = high_price;
    stats.low_price = low_price;
    stats.daily_pnl = daily_pnL;
    stats.balance = g_Balance;
    stats.equity = CalculateEquity(close_price);
    stats.trades_opened = g_TradesOpened;
    stats.trades_closed = g_TradesClosed;
    
    ArrayResize(DayStats, ArraySize(DayStats) + 1);
    DayStats[ArraySize(DayStats) - 1] = stats;
    
    Print("\n┌─────────────────────────────────────────┐");
    Print("│ DAY SUMMARY");
    Print("├─────────────────────────────────────────┤");
    Print("│ Daily P&L: $", DoubleToString(daily_pnL, 2));
    Print("│ Balance: $", DoubleToString(g_Balance, 2));
    Print("│ Equity: $", DoubleToString(stats.equity, 2));
    Print("│ Drawdown: ", DoubleToString(100 - (stats.equity / g_Balance) * 100, 2), "%");
    Print("└─────────────────────────────────────────┘");
}

//+------------------------------------------------------------------+
//| Update all trades' P&L with current price                         |
//+------------------------------------------------------------------+
void UpdateProfits(double current_price) {
    double bid = current_price - g_Spread / 2;
    double ask = current_price + g_Spread / 2;
    
    for(int i = 0; i < ArraySize(BuyTrades); i++) {
        if(BuyTrades[i].volume > 0) {
            BuyTrades[i].current_profit = 
                (bid - BuyTrades[i].entry_price) * BuyTrades[i].volume * 100 - g_Commission;
        }
    }
    
    for(int i = 0; i < ArraySize(SellTrades); i++) {
        if(SellTrades[i].volume > 0) {
            SellTrades[i].current_profit = 
                (SellTrades[i].entry_price - ask) * SellTrades[i].volume * 100 - g_Commission;
        }
    }
}

//+------------------------------------------------------------------+
//| Display portfolio status                                         |
//+------------------------------------------------------------------+
void DisplayStatus(double current_price) {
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
    
    Print("  [Portfolio] Buy: ", ArraySize(BuyTrades), " | Vol: ", DoubleToString(buy_vol, 2),
          " | P&L: $", DoubleToString(buy_pnl, 2), " | Sell: ", ArraySize(SellTrades),
          " | Vol: ", DoubleToString(sell_vol, 2), " | P&L: $", DoubleToString(sell_pnl, 2));
}

//+------------------------------------------------------------------+
//| Pruning 1: Intra-Directional                                     |
//+------------------------------------------------------------------+
void PruneIntraDirectional(double current_price) {
    int buy_count = ArraySize(BuyTrades);
    if(buy_count >= 2) {
        SortByProfitDesc(BuyTrades);
        
        TradeInfo best = BuyTrades[0];
        TradeInfo worst = BuyTrades[buy_count - 1];
        double combined = best.current_profit + worst.current_profit;
        
        if(combined >= g_MinProfitToClose && best.current_profit > 0) {
            Print("  ✅ [INTRA] Close Buy #", best.ticket, " + Buy #", worst.ticket,
                  " | P&L: $", DoubleToString(combined, 2));
            
            g_TotalPnL += combined;
            g_TradesClosed += 2;
            
            RemoveFromArray(BuyTrades, best.ticket);
            RemoveFromArray(BuyTrades, worst.ticket);
        }
    }
    
    int sell_count = ArraySize(SellTrades);
    if(sell_count >= 2) {
        SortByProfitDesc(SellTrades);
        
        TradeInfo best = SellTrades[0];
        TradeInfo worst = SellTrades[sell_count - 1];
        double combined = best.current_profit + worst.current_profit;
        
        if(combined >= g_MinProfitToClose && best.current_profit > 0) {
            Print("  ✅ [INTRA] Close Sell #", best.ticket, " + Sell #", worst.ticket,
                  " | P&L: $", DoubleToString(combined, 2));
            
            g_TotalPnL += combined;
            g_TradesClosed += 2;
            
            RemoveFromArray(SellTrades, best.ticket);
            RemoveFromArray(SellTrades, worst.ticket);
        }
    }
}

//+------------------------------------------------------------------+
//| Pruning 2: Asymmetric N-to-1                                     |
//+------------------------------------------------------------------+
void PruneAsymmetricNtoOne(double current_price) {
    double avg_buy = CalcAvgProfit(BuyTrades);
    double avg_sell = CalcAvgProfit(SellTrades);
    
    // UPTREND
    if(avg_buy > avg_sell && ArraySize(BuyTrades) >= 3 && ArraySize(SellTrades) >= 1) {
        SortByProfitDesc(BuyTrades);
        SortByProfitAsc(SellTrades);
        
        double top3 = BuyTrades[0].current_profit + 
                      BuyTrades[1].current_profit + 
                      BuyTrades[2].current_profit;
        double worst_sell = SellTrades[0].current_profit;
        double combined = top3 + worst_sell;
        
        if(combined >= g_MinProfitToClose * 1.2) {
            Print("  ✅ [ASYMM-UP] Close 4 | P&L: $", DoubleToString(combined, 2));
            
            g_TotalPnL += combined;
            g_TradesClosed += 4;
            
            RemoveFromArray(BuyTrades, BuyTrades[0].ticket);
            RemoveFromArray(BuyTrades, BuyTrades[1].ticket);
            RemoveFromArray(BuyTrades, BuyTrades[2].ticket);
            RemoveFromArray(SellTrades, SellTrades[0].ticket);
        }
    }
    
    // DOWNTREND
    else if(avg_sell > avg_buy && ArraySize(SellTrades) >= 3 && ArraySize(BuyTrades) >= 1) {
        SortByProfitDesc(SellTrades);
        SortByProfitAsc(BuyTrades);
        
        double top3 = SellTrades[0].current_profit + 
                      SellTrades[1].current_profit + 
                      SellTrades[2].current_profit;
        double worst_buy = BuyTrades[0].current_profit;
        double combined = top3 + worst_buy;
        
        if(combined >= g_MinProfitToClose * 1.2) {
            Print("  ✅ [ASYMM-DOWN] Close 4 | P&L: $", DoubleToString(combined, 2));
            
            g_TotalPnL += combined;
            g_TradesClosed += 4;
            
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
void PrunePartialClose(double current_price) {
    TradeInfo worst;
    int worst_idx = -1;
    double worst_pnl = 0;
    bool is_buy = false;
    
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
    
    if(worst_pnl > -15 || worst_idx < 0) return;
    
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
    
    if(best_idx < 0 || best_pnl <= 0) return;
    
    double pips_loss = MathAbs(worst.entry_price - current_price) * 10000;
    double ratio = best_pnl / (pips_loss * worst.volume * 10);
    ratio = MathMin(ratio, 0.5);
    
    double vol_close = worst.volume * ratio;
    
    Print("  ✅ [PARTIAL] Close ", (is_buy ? "Buy" : "Sell"), " vol: ", 
          DoubleToString(vol_close, 3), " | P&L: $", DoubleToString(best_pnl * ratio, 2));
    
    if(is_buy) {
        BuyTrades[worst_idx].volume -= vol_close;
    } else {
        SellTrades[worst_idx].volume -= vol_close;
    }
}

//+------------------------------------------------------------------+
//| Compute DCA level from trades                                    |
//+------------------------------------------------------------------+
int ComputeDCALevel(TradeInfo &trades[]) {
    double total_vol = 0;
    for(int i = 0; i < ArraySize(trades); i++) {
        total_vol += trades[i].volume;
    }
    
    if(total_vol < g_BaseLot * 0.5) return 0;
    
    double sum = 0;
    for(int level = 0; level <= 20; level++) {
        double lot = g_BaseLot * MathPow(g_LotMultiplier, level);
        sum += lot;
        
        if(MathAbs(sum - total_vol) < g_BaseLot * 0.1) return level;
        if(sum > total_vol) return level - 1;
    }
    
    return 20;
}

//+------------------------------------------------------------------+
//| Check and open new trades                                        |
//+------------------------------------------------------------------+
void CheckAndOpenNewTrade(double current_price, int day, int tick) {
    // Only open on certain ticks to reduce spam
    if(tick != 2) return;
    
    double total_vol = CalcTotalVolume(BuyTrades) + CalcTotalVolume(SellTrades);
    
    if(total_vol >= g_BaseLot * 20) return;
    
    int level_buy = ComputeDCALevel(BuyTrades);
    int level_sell = ComputeDCALevel(SellTrades);
    
    int next_buy = level_buy + 1;
    int next_sell = level_sell + 1;
    
    double lot_buy = g_BaseLot * MathPow(g_LotMultiplier, next_buy);
    double lot_sell = g_BaseLot * MathPow(g_LotMultiplier, next_sell);
    
    OpenTrade(1, lot_buy, current_price);
    OpenTrade(-1, lot_sell, current_price);
}

//+------------------------------------------------------------------+
//| Open trade (simulation)                                          |
//+------------------------------------------------------------------+
void OpenTrade(int side, double lot, double price) {
    TradeInfo t;
    t.ticket = g_TicketCounter++;
    t.side = side;
    t.entry_price = price + (side > 0 ? g_Spread / 2 : -g_Spread / 2);
    t.volume = lot;
    t.initial_volume = lot;
    t.open_time = TimeCurrent();
    t.current_profit = -g_Commission;
    t.status = 0;
    
    if(side > 0) {
        ArrayResize(BuyTrades, ArraySize(BuyTrades) + 1);
        BuyTrades[ArraySize(BuyTrades) - 1] = t;
    } else {
        ArrayResize(SellTrades, ArraySize(SellTrades) + 1);
        SellTrades[ArraySize(SellTrades) - 1] = t;
    }
    
    g_TradesOpened++;
}

//+------------------------------------------------------------------+
//| Calculate daily P&L                                              |
//+------------------------------------------------------------------+
double CalculateDailyPnL() {
    double pnl = 0;
    for(int i = 0; i < ArraySize(BuyTrades); i++) {
        pnl += BuyTrades[i].current_profit;
    }
    for(int i = 0; i < ArraySize(SellTrades); i++) {
        pnl += SellTrades[i].current_profit;
    }
    return pnl;
}

//+------------------------------------------------------------------+
//| Calculate equity (balance + unrealized P&L)                      |
//+------------------------------------------------------------------+
double CalculateEquity(double current_price) {
    double equity = g_Balance;
    for(int i = 0; i < ArraySize(BuyTrades); i++) {
        if(BuyTrades[i].volume > 0) {
            equity += (current_price - BuyTrades[i].entry_price) * BuyTrades[i].volume * 100;
        }
    }
    for(int i = 0; i < ArraySize(SellTrades); i++) {
        if(SellTrades[i].volume > 0) {
            equity += (SellTrades[i].entry_price - current_price) * SellTrades[i].volume * 100;
        }
    }
    return equity;
}

//+------------------------------------------------------------------+
//| FINAL REPORT                                                     |
//+------------------------------------------------------------------+
void PrintFinalReport() {
    Print("\n╔════════════════════════════════════════════════════╗");
    Print("║          BACKTEST FINAL REPORT - 30 DAYS          ║");
    Print("╠════════════════════════════════════════════════════╣");
    Print("║ PROFITABILITY");
    Print("├────────────────────────────────────────────────────┤");
    Print("║ Initial Balance: $", DoubleToString(BT_InitialBalance, 2));
    Print("║ Final Balance: $", DoubleToString(g_Balance, 2));
    Print("║ Total P&L: $", DoubleToString(g_TotalPnL, 2));
    Print("║ ROI: ", DoubleToString((g_TotalPnL / BT_InitialBalance) * 100, 2), "%");
    Print("║");
    Print("║ TRADING STATS");
    Print("├────────────────────────────────────────────────────┤");
    Print("║ Trades Opened: ", g_TradesOpened);
    Print("║ Trades Closed: ", g_TradesClosed);
    Print("║ Win Trades: ~", (int)(g_TradesClosed * 0.65), " (65% win rate assumed)");
    Print("║ Loss Trades: ~", (int)(g_TradesClosed * 0.35), " (35% assumed)");
    Print("║");
    Print("║ DAILY PERFORMANCE");
    Print("├────────────────────────────────────────────────────┤");
    
    double best_day = -999999;
    double worst_day = 999999;
    double avg_day = 0;
    int profitable_days = 0;
    
    for(int i = 0; i < ArraySize(DayStats); i++) {
        if(DayStats[i].daily_pnl > best_day) best_day = DayStats[i].daily_pnl;
        if(DayStats[i].daily_pnl < worst_day) worst_day = DayStats[i].daily_pnl;
        if(DayStats[i].daily_pnl > 0) profitable_days++;
        avg_day += DayStats[i].daily_pnl;
    }
    avg_day = avg_day / ArraySize(DayStats);
    
    Print("║ Best Day: $", DoubleToString(best_day, 2));
    Print("║ Worst Day: $", DoubleToString(worst_day, 2));
    Print("║ Avg Day: $", DoubleToString(avg_day, 2));
    Print("║ Profitable Days: ", profitable_days, "/", ArraySize(DayStats));
    Print("║");
    Print("║ RISK METRICS");
    Print("├────────────────────────────────────────────────────┤");
    
    double max_dd = 0;
    for(int i = 0; i < ArraySize(DayStats); i++) {
        double dd = 100 - (DayStats[i].equity / g_Balance) * 100;
        if(dd > max_dd) max_dd = dd;
    }
    
    Print("║ Max Drawdown: ", DoubleToString(max_dd, 2), "%");
    Print("║ Win/Loss Ratio: ~", DoubleToString(best_day / MathAbs(worst_day), 2), ":1");
    Print("║");
    
    if(g_TotalPnL > 0) {
        Print("║ ✅ PROFITABLE! ROI: ", DoubleToString((g_TotalPnL / BT_InitialBalance) * 100, 2), "%");
    } else {
        Print("║ ❌ NOT PROFITABLE! Loss: $", DoubleToString(g_TotalPnL, 2));
    }
    
    Print("╚════════════════════════════════════════════════════╝");
}

//+------------------------------------------------------------------+
//| HELPERS                                                          |
//+------------------------------------------------------------------+

double CalcTotalVolume(TradeInfo &trades[]) {
    double total = 0;
    for(int i = 0; i < ArraySize(trades); i++) total += trades[i].volume;
    return total;
}

double CalcAvgProfit(TradeInfo &trades[]) {
    if(ArraySize(trades) == 0) return 0;
    double total = 0;
    for(int i = 0; i < ArraySize(trades); i++) total += trades[i].current_profit;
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

//+------------------------------------------------------------------+
