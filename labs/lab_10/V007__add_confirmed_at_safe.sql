-- Миграция V007: ADD NOT NULL безопасно (zero-downtime, 3 шага)
-- Одним запросом ALTER TABLE orders ADD COLUMN confirmed_at TIMESTAMPTZ NOT NULL DEFAULT now()
-- делать нельзя: на объёмах это блокирует таблицу на всё время заполнения строк.

-- ШАГ 1: Добавить колонку nullable (без DEFAULT — таблица не переписывается)
ALTER TABLE orders
    ADD COLUMN confirmed_at TIMESTAMPTZ;

-- ШАГ 2: Заполнить существующие данные
-- В production — батчами по 10-50 тыс. строк, чтобы не держать долгую транзакцию и bloat.
UPDATE orders
SET confirmed_at = created_at
WHERE confirmed_at IS NULL;

-- ШАГ 3: Установить NOT NULL (быстро: ограничение проверяется по уже заполненным данным)
ALTER TABLE orders
    ALTER COLUMN confirmed_at SET NOT NULL;
