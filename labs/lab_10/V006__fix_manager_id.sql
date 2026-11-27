-- Миграция V006: фикс миграции V005 (некорректный manager_id)
-- V005 добавляла orders.manager_id INTEGER NOT NULL одним ALTER TABLE и падала
-- на существующих строках: column "manager_id" of relation "orders" contains null values.
-- Исправление выпускается новой версией, отредактировать V005 нельзя.

-- ШАГ 1: добавить колонку, если V005 не успела этого сделать.
-- IF NOT EXISTS делает шаг безопасным при любом состоянии после отката V005.
ALTER TABLE orders
    ADD COLUMN IF NOT EXISTS manager_id INTEGER;

-- ШАГ 2: исправить некорректные значения.
-- 0 — служебное значение «менеджер не назначен»; в реальной схеме
-- здесь был бы внешний ключ на таблицу managers(employee_id).
UPDATE orders
SET manager_id = 0
WHERE manager_id IS NULL OR manager_id < 0;

-- ШАГ 3: убедиться, что некорректных значений не осталось (аналог проверки FK).
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM orders WHERE manager_id IS NULL OR manager_id < 0) THEN
        RAISE EXCEPTION 'manager_id still contains NULL or negative values';
    END IF;
END $$;

-- ШАГ 4: запретить NULL на постоянной основе.
ALTER TABLE orders
    ALTER COLUMN manager_id SET NOT NULL;
