-- Q1. Store-Wide Inventory Valuation: Raw Category Sum vs. Deduplicated Catalog
WITH raw_summary AS (
    SELECT
        COUNT(*) AS listing_rows,
        SUM(available_quantity) AS total_units_raw,
        ROUND(SUM(stock_value_rs), 2) AS stock_value_raw_rs
    FROM zepto_clean
),
dedup_summary AS (
    SELECT
        COUNT(*) AS unique_skus,
        SUM(available_quantity) AS total_units_dedup,
        ROUND(SUM(stock_value_rs), 2) AS stock_value_dedup_rs
    FROM zepto_unique_catalog
)
SELECT
    r.listing_rows,
    d.unique_skus,
    r.total_units_raw,
    d.total_units_dedup,
    r.stock_value_raw_rs,
    d.stock_value_dedup_rs,
    ROUND(r.stock_value_raw_rs / NULLIF(d.stock_value_dedup_rs, 0), 2) AS inflation_multiplier
FROM raw_summary r
CROSS JOIN dedup_summary d;


-- Q2. Category Stock Health & Out-of-Stock Exposure
WITH category_metrics AS (
    SELECT
        category,
        COUNT(*) AS sku_count,
        COUNT(*) FILTER (WHERE out_of_stock = TRUE) AS out_of_stock_skus,
        COUNT(*) FILTER (WHERE out_of_stock = FALSE AND available_quantity <= 2) AS low_stock_skus,
        SUM(available_quantity) AS total_units,
        ROUND(SUM(stock_value_rs), 2) AS category_stock_value_rs
    FROM zepto_clean
    GROUP BY category
)
SELECT
    category,
    sku_count,
    out_of_stock_skus,
    ROUND(100.0 * out_of_stock_skus / sku_count, 2) AS oos_rate_pct,
    low_stock_skus,
    ROUND(100.0 * (out_of_stock_skus + low_stock_skus) / sku_count, 2) AS at_risk_rate_pct,
    total_units,
    category_stock_value_rs
FROM category_metrics
ORDER BY oos_rate_pct DESC, category_stock_value_rs DESC;


-- Q3. High-MRP Out-of-Stock Products Ranked Within Primary Category
WITH ranked_oos AS (
    SELECT
        primary_category,
        product_name,
        mrp_rs,
        selling_price_rs,
        discount_percent,
        listed_category_count,
        DENSE_RANK() OVER (
            PARTITION BY primary_category
            ORDER BY mrp_rs DESC, product_name
        ) AS mrp_rank
    FROM zepto_unique_catalog
    WHERE out_of_stock = TRUE
      AND mrp_rs >= 200
)
SELECT
    primary_category,
    mrp_rank,
    product_name,
    mrp_rs,
    selling_price_rs,
    discount_percent,
    listed_category_count
FROM ranked_oos
WHERE mrp_rank <= 2
ORDER BY primary_category, mrp_rank, product_name;


-- Q4. Pareto Analysis: Inventory Value Concentration Across In-Stock SKUs
WITH sku_cumulative AS (
    SELECT
        sku_id,
        primary_category,
        product_name,
        available_quantity,
        selling_price_rs,
        stock_value_rs,
        ROW_NUMBER() OVER (ORDER BY stock_value_rs DESC, sku_id) AS value_rank,
        COUNT(*) OVER () AS total_in_stock_skus,
        SUM(stock_value_rs) OVER () AS total_store_value_rs,
        SUM(stock_value_rs) OVER (
            ORDER BY stock_value_rs DESC, sku_id
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS running_value_rs
    FROM zepto_unique_catalog
    WHERE out_of_stock = FALSE
      AND stock_value_rs > 0
),
sku_shares AS (
    SELECT
        *,
        ROUND(100.0 * value_rank / total_in_stock_skus, 2) AS cumulative_sku_pct,
        ROUND(100.0 * running_value_rs / NULLIF(total_store_value_rs, 0), 2) AS cumulative_value_pct
    FROM sku_cumulative
)
SELECT
    'Top 50% of inventory value' AS pareto_threshold,
    MIN(value_rank) AS skus_required,
    MAX(total_in_stock_skus) AS total_in_stock_skus,
    ROUND(100.0 * MIN(value_rank) / MAX(total_in_stock_skus), 2) AS pct_of_in_stock_skus,
    MIN(running_value_rs) AS cumulative_value_rs,
    MAX(total_store_value_rs) AS total_store_value_rs
FROM sku_shares
WHERE cumulative_value_pct >= 50.0

UNION ALL

SELECT
    'Top 80% of inventory value' AS pareto_threshold,
    MIN(value_rank) AS skus_required,
    MAX(total_in_stock_skus) AS total_in_stock_skus,
    ROUND(100.0 * MIN(value_rank) / MAX(total_in_stock_skus), 2) AS pct_of_in_stock_skus,
    MIN(running_value_rs) AS cumulative_value_rs,
    MAX(total_store_value_rs) AS total_store_value_rs
FROM sku_shares
WHERE cumulative_value_pct >= 80.0;


-- Q5. Stock Depth, Physical Weight & Stockout Rate by Pack Weight Tier
WITH weight_segmented AS (
    SELECT
        *,
        CASE
            WHEN weight_in_gms = 0 THEN '0. Unweighed (0g)'
            WHEN weight_in_gms < 250 THEN '1. Light (< 250g)'
            WHEN weight_in_gms < 1000 THEN '2. Standard (250g - 999g)'
            WHEN weight_in_gms < 3000 THEN '3. Family (1kg - 2.9kg)'
            ELSE '4. Bulk (3kg+)'
        END AS weight_tier
    FROM zepto_unique_catalog
)
SELECT
    weight_tier,
    COUNT(*) AS unique_skus,
    COUNT(*) FILTER (WHERE out_of_stock = TRUE) AS oos_skus,
    ROUND(100.0 * COUNT(*) FILTER (WHERE out_of_stock = TRUE) / COUNT(*), 2) AS oos_rate_pct,
    ROUND(AVG(available_quantity) FILTER (WHERE out_of_stock = FALSE), 2) AS avg_in_stock_qty,
    ROUND(SUM(weight_in_gms * available_quantity) / 1000.0, 2) AS total_inventory_weight_kg,
    ROUND(SUM(stock_value_rs), 2) AS total_stock_value_rs
FROM weight_segmented
GROUP BY weight_tier
ORDER BY weight_tier;


-- Q6. Cross-Listing Breadth vs. Stock Availability
SELECT
    CASE
        WHEN listed_category_count = 1 THEN '1 category'
        WHEN listed_category_count = 2 THEN '2 categories'
        ELSE '3+ categories'
    END AS listing_breadth,
    COUNT(*) AS unique_skus,
    ROUND(100.0 * COUNT(*) FILTER (WHERE out_of_stock = TRUE) / COUNT(*), 2) AS oos_rate_pct,
    ROUND(AVG(available_quantity), 2) AS avg_available_qty,
    ROUND(AVG(mrp_rs), 2) AS avg_mrp_rs,
    ROUND(SUM(stock_value_rs), 2) AS total_stock_value_rs
FROM zepto_unique_catalog
GROUP BY
    CASE
        WHEN listed_category_count = 1 THEN '1 category'
        WHEN listed_category_count = 2 THEN '2 categories'
        ELSE '3+ categories'
    END
ORDER BY listing_breadth;
