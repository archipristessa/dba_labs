-- Повторяемая миграция (R): представление orders_summary
-- Flyway выполняет файл при первом обнаружении и повторно — при изменении контрольной суммы.
-- Поэтому используется CREATE OR REPLACE VIEW: обычный CREATE VIEW упал бы на втором запуске.

CREATE OR REPLACE VIEW orders_summary AS
SELECT c.name                  AS customer_name,
       c.region,
       o.status,
       COUNT(*)                AS order_count,
       SUM(o.total_amount)     AS total_revenue
FROM   customers c
JOIN   orders o ON o.customer_id = c.id
GROUP  BY c.name, c.region, o.status;

-- Примечание: после лаб. 10 (миграция V008) customers.name переименована в full_name,
-- и этот файл обновлён на c.full_name в том же релизе. Здесь — версия для состояния лаб. 09.
