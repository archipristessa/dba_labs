-- Миграция V002: добавить таблицу categories и связь с products
-- Версия: 002. Тип: DDL + DML.

-- 1. Создать таблицу categories
CREATE TABLE categories (
    id   SERIAL PRIMARY KEY,
    name TEXT NOT NULL UNIQUE
);

-- 2. Вставить начальные данные
INSERT INTO categories (name) VALUES
    ('Электроника'),
    ('Периферия'),
    ('Аксессуары');

-- 3. Добавить столбец category_id в products
ALTER TABLE products
    ADD COLUMN category_id INTEGER REFERENCES categories(id);

-- 4. Заполнить категории по цене товара.
--    Привязка к цене, а не к названиям: миграция одинаково работает
--    и для 3 товаров из лаб. 02, и для 1000 товаров после лаб. 06.
UPDATE products SET category_id = CASE
    WHEN price >= 5000 THEN 1   -- Электроника
    WHEN price >= 1000 THEN 2   -- Периферия
    ELSE 3                      -- Аксессуары
END
WHERE category_id IS NULL;

-- 5. Комментарий к таблице
COMMENT ON TABLE categories IS 'Категории товаров';
