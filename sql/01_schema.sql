DROP VIEW IF EXISTS zepto_unique_catalog;
DROP VIEW IF EXISTS zepto_clean;
DROP TABLE IF EXISTS zepto;

CREATE TABLE zepto (
    sku_id SERIAL PRIMARY KEY,
    category VARCHAR(120),
    name VARCHAR(150) NOT NULL,
    mrp NUMERIC(8, 2),
    discountPercent NUMERIC(5, 2),
    availableQuantity INTEGER,
    discountedSellingPrice NUMERIC(8, 2),
    weightInGms INTEGER,
    outOfStock BOOLEAN,
    quantity INTEGER
);

-- After creating the table, load zepto_v2.csv from the repository root in psql:
-- \copy zepto(category, name, mrp, discountPercent, availableQuantity, discountedSellingPrice, weightInGms, outOfStock, quantity) FROM 'zepto_v2.csv' WITH (FORMAT csv, HEADER true, DELIMITER ',', QUOTE '"', ENCODING 'UTF8');
