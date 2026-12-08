-- Q1. Category Pricing Structure & Full-Price SKU Share
SELECT
    category,
    COUNT(*) AS sku_count,
    ROUND(AVG(mrp_rs), 2) AS avg_mrp_rs,
    ROUND(AVG(selling_price_rs), 2) AS avg_selling_price_rs,
    ROUND(AVG(discount_percent), 2) AS avg_discount_pct,
    MAX(discount_percent) AS max_discount_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE discount_percent = 0) / COUNT(*), 2) AS zero_discount_share_pct
FROM zepto_clean
GROUP BY category
ORDER BY avg_discount_pct DESC, avg_mrp_rs DESC;


-- Q2. Top 2 Discounted SKUs Within Each Category
WITH ranked_discounts AS (
    SELECT
        category,
        product_name,
        mrp_rs,
        selling_price_rs,
        discount_percent,
        out_of_stock,
        ROW_NUMBER() OVER (
            PARTITION BY category
            ORDER BY discount_percent DESC, mrp_rs DESC, product_name
        ) AS discount_rank
    FROM zepto_clean
)
SELECT
    category,
    discount_rank,
    product_name,
    mrp_rs,
    selling_price_rs,
    discount_percent,
    out_of_stock
FROM ranked_discounts
WHERE discount_rank <= 2
ORDER BY category, discount_rank;


-- Q3. Discount Tier vs. Price Positioning & Stockout Rate
WITH tiered AS (
    SELECT
        *,
        CASE
            WHEN discount_percent = 0 THEN '1. 0% (Full Price)'
            WHEN discount_percent <= 10 THEN '2. 1% - 10%'
            WHEN discount_percent <= 20 THEN '3. 11% - 20%'
            ELSE '4. > 20%'
        END AS discount_tier
    FROM zepto_unique_catalog
)
SELECT
    discount_tier,
    COUNT(*) AS unique_skus,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS catalog_share_pct,
    ROUND(AVG(mrp_rs), 2) AS avg_mrp_rs,
    ROUND(AVG(selling_price_rs), 2) AS avg_selling_price_rs,
    ROUND(100.0 * COUNT(*) FILTER (WHERE out_of_stock = TRUE) / COUNT(*), 2) AS oos_rate_pct,
    ROUND(AVG(available_quantity), 2) AS avg_available_qty
FROM tiered
GROUP BY discount_tier
ORDER BY discount_tier;


-- Q4. Best Unit-Value Products (Price per 100g) Across Staple Categories
-- Filters >= 100g packs to avoid single-sachet or loose-piece unit distortion.
WITH unit_priced AS (
    SELECT
        category,
        product_name,
        weight_in_gms,
        selling_price_rs,
        ROUND((selling_price_rs / NULLIF(weight_in_gms, 0)) * 100.0, 2) AS price_per_100g_rs,
        DENSE_RANK() OVER (
            PARTITION BY category
            ORDER BY (selling_price_rs / NULLIF(weight_in_gms, 0)) ASC, product_name
        ) AS value_rank
    FROM zepto_clean
    WHERE weight_in_gms >= 100
      AND out_of_stock = FALSE
      AND category IN ('Cooking Essentials', 'Fruits & Vegetables', 'Dairy, Bread & Batter')
)
SELECT
    category,
    value_rank,
    product_name,
    weight_in_gms,
    selling_price_rs,
    price_per_100g_rs
FROM unit_priced
WHERE value_rank <= 5
ORDER BY category, value_rank, product_name;


-- Q5. Multi-Pack Unit Economics: Detecting "Bulk Penalties"
WITH pack_variants AS (
    SELECT
        product_name,
        weight_in_gms,
        MIN(selling_price_rs) AS best_selling_price_rs,
        ROUND((MIN(selling_price_rs) / NULLIF(weight_in_gms, 0)) * 100.0, 2) AS price_per_100g_rs
    FROM zepto_unique_catalog
    WHERE weight_in_gms >= 50
    GROUP BY product_name, weight_in_gms
)
SELECT
    s.product_name,
    s.weight_in_gms AS small_pack_gms,
    s.best_selling_price_rs AS small_pack_rs,
    s.price_per_100g_rs AS small_per_100g_rs,
    l.weight_in_gms AS large_pack_gms,
    l.best_selling_price_rs AS large_pack_rs,
    l.price_per_100g_rs AS large_per_100g_rs,
    ROUND(
        100.0 * (l.price_per_100g_rs - s.price_per_100g_rs) / NULLIF(s.price_per_100g_rs, 0),
        2
    ) AS bulk_premium_pct
FROM pack_variants s
JOIN pack_variants l
    ON s.product_name = l.product_name
   AND s.weight_in_gms < l.weight_in_gms
WHERE l.price_per_100g_rs > s.price_per_100g_rs * 1.02
ORDER BY bulk_premium_pct DESC, s.product_name;


-- Q6. Listed Discount Integrity vs. Computed Price Discount
WITH discount_check AS (
    SELECT
        product_name,
        primary_category,
        mrp_rs,
        selling_price_rs,
        discount_percent AS listed_discount_pct,
        ROUND(100.0 * (mrp_rs - selling_price_rs) / NULLIF(mrp_rs, 0), 2) AS actual_discount_pct
    FROM zepto_unique_catalog
)
SELECT
    product_name,
    primary_category,
    mrp_rs,
    selling_price_rs,
    listed_discount_pct,
    actual_discount_pct,
    ROUND(ABS(actual_discount_pct - listed_discount_pct), 2) AS abs_variance_pct
FROM discount_check
ORDER BY abs_variance_pct DESC, mrp_rs DESC
LIMIT 15;


-- Q7. Top 15 Brands by Unique Assortment, Discounting & Stockout Rate
WITH brand_normalized AS (
    SELECT
        *,
        CASE
            WHEN product_name LIKE 'Popular Essentials %' THEN 'Popular Essentials'
            WHEN product_name LIKE 'The Bake Shop %' THEN 'The Bake Shop'
            WHEN product_name LIKE 'The Whole Truth%' THEN 'The Whole Truth'
            WHEN product_name LIKE 'The Laughing Cow %' THEN 'The Laughing Cow'
            WHEN product_name LIKE '24 Mantra %' THEN '24 Mantra'
            WHEN product_name LIKE 'Mother''s Recipe %' THEN 'Mother''s Recipe'
            WHEN product_name LIKE 'Kitchens Of India %' THEN 'Kitchens Of India'
            WHEN product_name LIKE 'Om Bhakti %' THEN 'Om Bhakti'
            WHEN product_name LIKE 'Kelloggs %' THEN 'Kellogg''s'
            ELSE SPLIT_PART(product_name, ' ', 1)
        END AS brand_name
    FROM zepto_unique_catalog
)
SELECT
    brand_name,
    COUNT(*) AS unique_skus,
    COUNT(*) FILTER (WHERE out_of_stock = TRUE) AS oos_skus,
    ROUND(100.0 * COUNT(*) FILTER (WHERE out_of_stock = TRUE) / COUNT(*), 2) AS oos_rate_pct,
    ROUND(AVG(mrp_rs), 2) AS avg_mrp_rs,
    ROUND(AVG(discount_percent), 2) AS avg_discount_pct,
    ROUND(SUM(stock_value_rs), 2) AS total_stock_value_rs
FROM brand_normalized
GROUP BY brand_name
HAVING COUNT(*) >= 15
ORDER BY unique_skus DESC, total_stock_value_rs DESC
LIMIT 15;
