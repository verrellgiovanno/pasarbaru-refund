-- PasarBaru L4 (BigQuery): one row per completed order by a regular customer

-- Step 1: Create deduplicated orders table
CREATE OR REPLACE TABLE orders_dedup AS
SELECT *
FROM (SELECT DISTINCT * FROM orders)
WHERE TRUE
QUALIFY ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY delivered_ts DESC) = 1;

-- Step 2: Create final clean orders table
CREATE OR REPLACE TABLE orders_clean AS
WITH items AS (
  SELECT order_id, COUNT(*) AS n_lines,
         SUM(CASE WHEN qty > 0 THEN qty * unit_price ELSE 0 END) AS items_value,
         MAX(CASE WHEN category = 'fresh' THEN 1 ELSE 0 END) AS has_fresh,
         MAX(CASE WHEN qty < 0 THEN 1 ELSE 0 END) AS has_negative_line
  FROM order_items GROUP BY order_id
),
refunded_orders AS (SELECT DISTINCT order_id AS refunded_order_id FROM refunds)
SELECT o.order_id, o.customer_id, o.order_ts,
       FORMAT_TIMESTAMP('%Y-%m', o.order_ts) AS order_month, o.warehouse,
       COALESCE(o.courier_id, CASE WHEN i.has_fresh = 1 THEN 'C01' ELSE 'C02' END) AS courier_id,
       o.courier_id IS NULL AS courier_imputed,
       i.n_lines, i.items_value, i.has_fresh, i.has_negative_line,
       o.delivered_ts < o.order_ts AS bad_delivery_ts,
       r.refunded_order_id IS NOT NULL AS refunded
FROM orders_dedup o
JOIN items i USING (order_id)
JOIN customers c USING (customer_id)
LEFT JOIN refunded_orders r ON r.refunded_order_id = o.order_id
WHERE o.order_status = 'completed'
  AND c.account_type = 'regular';
