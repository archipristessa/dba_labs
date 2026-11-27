# Итоговый отчёт проекта eshop

**Группа:** ПИ 4-1  
**Студент:** Исобаева Дарья Александровна  
**Дата:** 2026-11-27

## 1. Описание БД

**База данных:** eshop  
**СУБД:** PostgreSQL 18.6 (Windows x86_64), размер базы 133 МБ

### ERD

```mermaid
erDiagram
    CUSTOMERS ||--o{ ORDERS : "оформляет"
    ORDERS ||--o{ ORDER_ITEMS : "содержит"
    PRODUCTS ||--o{ ORDER_ITEMS : "входит в"
    CATEGORIES ||--o{ PRODUCTS : "классифицирует"
    PROMO_CODES ||--o{ ORDERS : "применяется"
    PRODUCTS ||..o{ PRICE_HISTORY : "история цен"

    CUSTOMERS {
        bigint id PK
        text full_name "до V008 — name"
        text email UK
        text phone "замаскирован: ***"
        bytea phone_encrypted
        text region "ключ RLS"
        integer loyalty_points
        timestamptz created_at
    }
    ORDERS {
        bigint id PK
        bigint customer_id FK
        text status "CHECK: 5 статусов"
        numeric total_amount
        integer promo_code_id FK
        integer manager_id "0 = не назначен"
        timestamptz created_at
        timestamptz confirmed_at
    }
    ORDER_ITEMS {
        bigint id PK
        bigint order_id FK
        bigint product_id FK
        integer quantity "CHECK > 0"
        numeric unit_price "CHECK > 0"
    }
    PRODUCTS {
        bigint id PK
        text name
        text description
        numeric price "CHECK > 0"
        integer stock_qty "CHECK >= 0"
        integer category_id FK
        timestamptz created_at
    }
    CATEGORIES {
        serial id PK
        text name UK
    }
    PROMO_CODES {
        serial id PK
        text code UK
        numeric discount_pct "CHECK 1..99"
        date valid_until
        boolean is_active
    }
    PRICE_HISTORY {
        bigint id PK
        bigint product_id "FK не объявлен"
        numeric old_price
        timestamptz changed_at
    }
    AUDIT_LOG {
        bigint id PK
        text action
        timestamptz created_at
    }
```

Связь `products → price_history` показана пунктиром: внешний ключ в БД не объявлен.

### Таблицы

| Таблица | Строк | Описание |
|---------|-------|----------|
| customers | 20 000 | Клиенты (ФИО, email, телефон — зашифрован) |
| products | 1 000 | Товары с категориями и остатками |
| orders | 200 000 | Заказы за 2 года, 5 статусов |
| order_items | 600 000 | Позиции заказов (по 3 на заказ) |
| categories | 3 | Категории товаров (V002) |
| promo_codes | 2 | Промокоды (V003) |

Дополнительно: `price_history` и `audit_log` — пустые, подготовлены под историю цен и журнал действий;
`orders_summary` — представление из R-миграции; `flyway_schema_history` — служебная таблица Flyway.

## 2. Ролевая модель

| Роль | Тип | Привилегии |
|------|-----|------------|
| `postgres` | LOGIN, SUPERUSER | администратор БД (DBA) |
| `eshop_readonly` | NOLOGIN | `SELECT` на все бизнес-таблицы + RLS на `customers` |
| `eshop_app` | NOLOGIN | `SELECT` на `customers`, `products`; `SELECT/INSERT/UPDATE` на `orders`, `order_items` |
| `eshop_report` | NOLOGIN | `SELECT` на все бизнес-таблицы (без RLS) |
| `analyst_ivanova` | LOGIN | `SELECT` через `eshop_readonly`, RLS по региону |
| `analyst_petrov` | LOGIN | `SELECT` через `eshop_report` |
| `app_backend` | LOGIN | `INSERT/UPDATE` через `eshop_app` |
| `repl_user` | LOGIN, REPLICATION | репликация |
| `eshop_auditor` | NOLOGIN | `SELECT` на `customers`, `orders` — для объектного аудита `pgaudit` |

**RLS:** политика `customers_by_region` на `customers`: `region = current_setting('app.current_region', true)`.
Проверено: `analyst_ivanova` видит 1 007 строк из 20 000 при `app.current_region = 'MSK'` и 0 без параметра.
`DELETE` и DDL не выданы ни одной прикладной роли.

## 3. Резервное копирование

| Тип бэкапа | Частота | Ретенция |
|------------|---------|----------|
| `pg_basebackup` (физический) | Ежедневно | 7 дней |
| `pg_dump -Fc` (логический) | Ежедневно | 14 дней |
| WAL-архив (`archive_command`) | Непрерывно | 7 дней |
| `pg_dumpall --globals` | Еженедельно | 4 недели |

| Параметр | Значение |
|----------|----------|
| RPO | 15 минут (непрерывная архивация WAL) |
| RTO | 1 час (basebackup 133 МБ + WAL до точки восстановления) |

Дополнительно: правило 3-2-1 (3 копии, 2 носителя, 1 копия вне офиса). Регламент — `backup/backup_policy.md`.
Проверка восстановления выполнялась в лаб. 04 (учебная катастрофа) и лаб. 03.

## 4. Мониторинг и пороги

| Метрика | Порог предупреждения | Порог критический |
|---------|---------------------|-------------------|
| Подключения (`pg_stat_activity`) | > 80 % от 100 = 80 | > 95 = 95 |
| Cache hit ratio (`pg_stat_database`) | < 99 % | < 95 % |
| Dead tuples на таблицу (`n_dead_tup`) | > 10 000 | > 50 000 |
| `dead_pct` | > 10 % | > 20 % |
| `idle in transaction` | > 5 минут | > 30 минут |
| Долгие запросы (`log_min_duration_statement = 500ms`) | > 5 с | > 30 с |
| Ожидание блокировок (`log_lock_waits`, `pg_blocking_pids`) | > 30 с | > 5 мин |
| Replication lag | > 1 сек | > 10 сек |

На стенде реплика не настроена, поэтому метрика replication lag не собирается — `repl_user` создан под будущую реплику.
Замеры лаб. 05: cache hit 98,33 %, `dead_pct(orders)` 82,4 % при 14 мёртвых строках — абсолютные значения
важнее процентов, в алертах нужны обе величины.

## 5. Производительность

### Индексы

| Таблица | Индекс | Тип |
|---------|--------|-----|
| customers | `idx_customers_region` | B-tree |
| customers | `idx_customers_email_lower` | B-tree по выражению `LOWER(email)` |
| orders | `idx_orders_customer_id` | B-tree (FK) |
| orders | `idx_orders_created_at` | B-tree |
| orders | `idx_orders_active` | B-tree частичный (`WHERE status IN ('pending','processing')`) |
| orders | `idx_orders_status_created` | B-tree составной `(status, created_at)` |
| orders | `idx_orders_total_amount` | B-tree (`CONCURRENTLY`, лаб. 10) |
| order_items | `idx_order_items_order` | B-tree (FK) |
| order_items | `idx_order_items_product` | B-tree (FK, `CONCURRENTLY`) |
| products | `idx_products_name_lower` | B-tree по выражению `LOWER(name)` |

Эффект (измерен): план запроса с двумя JOIN 128 → 19 мс, `idx_order_items_product` 158 → 2,3 мс,
частичный индекс 88 кБ против 1 400 кБ полного, FK-триггер 25,6 → 0,7 мс.

### Autovacuum

| Таблица | autovacuum_vacuum_scale_factor | autovacuum_analyze_scale_factor |
|---------|-------------------------------|--------------------------------|
| orders | 0.01 | 0.005 |
| products | по умолчанию (0.2) | по умолчанию (0.1) |

Для `orders` порог снижен с 40 050 до 2 050 мёртвых строк: после 1 000 обновлений autovacuum
не срабатывал, после 5 000 — сработал (`autovacuum_count` 1 → 2, `n_dead_tup` → 0).

### PgBouncer

- Pool mode: `transaction`
- Max client connections: 200
- Default pool size: 10 (+ `reserve_pool_size = 5`)
- Измерено (50 клиентов): 10 backend-процессов вместо 60, память ≈ 55 МБ вместо ≈ 264 МБ,
  TPS 3 232 против 4 348, задержка 15,5 против 11,5 мс

## 6. Информационная безопасность

| Компонент | Статус |
|-----------|--------|
| pgAudit | **включён** (18.0): `write,ddl,role`, `log_relation = on`; проверено 21 записью `AUDIT:` |
| SSL/TLS | **включён**: `ssl = on`, TLSv1.3, `hostssl` для `app_backend`, `sslmode=disable` → отказ |
| Шифрование pgcrypto | **включено** (1.4): `customers.phone_encrypted`, 20 000 строк, расшифровка 20 000/20 000 |
| RLS | **включён** на `customers` (политика `customers_by_region`) |
| 152-ФЗ | **соответствует частично**: технические меры выполнены, организационные документы — нет |

Аутентификация — `scram-sha-256` во всех правилах `pg_hba.conf`, записей `trust`/`md5` нет.
Детали и замечания (порт открыт на все интерфейсы, ключ шифрования передаётся из приложения,
бэкапы не шифруются, журнал аудита не вынесен в отдельное хранилище) — в ИБ-чек-листе лаб. 08.
Конфигурация стенда после проверок возвращена в исходное состояние; сами проверки зафиксированы в отчёте лаб. 08.

## 7. Flyway миграции

| Версия | Описание | Статус |
|--------|----------|--------|
| V001 | Initial schema | Baseline (`baseline -baselineVersion=1`) |
| V002 | Add categories | Applied |
| V003 | Create promo_codes | Applied |
| V004 | Add customer loyalty points | Applied |
| V005 | Bad migration (`manager_id NOT NULL`) | Отозвана, в истории отсутствует |
| V006 | Fix manager_id | Applied |
| V007 | Add confirmed_at safe | Applied |
| V008 | Rename customer_name | Applied |
| R__ | orders_summary view | Applied (предыдущая версия — Superseded) |

**Инцидент:** V005 добавляла `orders.manager_id INTEGER NOT NULL` одним `ALTER TABLE`, без значения
по умолчанию, и падала на 200 000 существующих строк: `column "manager_id" of relation "orders"
contains null values`. PostgreSQL откатил транзакцию целиком, поэтому изменений и записи
`success = false` в истории не осталось. Восстановление: файл V005 переименован в `.bak` (отозван),
`flyway repair` очистил историю от неуспешных записей, исправление выпущено новой миграцией V006
(добавить колонку → заполнить `0` → проверить отсутствие NULL → `SET NOT NULL`). Итог: `V006 — Success`,
`manager_id = 0` у всех строк, `flyway validate` проходит.

Текущая версия схемы — **008**, `flyway info` в `final_flyway_status.txt`, слепок схемы —
`eshop_final_schema.sql`.

## 8. Zero-downtime паттерны

| Паттерн | Применение |
|---------|------------|
| Forward rollback | V005 → V006: неудачная миграция отозвана, исправление выпущено следующей версией |
| ADD NOT NULL (3 шага) | V007: `ADD COLUMN` nullable → `UPDATE` из `created_at` → `SET NOT NULL` |
| RENAME COLUMN (5 шагов) | V008: `ADD full_name` → копирование → `NOT NULL` → переключение `orders_summary` → `DROP name` |
| CREATE INDEX CONCURRENTLY | `idx_orders_total_amount` (запись в `orders` не блокируется, `indisvalid = true`) |
| Обслуживание окна | `vacuumdb --full --analyze` + `reindexdb --concurrently`: размер БД 158 → 119 МБ |

Почему «опасные» варианты неприемлемы: `ADD COLUMN ... NOT NULL DEFAULT` на PG ≤ 10 и `RENAME COLUMN`
ломают работающее приложение и блокируют таблицу под `ACCESS EXCLUSIVE`, обычный `CREATE INDEX`
держит `SHARE` на всё время построения, а `DROP COLUMN` без промежуточного релиза не оставляет окна откатa.

## 9. Выводы

По проекту прошли весь жизненный цикл эксплуатации базы: развёртывание и ERD, ролевая модель с RLS,
резервное копирование и восстановление, мониторинг и журналирование, оптимизация запросов,
пул соединений, ИБ (аудит, TLS, шифрование) и управление миграциями.

Главные выводы:

1. **Метрики читаются вместе с абсолютными значениями.** `dead_pct = 82 %` при 14 мёртвых строках
   и cache hit 98,33 % на базе 8 МБ — не повод для алерта; пороги задаются от объёма данных.
2. **Индекс создаётся под запрос, а не «вообще».** Частичный индекс в 16 раз меньше полного при той же
   скорости; составной `(status, created_at)` вдвое дешевле двух одностолбцовых по буферам;
   от индексов п. 2.4 лабы 06 запросы Q1–Q3 не ускоряются — они нацелены на другой запрос.
3. **Планировщику нужна помощь, а не догадки.** Расхождение оценок и факта объяснялось параллельным
   делителем, а реальная причина медленного запроса — агрегация 200 000 строк до JOIN и `work_mem`;
   переписывание дало −45 % времени.
4. **MVCC требует обслуживания.** `VACUUM` не уменьшает файл, `VACUUM FULL` вернул 39 МБ;
   для активной таблицы порог autovacuum 20 % — слишком поздно, нужен 1 %.
5. **Пул соединений экономит процессы и память, а не TPS:** 60 → 10 бэкендов, 264 → 55 МБ,
   но TPS ниже на 26 % — выигрыш в устойчивости, а не в скорости.
6. **Миграции — это дисциплина.** Применённые V-файлы не редактируются, неудачная миграция отзывается,
   исправление выпускается новой версией; `cleanDisabled = true` и `validateOnMigrate` — обязательны.
7. **Zero-downtime — это про блокировки:** не переписывать таблицу под `ACCESS EXCLUSIVE`,
   один релиз жить с двумя версиями колонки, индексы строить `CONCURRENTLY`.
8. **ИБ — это и техника, и документы.** TLS, SCRAM, RLS и шифрование ПДн настраиваются и проверяются,
   но 152-ФЗ требует ещё ответственного, модели угроз, согласий и хранения журналов — это вне SQL.

Что можно улучшить: зашифровать резервные копии и вынести журнал аудита с сроком хранения 1 год;
убрать ключ шифрования из SQL в Vault/HSM; закрыть `listen_addresses` до localhost;
включить `passwordcheck` и `validateMigrationNaming`; добавить `UNIQUE (order_id, product_id)`
в `order_items`.
