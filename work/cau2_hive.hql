CREATE DATABASE IF NOT EXISTS exam_2001230069;

DROP TABLE IF EXISTS exam_2001230069.shop_transactions_raw;
CREATE EXTERNAL TABLE exam_2001230069.shop_transactions_raw (
  transactionId STRING,
  price STRING,
  quantity STRING,
  customerRegion STRING,
  productType STRING
)
ROW FORMAT DELIMITED FIELDS TERMINATED BY ','
STORED AS TEXTFILE
LOCATION '/exam/2001230069/input'
TBLPROPERTIES ('skip.header.line.count'='1');

SELECT
  COUNT(*) AS total_rows,
  SUM(CASE WHEN transactionId IS NULL OR TRIM(transactionId)=''
    OR price IS NULL OR TRIM(price)=''
    OR quantity IS NULL OR TRIM(quantity)=''
    OR customerRegion IS NULL OR TRIM(customerRegion)=''
    OR productType IS NULL OR TRIM(productType)=''
    THEN 1 ELSE 0 END) AS missing_required,
  SUM(CASE WHEN CAST(TRIM(price) AS DOUBLE) IS NULL
    OR CAST(TRIM(price) AS DOUBLE)<=0 THEN 1 ELSE 0 END) AS bad_price,
  SUM(CASE WHEN quantity IS NULL OR TRIM(quantity)=''
    OR TRIM(quantity) NOT RLIKE '^[0-9]+$'
    OR CAST(TRIM(quantity) AS INT)<=0 THEN 1 ELSE 0 END) AS bad_quantity,
  SUM(CASE WHEN customerRegion IS NULL
    OR TRIM(customerRegion) NOT IN ('North','Central','South','West')
    THEN 1 ELSE 0 END) AS bad_region,
  SUM(CASE WHEN productType IS NULL
    OR TRIM(productType) NOT IN
      ('Books','Clothing','Electronics','Furniture','Grocery','Sports','Stationery','Toys')
    THEN 1 ELSE 0 END) AS bad_product
FROM exam_2001230069.shop_transactions_raw;

DROP TABLE IF EXISTS exam_2001230069.shop_transactions_clean;
CREATE TABLE exam_2001230069.shop_transactions_clean STORED AS ORC AS
SELECT
  TRIM(transactionId) AS transactionId,
  CAST(TRIM(price) AS DOUBLE) AS price,
  CAST(TRIM(quantity) AS INT) AS quantity,
  TRIM(customerRegion) AS customerRegion,
  TRIM(productType) AS productType
FROM exam_2001230069.shop_transactions_raw
WHERE transactionId IS NOT NULL AND TRIM(transactionId)<>''
  AND CAST(TRIM(price) AS DOUBLE)>0
  AND TRIM(quantity) RLIKE '^[0-9]+$'
  AND CAST(TRIM(quantity) AS INT)>0
  AND TRIM(customerRegion) IN ('North','Central','South','West')
  AND TRIM(productType) IN
    ('Books','Clothing','Electronics','Furniture','Grocery','Sports','Stationery','Toys');

SELECT COUNT(*) AS clean_rows
FROM exam_2001230069.shop_transactions_clean;

DROP TABLE IF EXISTS exam_2001230069.q2_top2_per_region;
DROP TABLE IF EXISTS exam_2001230069.q2_region_summary;

CREATE TABLE exam_2001230069.q2_region_summary STORED AS ORC AS
SELECT
  customerRegion,
  productType,
  tx_count,
  total_qty,
  total_revenue,
  ROUND(100.0 * total_revenue /
    SUM(total_revenue) OVER (PARTITION BY customerRegion), 2) AS revenue_share_pct
FROM (
  SELECT
    customerRegion,
    productType,
    COUNT(*) AS tx_count,
    SUM(quantity) AS total_qty,
    SUM(price * quantity) AS total_revenue
  FROM exam_2001230069.shop_transactions_clean
  WHERE quantity >= 2
  GROUP BY customerRegion, productType
) g;

CREATE TABLE exam_2001230069.q2_top2_per_region STORED AS ORC AS
SELECT
  customerRegion, productType, tx_count, total_qty,
  total_revenue, revenue_share_pct, rank_num
FROM (
  SELECT
    customerRegion, productType, tx_count, total_qty,
    total_revenue, revenue_share_pct,
    ROW_NUMBER() OVER (
      PARTITION BY customerRegion
      ORDER BY total_revenue DESC, productType ASC
    ) AS rank_num
  FROM exam_2001230069.q2_region_summary
) ranked
WHERE rank_num <= 2;

SELECT * FROM exam_2001230069.q2_top2_per_region
ORDER BY customerRegion, rank_num;

SELECT customerRegion, ROUND(SUM(revenue_share_pct),2) AS top2_share_pct
FROM exam_2001230069.q2_top2_per_region
GROUP BY customerRegion
ORDER BY customerRegion;

INSERT OVERWRITE DIRECTORY '/exam/2001230069/output/q2_hive_region_summary'
ROW FORMAT DELIMITED FIELDS TERMINATED BY '\t'
SELECT customerRegion, productType, tx_count, total_qty,
       total_revenue, revenue_share_pct
FROM exam_2001230069.q2_region_summary;

INSERT OVERWRITE DIRECTORY '/exam/2001230069/output/q2_hive_top2_per_region'
ROW FORMAT DELIMITED FIELDS TERMINATED BY '\t'
SELECT customerRegion, productType, tx_count, total_qty,
       total_revenue, revenue_share_pct, rank_num
FROM exam_2001230069.q2_top2_per_region;
SELECT
    raw.total_rows,
    clean.clean_rows,
    raw.total_rows - clean.clean_rows AS rejected_rows
FROM
    (SELECT COUNT(*) AS total_rows
     FROM exam_2001230069.shop_transactions_raw) raw
JOIN
    (SELECT COUNT(*) AS clean_rows
     FROM exam_2001230069.shop_transactions_clean) clean
ON 1 = 1;
