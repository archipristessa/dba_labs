-- Миграция V008: RENAME COLUMN безопасно (zero-downtime, 5 шагов)
-- customers.name → customers.full_name. ALTER TABLE ... RENAME COLUMN мгновенно
-- ломает старый код приложения, поэтому колонка переносится в два релиза.

-- ШАГ 1: Добавить новую колонку
ALTER TABLE customers
    ADD COLUMN full_name TEXT;

-- ШАГ 2: Скопировать данные
UPDATE customers
SET full_name = name;

-- ШАГ 3: Установить NOT NULL
ALTER TABLE customers
    ALTER COLUMN full_name SET NOT NULL;

-- ШАГ 4: Переключить зависимое представление с name на full_name
-- (иначе DROP COLUMN name упадёт: orders_summary зависит от старой колонки).
-- В production шаги 4-5 выносят в следующий релиз, когда приложение читает full_name.
CREATE OR REPLACE VIEW orders_summary AS
SELECT c.full_name AS customer_name,
       c.region,
       o.status,
       COUNT(*)            AS order_count,
       SUM(o.total_amount) AS total_revenue
FROM   customers c
JOIN   orders o ON o.customer_id = c.id
GROUP  BY c.full_name, c.region, o.status;

-- ШАГ 5: Удалить старую колонку
ALTER TABLE customers
    DROP COLUMN name;
