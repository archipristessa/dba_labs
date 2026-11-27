# План миграции V003 — создание таблицы promo_codes

**Группа:** ПИ 4-1  
**Студент:** Исобаева Дарья Александровна  
**Дата:** 2026-11-27

## 1. Цель

Создать таблицу `promo_codes` для поддержки промокодов и связать её с таблицей `orders`
(необязательная ссылка на промокод). Расчёт скидки и изменение сумм существующих заказов
в миграцию не входят.

## 2. Предусловия

- [ ] Бэкап БД перед миграцией
- [ ] Миграция V002 применена и проверена
- [ ] `flyway validate` проходит; `flyway info` показывает V003 как `Pending`
- [ ] Список ожидающих миграций проверен: `migrate` без `-target` применяет и R-миграцию тоже
- [ ] MR с миграцией одобрен DBA

## 3. Изменения и риски

| Изменение | Риск | Уровень риска | Mitigation |
|-----------|------|---------------|------------|
| `CREATE TABLE promo_codes` | блокировок на существующие объекты нет, новая таблица | Низкий | — |
| `ALTER TABLE orders ADD COLUMN promo_code_id INTEGER` | короткий `ACCESS EXCLUSIVE` на `orders` (200 000 строк, 14 МБ); добавление колонки без `DEFAULT` — только каталог, таблица не переписывается | Низкий | измерено **47 мс**; в production — `SET lock_timeout = '5s'` и непиковое окно |
| `ADD CONSTRAINT ... REFERENCES promo_codes(id)` (в составе `ADD COLUMN`) | проверка FK; на пустой колонке проверять нечего | Низкий | — |
| `CREATE INDEX idx_orders_promo_code_id` | обычный `CREATE INDEX` держит `SHARE`, запись в `orders` ждёт | Средний | в production — `CREATE INDEX CONCURRENTLY` отдельной миграцией либо `CONCURRENTLY` + `repair` |
| `INSERT INTO promo_codes` (2 строки) | нет блокировок | Низкий | — |

Существующие заказы сохраняются, `promo_code_id` для них — `NULL`. Совместимость приложения:
`INSERT INTO orders (customer_id, status, total_amount)` без перечисления нового столбца работает.

## 4. SQL-верификация после деплоя

```sql
-- Проверка существования таблицы
SELECT EXISTS (SELECT 1 FROM information_schema.tables WHERE table_name = 'promo_codes');

-- Проверка FK
SELECT conname FROM pg_constraint WHERE conname LIKE '%promo%';

-- Проверка данных
SELECT count(*) FROM promo_codes;

-- Проверка связи orders → promo_codes
SELECT count(*) FROM orders WHERE promo_code_id IS NOT NULL;
```

**Фактический результат на стенде:**

| Проверка | Результат |
|---|---|
| `EXISTS (... promo_codes)` | `t` |
| `conname LIKE '%promo%'` | `orders_promo_code_id_fkey` |
| `count(*) FROM promo_codes` | **2** (`WELCOME10` — 10 %, `SALE20` — 20 %) |
| `count(*) FROM orders WHERE promo_code_id IS NOT NULL` | **0** (промокоды ещё не привязаны) |
| `information_schema.columns` | `promo_code_id`, `integer`, `is_nullable = YES` |
| `flyway_schema_history` по `script` | `003 \| create promo codes \| t`, `execution_time = 47` мс |

## 5. Стратегия отката при неудаче

1. Если миграция упала на шаге `ALTER TABLE`:
   - `ALTER TABLE orders DROP COLUMN IF EXISTS promo_code_id;`
2. Если миграция упала на шаге FK (колонка уже добавлена, ограничения нет):
   - `ALTER TABLE orders DROP CONSTRAINT IF EXISTS orders_promo_code_id_fkey;`
   - `ALTER TABLE orders DROP COLUMN IF EXISTS promo_code_id;`
3. Если упал `CREATE INDEX`:
   - `DROP INDEX CONCURRENTLY IF EXISTS idx_orders_promo_code_id;`
4. После отката — исправить ошибку и запустить миграцию заново.

**Важно.** На PostgreSQL обычная SQL-миграция выполняется в транзакции: при ошибке Flyway откатывает
её целиком (изменения схемы и запись в истории). `repair` нужен только если миграция выполнялась
вне транзакции и в истории осталась запись `success = false`. Ручное удаление объектов **не отменяет**
успешную запись V003 в истории — `repair` не является undo. Если V003 уже применена, но обнаружен
дефект, правильнее выпустить корректирующую V-миграцию.

## 6. Checklist MR

- [ ] SQL-файл валиден (`flyway validate`)
- [ ] Есть обратный скрипт (rollback)
- [ ] Индексы добавлены
- [ ] Риск-анализ заполнен
- [ ] План верификации готов
- [ ] DBA одобрил MR
