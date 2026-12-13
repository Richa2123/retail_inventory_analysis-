# Inventory & Supply Chain Dashboard
![Dashboard preview](dashboard.png.pdf
)

**Tools:** PostgreSQL (pgAdmin), Excel (Power Query, PivotTables, PivotCharts, Slicers)
**Data:** `retail_store_inventory.csv`, a synthetic practice dataset from Kaggle (73,100 rows, 15 columns, 5 stores, 20 products, 5 categories, 2022-01-01 to 2024-01-01)

---

## 1. Business problem
A retail chain can lose sales because items are out of stock in some stores while paying to hold slow-moving (dead) stock in others. Management needs one report that shows:
- where stock is too low (stockouts),
- where stock sits unsold (dead stock),
- how big each problem is in rupees,
- which stock could be moved between stores before placing fresh purchase orders.

## 2. What I did in the database (PostgreSQL)
Script: `retail_inventory_analysis.sql` (17 numbered business questions, runs top to bottom).

1. **Loaded** the CSV into `inventory_raw` and checked the row count (73,100). The raw table is never modified.
2. **Checked data quality:** 0 missing values, 0 duplicate store-product-date rows, 673 rows with a negative demand forecast.
3. **Cleaned and built `inventory_clean`:** negative forecasts set to 0, snake_case column names, DATE type, store-to-city mapping, estimated unit cost, and two business-rule flags (`stockout_flag`, `dead_stock_flag`).
4. **Built KPIs** overall, by city, by category and by ABC class.
5. **Built `product_abc`:** ABC classification by sales value.
6. **Built a monthly trend** (24 full months) and a **stock-transfer recommendation** (donor store to receiver store per product).
7. **Ran a sensitivity check** on the dead-stock threshold.
8. **Created `inventory_dashboard`**, one flat table exported to CSV for Excel.

## 3. What I did in Excel
- Loaded the exported CSV with Power Query (73,100 rows) and added two calculated columns: `lost_sales_value` and `inventory_value`.
- Built four PivotTables (KPIs, monthly trend, category, ABC) with calculated fields for fill rate, sell-through and daily dead stock.
- Built the dashboard sheet: title banner, four KPI cards, three slicers (ABC class, city, category) connected to every pivot, a monthly stockout line chart, a stockout-by-category bar chart (axis starts at 0 to avoid exaggerating small gaps), an ABC summary table, a Top 10 stock-transfer table, a Key Takeaways box and a data footnote.
- Added `Assumptions` and `Cleaning_Log` sheets so every rule and fix is documented.

## 4. KPI definitions
| KPI | Definition |
|---|---|
| Stockout rate % | Rows where `inventory_level < demand_forecast` / all rows |
| Fill rate % | Sum of min(units sold, forecast) / sum of forecast |
| Daily sell-through | Units sold / inventory level (used instead of annual turnover, which is unrealistic on synthetic data) |
| Avg daily dead stock value (INR) | Value of dead-stock rows (inventory x unit cost) / number of days, so the same stock is not counted every day |
| Est. lost sales (INR) | Sum of max(demand forecast - inventory, 0) x price |

## 5. Questions answered and results
| # | Business question | Result |
|---|---|---|
| Q1-Q5 | Is the data complete and clean? | 73,100 rows, 0 nulls, 0 duplicates, 673 negative forecasts fixed |
| Q6 | Overall stockout rate, fill rate, sell-through, dead stock value | 3.54%, 95.28%, 0.497, about INR 1.09 lakh per day |
| Q7 | Which city has the highest stockout rate? | Jaipur 3.74% to Mumbai 3.30%; gap is small |
| Q8 | Which category has the highest stockout rate? | Groceries 3.66% to Toys 3.47%; gap is small |
| Q9 | How much sales value is lost to stockouts? | About INR 9.5 lakh over 2 years, 0.17% of sales |
| Q10-Q11 | Which store-product pairs have the most stockout / dead-stock days? | Top 5 lists produced (stockout max 36 days, dead stock max 97 days) |
| Q12-Q13 | ABC classes and their KPIs | 16 A, 3 B, 1 C; every product holds 4.9% to 5.1% of sales |
| Q14 | Monthly trend | Stockout between 2.77% (Sep 2023) and 4.06% (Jul 2023); no consistent trend |
| Q15 | Which stock should move between stores? | 20 donor-to-receiver suggestions (one per product); Top 10 shown on dashboard |
| Q16 | How sensitive is dead stock to the threshold? | 10% flags 10.19% of rows, 15% flags 15.16%, 20% flags 20.15% |
| Q17 | Export table for Excel | 73,100 rows |

## 6. Key takeaways
1. Stockout rate is 3.54% and fill rate 95.28%. Estimated lost sales are only about 0.17% of sales, so stockouts are not a large loss on this data.
2. The dead-stock rule flags 10.2% of store-product days (about INR 1.09 lakh tied up per day). The flagged share moves almost one-for-one with the threshold, so the threshold must be agreed with the business.
3. No city, category or ABC class stands out. The transfer table demonstrates the method that would surface real bottlenecks on real data.

## 7. Limitations and next steps
- Synthetic data: no real patterns, so findings are illustrative.
- Stockout and dead stock are proxy rules, not recorded events.
- Transfer suggestions rank by number of days only; quantity and transport cost are not modelled.
- City names and unit cost are assumptions (see `Assumptions` sheet).
- Next step: run the same workflow on real transactional data.

## 8. Files
- `retail_inventory_analysis.sql`: full SQL with business questions
- `dashboard.xlsx`: Excel workbook (dashboard, pivots, Assumptions, Cleaning_Log)
- `README.md`: this file
