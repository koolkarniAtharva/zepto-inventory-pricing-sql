-- 1. Data Quality Audit on Raw Staging Table

-- 1a. Overall record volume and category count
SELECT
    COUNT(*) AS total_raw_rows,
    COUNT(DISTINCT category) AS total_categories,
    COUNT(DISTINCT TRIM(name)) AS distinct_product_names
FROM zepto;

-- 1b. Column-level NULL profile
SELECT
    COUNT(*) FILTER (WHERE category IS NULL) AS null_category,
    COUNT(*) FILTER (WHERE name IS NULL) AS null_name,
    COUNT(*) FILTER (WHERE mrp IS NULL) AS null_mrp,
    COUNT(*) FILTER (WHERE discountPercent IS NULL) AS null_discount_pct,
    COUNT(*) FILTER (WHERE availableQuantity IS NULL) AS null_available_qty,
    COUNT(*) FILTER (WHERE discountedSellingPrice IS NULL) AS null_selling_price,
    COUNT(*) FILTER (WHERE weightInGms IS NULL) AS null_weight_gms,
    COUNT(*) FILTER (WHERE outOfStock IS NULL) AS null_out_of_stock,
    COUNT(*) FILTER (WHERE quantity IS NULL) AS null_quantity
FROM zepto;

-- 1c. Formatting, range, and consistency anomalies
SELECT
    COUNT(*) FILTER (WHERE name <> TRIM(name)) AS names_with_extra_whitespace,
    COUNT(*) FILTER (WHERE mrp <= 0 OR discountedSellingPrice <= 0) AS zero_or_negative_price_rows,
    COUNT(*) FILTER (WHERE discountedSellingPrice > mrp) AS selling_price_above_mrp,
    COUNT(*) FILTER (WHERE weightInGms <= 0) AS zero_weight_rows,
    COUNT(*) FILTER (WHERE quantity <= 0) AS zero_pack_qty_rows,
    COUNT(*) FILTER (WHERE outOfStock = TRUE AND availableQuantity > 0) AS oos_flag_with_positive_qty,
    COUNT(*) FILTER (WHERE outOfStock = FALSE AND availableQuantity = 0) AS in_stock_flag_with_zero_qty
FROM zepto;

-- 1d. Inspect invalid zero-price or zero-weight records
SELECT
    sku_id,
    category,
    TRIM(name) AS product_name,
    mrp,
    discountedSellingPrice,
    weightInGms,
    quantity
FROM zepto
WHERE mrp <= 0
   OR discountedSellingPrice <= 0
   OR weightInGms <= 0;

-- 1e. Exact duplicate rows within the same category
SELECT
    category,
    TRIM(name) AS product_name,
    weightInGms,
    mrp,
    discountedSellingPrice,
    COUNT(*) AS duplicate_count
FROM zepto
GROUP BY
    category,
    TRIM(name),
    mrp,
    discountPercent,
    availableQuantity,
    discountedSellingPrice,
    weightInGms,
    outOfStock,
    quantity
HAVING COUNT(*) > 1;


-- 2. Cross-Category Mirroring Audit
WITH distinct_cat_items AS (
    SELECT DISTINCT
        category,
        TRIM(name) AS product_name,
        weightInGms,
        mrp,
        discountedSellingPrice,
        availableQuantity
    FROM zepto
),
category_sizes AS (
    SELECT
        category,
        COUNT(*) AS unique_rows
    FROM distinct_cat_items
    GROUP BY category
)
SELECT
    a.category AS category_a,
    b.category AS category_b,
    sa.unique_rows AS rows_in_a,
    sb.unique_rows AS rows_in_b,
    COUNT(*) AS identical_listings
FROM distinct_cat_items a
JOIN distinct_cat_items b
    ON a.category < b.category
   AND a.product_name = b.product_name
   AND a.weightInGms = b.weightInGms
   AND a.mrp = b.mrp
   AND a.discountedSellingPrice = b.discountedSellingPrice
   AND a.availableQuantity = b.availableQuantity
JOIN category_sizes sa ON sa.category = a.category
JOIN category_sizes sb ON sb.category = b.category
GROUP BY a.category, b.category, sa.unique_rows, sb.unique_rows
HAVING COUNT(*) = sa.unique_rows
   AND COUNT(*) = sb.unique_rows
ORDER BY identical_listings DESC, category_a, category_b;


-- 3. Cleaned Analytical Views (Non-Destructive & Idempotent)
-- Keeping raw prices in zepto intact ensures re-running this script never divides paise values by 100 twice.
DROP VIEW IF EXISTS zepto_unique_catalog;
DROP VIEW IF EXISTS zepto_clean;

-- 3a. Category-level clean view
CREATE VIEW zepto_clean AS
WITH ranked_within_category AS (
    SELECT
        sku_id,
        category,
        TRIM(name) AS product_name,
        ROUND(mrp / 100.0, 2) AS mrp_rs,
        discountPercent AS discount_percent,
        availableQuantity AS available_quantity,
        ROUND(discountedSellingPrice / 100.0, 2) AS selling_price_rs,
        ROUND((discountedSellingPrice / 100.0) * availableQuantity, 2) AS stock_value_rs,
        weightInGms AS weight_in_gms,
        outOfStock AS out_of_stock,
        quantity AS pack_quantity,
        ROW_NUMBER() OVER (
            PARTITION BY
                category,
                TRIM(name),
                mrp,
                discountPercent,
                availableQuantity,
                discountedSellingPrice,
                weightInGms,
                outOfStock,
                quantity
            ORDER BY sku_id
        ) AS cat_dup_rn
    FROM zepto
    WHERE mrp > 0
      AND discountedSellingPrice > 0
)
SELECT
    sku_id,
    category,
    product_name,
    mrp_rs,
    discount_percent,
    available_quantity,
    selling_price_rs,
    stock_value_rs,
    weight_in_gms,
    out_of_stock,
    pack_quantity
FROM ranked_within_category
WHERE cat_dup_rn = 1;

-- 3b. Store-wide deduplicated SKU view
CREATE VIEW zepto_unique_catalog AS
WITH cross_category_ranked AS (
    SELECT
        sku_id,
        category AS primary_category,
        product_name,
        mrp_rs,
        discount_percent,
        available_quantity,
        selling_price_rs,
        stock_value_rs,
        weight_in_gms,
        out_of_stock,
        pack_quantity,
        COUNT(*) OVER (
            PARTITION BY
                product_name,
                weight_in_gms,
                mrp_rs,
                discount_percent,
                available_quantity,
                selling_price_rs,
                out_of_stock,
                pack_quantity
        ) AS listed_category_count,
        ROW_NUMBER() OVER (
            PARTITION BY
                product_name,
                weight_in_gms,
                mrp_rs,
                discount_percent,
                available_quantity,
                selling_price_rs,
                out_of_stock,
                pack_quantity
            ORDER BY sku_id
        ) AS store_dup_rn
    FROM zepto_clean
)
SELECT
    sku_id,
    primary_category,
    product_name,
    mrp_rs,
    discount_percent,
    available_quantity,
    selling_price_rs,
    stock_value_rs,
    weight_in_gms,
    out_of_stock,
    pack_quantity,
    listed_category_count
FROM cross_category_ranked
WHERE store_dup_rn = 1;
