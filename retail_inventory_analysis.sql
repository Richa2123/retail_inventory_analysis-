/* =====================================================================
   Inventory & Supply Chain : SQL analysis (PostgreSQL)
   Dataset : retail_store_inventory.csv (synthetic practice dataset, 73,100 rows)
   Period  : 2022-01-01 to 2024-01-01 | 5 stores | 20 products | 5 categories

   Business problem
   A retail chain loses sales to out-of-stock items in some places while
   paying to store slow-moving (dead) stock in others. This script builds the
   KPIs, an ABC classification and a stock-transfer view to find the imbalance.

   Assumptions (also documented in the Excel workbook)
   1. Store IDs are mapped to Indian cities (dataset has no city column).
   2. Unit cost is an estimate: price x a fixed % per category.
   3. Stockout  = inventory_level < demand_forecast (proxy, no stockout column).
   4. Dead stock = daily sell-through (units_sold / inventory_level) < 10%.
   5. Demand forecast is used as the proxy for true demand.
   Run order: top to bottom. Raw table is never modified.
   ===================================================================== */


/* =====================================================================
   SECTION 1: SETUP
   Q1. Where does the raw data live, and does the load match the CSV?
   ===================================================================== */
DROP TABLE IF EXISTS inventory_raw;
CREATE TABLE inventory_raw (
    sale_date          DATE,
    store_id           VARCHAR(10),
    product_id         VARCHAR(10),
    category           VARCHAR(30),
    region             VARCHAR(20),
    inventory_level    INT,
    units_sold         INT,
    units_ordered      INT,
    demand_forecast    NUMERIC(10,2),
    price              NUMERIC(10,2),
    discount           INT,
    weather_condition  VARCHAR(20),
    holiday_promotion  INT,
    competitor_pricing NUMERIC(10,2),
    seasonality        VARCHAR(20)
);
-- Import the CSV in pgAdmin: right-click inventory_raw > Import/Export Data
-- (Header ON, delimiter comma). Column order must match the CSV.

-- Q1. How many rows were loaded? (expected: 73100)
SELECT COUNT(*) AS total_rows FROM inventory_raw;

-- Q1b. What does the data look like?
SELECT * FROM inventory_raw LIMIT 10;


/* =====================================================================
   SECTION 2: DATA QUALITY CHECKS (before cleaning)
   ===================================================================== */

-- Q2. Are there missing values in the columns we depend on? (expected: 0)
SELECT COUNT(*) AS null_rows
FROM inventory_raw
WHERE sale_date IS NULL OR store_id IS NULL OR product_id IS NULL
   OR inventory_level IS NULL OR units_sold IS NULL
   OR demand_forecast IS NULL OR price IS NULL;

-- Q3. Is any store-product-date combination repeated? (expected: no rows)
SELECT sale_date, store_id, product_id, COUNT(*) AS copies
FROM inventory_raw
GROUP BY sale_date, store_id, product_id
HAVING COUNT(*) > 1;

-- Q4. How many rows have an impossible (negative) demand forecast? (expected: 673)
SELECT COUNT(*) AS negative_rows
FROM inventory_raw
WHERE demand_forecast < 0;


/* =====================================================================
   SECTION 3: CLEANING AND FEATURE TABLE
   Q5. Can we build one analysis-ready table with fixed negatives, city,
       estimated unit cost, and stockout / dead-stock flags?
   Fixes: negative demand forecast set to 0 (673 rows), column names in
   snake_case, date stored as DATE.
   ===================================================================== */
DROP TABLE IF EXISTS inventory_clean;
CREATE TABLE inventory_clean AS
SELECT
    sale_date,
    EXTRACT(YEAR FROM sale_date)::INT   AS sale_year,
    EXTRACT(MONTH FROM sale_date)::INT  AS sale_month,
    store_id,
    CASE store_id
        WHEN 'S001' THEN 'Mumbai'
        WHEN 'S002' THEN 'Delhi'
        WHEN 'S003' THEN 'Bengaluru'
        WHEN 'S004' THEN 'Jaipur'
        WHEN 'S005' THEN 'Lucknow'
    END AS city,                                         -- assumption 1
    product_id,
    category,
    region,
    inventory_level,
    units_sold,
    units_ordered,
    GREATEST(demand_forecast, 0) AS demand_forecast,     -- negatives capped at 0
    price,
    ROUND(price * CASE category
            WHEN 'Groceries'   THEN 0.75
            WHEN 'Clothing'    THEN 0.60
            WHEN 'Electronics' THEN 0.80
            WHEN 'Furniture'   THEN 0.65
            WHEN 'Toys'        THEN 0.70
        END, 2) AS unit_cost,                            -- assumption 2
    discount,
    weather_condition,
    holiday_promotion,
    competitor_pricing,
    CASE WHEN inventory_level < GREATEST(demand_forecast, 0)
         THEN 1 ELSE 0 END AS stockout_flag,             -- assumption 3
    CASE WHEN units_sold::NUMERIC / inventory_level < 0.10
         THEN 1 ELSE 0 END AS dead_stock_flag            -- assumption 4
FROM inventory_raw;

-- Q5a. Did all rows survive the cleaning? (expected: 73100)
SELECT COUNT(*) AS total_rows FROM inventory_clean;

-- Q5b. Are any negative demand values left? (expected: 0)
SELECT COUNT(*) AS negative_rows FROM inventory_clean WHERE demand_forecast < 0;

-- Q5c. How many rows does each business rule flag? (expected: 2585 and 7446)
SELECT SUM(stockout_flag)   AS stockout_rows,
       SUM(dead_stock_flag) AS dead_stock_rows
FROM inventory_clean;


/* =====================================================================
   SECTION 4: HEADLINE KPIs
   KPI definitions
   - Stockout Rate %   = stockout rows / all rows
   - Fill Rate %       = demand met / total demand (demand met is capped at
                         the forecast so the rate never exceeds 100%)
   - Daily sell-through = units sold / inventory level
                         (comparison metric; a classic annual turnover would be
                         unrealistically high on this synthetic data)
   - Avg daily dead stock value (INR) = dead-stock value / number of days
                         (divided by days so the same stock is not counted
                         once per day)
   ===================================================================== */

-- Q6. What are the overall stockout rate, fill rate, sell-through and
--     average daily dead-stock value?
--     (expected: 3.54 | 95.28 | 0.497 | about 109,070)
SELECT
    ROUND(100.0 * SUM(stockout_flag) / COUNT(*), 2) AS stockout_rate_pct,
    ROUND(100.0 * SUM(LEAST(units_sold, demand_forecast))
          / NULLIF(SUM(demand_forecast), 0), 2) AS fill_rate_pct,
    ROUND(SUM(units_sold)::NUMERIC / SUM(inventory_level), 3) AS daily_sell_through,
    ROUND(SUM(CASE WHEN dead_stock_flag = 1
                   THEN inventory_level * unit_cost END)
          / COUNT(DISTINCT sale_date), 0) AS avg_daily_dead_stock_value
FROM inventory_clean;

-- Q7. Which city has the highest stockout rate, and which holds the most
--     dead stock?
SELECT
    city,
    ROUND(100.0 * SUM(stockout_flag) / COUNT(*), 2) AS stockout_rate_pct,
    ROUND(100.0 * SUM(LEAST(units_sold, demand_forecast))
          / NULLIF(SUM(demand_forecast), 0), 2) AS fill_rate_pct,
    ROUND(SUM(units_sold)::NUMERIC / SUM(inventory_level), 3) AS daily_sell_through,
    ROUND(SUM(CASE WHEN dead_stock_flag = 1
                   THEN inventory_level * unit_cost END)
          / COUNT(DISTINCT sale_date), 0) AS avg_daily_dead_stock_value
FROM inventory_clean
GROUP BY city
ORDER BY stockout_rate_pct DESC;

-- Q8. Which product category has the highest stockout rate?
SELECT
    category,
    ROUND(100.0 * SUM(stockout_flag) / COUNT(*), 2) AS stockout_rate_pct,
    ROUND(100.0 * SUM(LEAST(units_sold, demand_forecast))
          / NULLIF(SUM(demand_forecast), 0), 2) AS fill_rate_pct,
    ROUND(SUM(units_sold)::NUMERIC / SUM(inventory_level), 3) AS daily_sell_through,
    ROUND(SUM(CASE WHEN dead_stock_flag = 1
                   THEN inventory_level * unit_cost END)
          / COUNT(DISTINCT sale_date), 0) AS avg_daily_dead_stock_value
FROM inventory_clean
GROUP BY category
ORDER BY stockout_rate_pct DESC;

-- Q9. What is the estimated sales value lost to stockouts, and how big is it
--     relative to total sales? (expected: about 951,717 and 0.17 %)
--     Lost sales = units short of forecast demand x price, on stockout days.
SELECT
    ROUND(SUM(GREATEST(demand_forecast - inventory_level, 0) * price), 0) AS est_lost_sales,
    ROUND(100.0 * SUM(GREATEST(demand_forecast - inventory_level, 0) * price)
          / SUM(units_sold * price), 2) AS lost_sales_pct_of_sales
FROM inventory_clean;


/* =====================================================================
   SECTION 5: STORE-PRODUCT HOTSPOTS
   ===================================================================== */

-- Q10. Which 5 store-product combinations had the most stockout days?
SELECT store_id, product_id, SUM(stockout_flag) AS stockout_rows
FROM inventory_clean
GROUP BY store_id, product_id
ORDER BY stockout_rows DESC, store_id, product_id
LIMIT 5;

-- Q11. Which 5 store-product combinations had the most dead-stock days?
SELECT store_id, product_id, SUM(dead_stock_flag) AS dead_stock_rows
FROM inventory_clean
GROUP BY store_id, product_id
ORDER BY dead_stock_rows DESC, store_id, product_id
LIMIT 5;


/* =====================================================================
   SECTION 6: ABC ANALYSIS
   Rule: rank products by sales value (units_sold x price).
         A = first products reaching 80% of cumulative sales,
         B = next up to 95%, C = the rest.
   ===================================================================== */

-- Q12. Which products are class A, B or C by sales value?
--      (expected on this data: 16 A, 3 B, 1 C)
DROP TABLE IF EXISTS product_abc;
CREATE TABLE product_abc AS
WITH product_sales AS (
    SELECT product_id,
           SUM(units_sold * price) AS sales_value
    FROM inventory_clean
    GROUP BY product_id
),
ranked AS (
    SELECT product_id,
           sales_value,
           100.0 * sales_value / SUM(sales_value) OVER () AS pct_share,
           100.0 * SUM(sales_value) OVER (ORDER BY sales_value DESC)
                 / SUM(sales_value) OVER () AS cum_pct
    FROM product_sales
)
SELECT product_id,
       ROUND(sales_value, 0)  AS sales_value,
       ROUND(pct_share, 2)    AS pct_share,
       ROUND(cum_pct, 2)      AS cum_pct,
       CASE WHEN cum_pct - pct_share < 80 THEN 'A'
            WHEN cum_pct - pct_share < 95 THEN 'B'
            ELSE 'C' END      AS abc_class
FROM ranked;

SELECT * FROM product_abc ORDER BY sales_value DESC;

-- Q13. Do stockout rate, fill rate and dead stock differ across ABC classes?
--      Note: every product contributes about 5% of sales in this synthetic
--      data, so the classes are not strongly differentiated.
SELECT
    a.abc_class,
    COUNT(DISTINCT a.product_id) AS products,
    ROUND(100.0 * SUM(c.stockout_flag) / COUNT(*), 2) AS stockout_rate_pct,
    ROUND(100.0 * SUM(LEAST(c.units_sold, c.demand_forecast))
          / NULLIF(SUM(c.demand_forecast), 0), 2) AS fill_rate_pct,
    ROUND(SUM(CASE WHEN c.dead_stock_flag = 1
                   THEN c.inventory_level * c.unit_cost END)
          / COUNT(DISTINCT c.sale_date), 0) AS avg_daily_dead_stock_value
FROM inventory_clean c
JOIN product_abc a ON c.product_id = a.product_id
GROUP BY a.abc_class
ORDER BY a.abc_class;


/* =====================================================================
   SECTION 7: TREND
   ===================================================================== */

-- Q14. How do the stockout rate and the average daily dead-stock value move
--      month by month? (24 rows expected)
--      2024-01-01 is excluded: it holds only one day and would distort the trend.
SELECT
    sale_year,
    sale_month,
    ROUND(100.0 * SUM(stockout_flag) / COUNT(*), 2) AS stockout_rate_pct,
    ROUND(SUM(CASE WHEN dead_stock_flag = 1
                   THEN inventory_level * unit_cost END)
          / COUNT(DISTINCT sale_date), 0) AS avg_daily_dead_stock_value
FROM inventory_clean
WHERE sale_date < '2024-01-01'
GROUP BY sale_year, sale_month
ORDER BY sale_year, sale_month;


/* =====================================================================
   SECTION 8: STOCK TRANSFER RECOMMENDATION
   Q15. For each product, which store had the most stockout days (receiver)
        and which store had the most dead-stock days (donor) in the last
        3 months, so stock can move from donor to receiver before buying more?
   Limitation: ranks by number of days only; quantity and transport cost are
   not modelled. On this synthetic data it demonstrates the method.
   ===================================================================== */
WITH stats AS (
    SELECT product_id, store_id, city,
           SUM(stockout_flag)   AS stockout_days,
           SUM(dead_stock_flag) AS dead_stock_days
    FROM inventory_clean
    WHERE sale_date >= '2023-10-01' AND sale_date < '2024-01-01'
    GROUP BY product_id, store_id, city
),
receiver AS (
    SELECT product_id, store_id, city, stockout_days,
           ROW_NUMBER() OVER (PARTITION BY product_id
                              ORDER BY stockout_days DESC, store_id) AS rn
    FROM stats
),
donor AS (
    SELECT product_id, store_id, city, dead_stock_days,
           ROW_NUMBER() OVER (PARTITION BY product_id
                              ORDER BY dead_stock_days DESC, store_id) AS rn
    FROM stats
)
SELECT r.product_id,
       d.city AS transfer_from, d.dead_stock_days,
       r.city AS transfer_to,   r.stockout_days
FROM receiver r
JOIN donor d ON r.product_id = d.product_id
            AND r.rn = 1 AND d.rn = 1
WHERE r.store_id <> d.store_id
ORDER BY r.stockout_days DESC, r.product_id;


/* =====================================================================
   SECTION 9: SENSITIVITY CHECK
   Q16. How much does the dead-stock result depend on the 10% threshold?
   Finding: the flagged share moves almost one-for-one with the threshold
   (10% flags about 10%, 15% about 15%), so the threshold is a business
   decision and not something the data decides on its own.
   ===================================================================== */
SELECT
    t.threshold,
    ROUND(100.0 * SUM(CASE WHEN c.units_sold::NUMERIC / c.inventory_level < t.threshold
                           THEN 1 ELSE 0 END) / COUNT(*), 2) AS flagged_pct_of_rows
FROM inventory_clean c
CROSS JOIN (VALUES (0.10), (0.15), (0.20)) AS t(threshold)
GROUP BY t.threshold
ORDER BY t.threshold;


/* =====================================================================
   SECTION 10: EXPORT TABLE FOR THE EXCEL DASHBOARD
   Q17. Can we hand Excel one flat table with the ABC class, fulfilled units,
        dead-stock value, lost-sales value and inventory value?
   Export it: right-click inventory_dashboard > Import/Export Data > Export,
   CSV, header ON. (Expected: 73100 rows.)
   ===================================================================== */
DROP TABLE IF EXISTS inventory_dashboard;
CREATE TABLE inventory_dashboard AS
SELECT
    c.*,
    a.abc_class,
    LEAST(c.units_sold, c.demand_forecast) AS fulfilled_units,
    CASE WHEN c.dead_stock_flag = 1
         THEN c.inventory_level * c.unit_cost
         ELSE 0 END AS dead_stock_value,
    GREATEST(c.demand_forecast - c.inventory_level, 0) * c.price AS lost_sales_value,
    c.inventory_level * c.unit_cost AS inventory_value
FROM inventory_clean c
JOIN product_abc a ON c.product_id = a.product_id;

SELECT COUNT(*) AS exported_rows FROM inventory_dashboard;
