# Zepto Inventory & Pricing Analysis (PostgreSQL)

SQL analysis of a quick-commerce grocery catalog (`zepto_v2.csv`) covering data quality auditing, cross-category deduplication, inventory risk, and unit-pricing economics in PostgreSQL.

## Repository Structure

```text
zepto-inventory-pricing-sql/
├── README.md
├── zepto_v2.csv
└── sql/
    ├── 01_schema.sql
    ├── 02_audit_and_cleaning.sql
    ├── 03_inventory_analysis.sql
    └── 04_pricing_and_unit_economics.sql
```

## Database Schema

Raw records are loaded into the `zepto` staging table (`3,732` rows across `14` categories):

| Column | Type | Description |
| --- | --- | --- |
| `sku_id` | `SERIAL PRIMARY KEY` | Surrogate row identifier |
| `category` | `VARCHAR(120)` | Storefront category label |
| `name` | `VARCHAR(150)` | Product title |
| `mrp` | `NUMERIC(8,2)` | Maximum retail price (stored in paise in raw CSV) |
| `discountPercent` | `NUMERIC(5,2)` | Listed discount percentage |
| `availableQuantity` | `INTEGER` | Units currently in stock |
| `discountedSellingPrice` | `NUMERIC(8,2)` | Selling price after discount (in paise in raw CSV) |
| `weightInGms` | `INTEGER` | Pack weight in grams (`0` for non-gram items) |
| `outOfStock` | `BOOLEAN` | Stock availability flag |
| `quantity` | `INTEGER` | Pack unit count or loose gram measure |

Rather than mutating raw prices destructively, `02_audit_and_cleaning.sql` creates two non-destructive views:
- `zepto_clean`: trims product names, filters invalid zero-price rows, converts paise to INR, and removes within-category exact duplicates (`3,729` rows).
- `zepto_unique_catalog`: deduplicates mirrored/cross-listed products across categories while tracking `listed_category_count` (`1,800` unique valid SKUs).

## Key Findings

### 1. Data Quality & Mirrored Categories
- **Cross-category mirroring inflates totals by 2.12x:** Four category groups contain identical product sets (`Cooking Essentials` = `Munchies`, `Chocolates & Candies` = `Ice Cream & Desserts` = `Packaged Food`, `Paan Corner` = `Personal Care`, and `Beverages` = `Dairy, Bread & Batter`). Summing across raw category listings gives ₹22,41,460.60 (`14,947` units), whereas the deduplicated store catalog holds ₹10,58,453.60 (`7,196` units).
- **Formatting & edge cases:** `296` rows had trailing whitespace in `name`, `1` row had `mrp = 0`, `4` cosmetic rows had `weightInGms = 0` (requiring `NULLIF` guards in unit-price queries), and `2` redundant within-category duplicate rows existed (`Listerine Cool Mint Mouthwash - Mild Taste`).

### 2. Inventory & Stockout Risk
- **Highest stockout pressure:** `Biscuits` shows the highest out-of-stock rate at `28.57%` (`42 / 147` SKUs), followed by `Beverages` / `Dairy, Bread & Batter` (`21.71%`). In `Meats, Fish & Eggs`, `52.38%` of SKUs are either out of stock (`19.05%`) or critically low at `1–2` units (`33.33%`).
- **Pareto concentration:** Among `1,583` in-stock unique SKUs, `288` SKUs (`18.19%`) account for `50%` of total stocked value, and `710` SKUs (`44.85%`) account for `80%`.

### 3. Pricing & Unit Economics
- **Discount tier vs. stockout pattern:** Full-price items (`0%` discount, `29.78%` of unique SKUs) have the highest out-of-stock rate (`16.04%`), compared to `6.11%` for `11%–20%` discounted items. Deep discounts (`>20%`) target higher-MRP items (avg MRP ₹237.02 vs. ₹136.25 at `0%` discount).
- **Multi-pack "bulk penalties":** Across products sold in multiple pack sizes, `24` pack-size comparisons charge `>2%` more per `100g` for the larger pack than the smaller pack (for example, `Pillsbury Atta/Godihittu - Chakki Fresh` at ₹4.70/100g for `2kg` vs. ₹5.50/100g for `5kg`, and `Fortune Soyabean Oil` at ₹18.10/100g for `1kg` vs. ₹19.98/100g for `5kg`).
- **Discount rounding behavior:** Listed `discountPercent` values match `FLOOR((mrp - discountedSellingPrice) / mrp * 100)`, staying within `0.99` percentage points of exact price math across the catalog.

## Running Locally

Requires PostgreSQL (`psql`). Run from the repository root:

```bash
createdb zepto_analysis
psql -d zepto_analysis -f sql/01_schema.sql
```

Import `zepto_v2.csv` inside `psql` (run from the repository root):

```sql
\copy zepto(category, name, mrp, discountPercent, availableQuantity, discountedSellingPrice, weightInGms, outOfStock, quantity) FROM 'zepto_v2.csv' WITH (FORMAT csv, HEADER true, DELIMITER ',', QUOTE '"', ENCODING 'UTF8');
```

Run the audit, view creation, and analysis scripts:

```bash
psql -d zepto_analysis -f sql/02_audit_and_cleaning.sql
psql -d zepto_analysis -f sql/03_inventory_analysis.sql
psql -d zepto_analysis -f sql/04_pricing_and_unit_economics.sql
```
