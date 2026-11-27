-- Миграция V003: создать таблицу promo_codes и связь с orders
-- Версия: 003. Тип: DDL + DML.

-- 1. Создать таблицу promo_codes
CREATE TABLE promo_codes (
    id           SERIAL PRIMARY KEY,
    code         TEXT NOT NULL UNIQUE,
    discount_pct NUMERIC(5,2) NOT NULL CHECK (discount_pct BETWEEN 1 AND 99),
    valid_until  DATE,
    is_active    BOOLEAN NOT NULL DEFAULT TRUE
);

-- 2. Добавить promo_code_id в orders (NULL — заказ без промокода)
ALTER TABLE orders
    ADD COLUMN promo_code_id INTEGER REFERENCES promo_codes(id);

-- 3. Индекс для быстрого поиска заказов по промокоду.
--    PostgreSQL не создаёт индексы по внешним ключам автоматически,
--    а без него проверка FK при удалении промокода идёт Seq Scan по orders.
CREATE INDEX idx_orders_promo_code_id ON orders(promo_code_id);

-- 4. Вставить тестовые промокоды
INSERT INTO promo_codes (code, discount_pct, valid_until) VALUES
    ('WELCOME10', 10.00, '2025-12-31'),
    ('SALE20',    20.00, '2024-10-01');
