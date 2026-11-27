# DBA labs — PostgreSQL 18, база `eshop`

**Студент:** Исобаева Дарья Александровна, группа ПИ 4-1

Отчёты по лабораторным работам и артефакты, выполненные по шаблонам преподавателя.
Стенд: Windows, PostgreSQL 18.6, Flyway 10.22.0, PgBouncer 1.26.1.

## Структура репозитория

```
labs/
├── lab_1/     ERD диаграмма Chinook (Mermaid)
├── lab_5/     мониторинг, блокировки, журналирование
├── lab_6/     анализ запросов: pg_stat_statements, EXPLAIN, pgBadger
├── lab_7/     индексы, autovacuum, PgBouncer
├── lab_8/     информационная безопасность: pgAudit, TLS, pgcrypto
├── lab_9/     Flyway: отчёт + артефакты миграций
├── lab_10/    rollback, zero-downtime, итоговый отчёт проекта
└── summary_report.md
eshop-migrations/   рабочий проект Flyway (все миграции V002–V008)
```

## Лабораторные работы

| Лаба | Тема | Файлы |
|---|---|---|
| 1 | ERD диаграмма Chinook | [`lab_1/chinook_erd_isobaeva.mermaid`](labs/lab_1/chinook_erd_isobaeva.mermaid) |
| 5 | Мониторинг: `pg_stat_*`, блокировки, журналирование | [`lab_5/db_health_report.md`](labs/lab_5/db_health_report.md) |
| 6 | Анализ запросов: `pg_stat_statements`, `EXPLAIN ANALYZE`, pgBadger | [`lab_6/lab_06_report.md`](labs/lab_6/lab_06_report.md) |
| 7 | Индексы, autovacuum, PgBouncer | [`lab_7/lab07_report.md`](labs/lab_7/lab07_report.md), [`lab_7/lab_07_pgbouncer_justification.md`](labs/lab_7/lab_07_pgbouncer_justification.md) |
| 8 | ИБ: pgAudit, TLS, pgcrypto, 152-ФЗ | [`lab_8/lab_08_ib_checklist.md`](labs/lab_8/lab_08_ib_checklist.md) |
| 9 | Flyway: миграции, Migration Plan, Runbook | [`lab_9/lab09_report.md`](labs/lab_9/lab09_report.md), [`lab_9/migration_plan_V003.md`](labs/lab_9/migration_plan_V003.md) |
| 10 | Rollback, zero-downtime, защита проекта | [`lab_10/lab10_report.md`](labs/lab_10/lab10_report.md), [`lab_10/eshop_project_report.md`](labs/lab_10/eshop_project_report.md) |

Сводный отчёт по всем работам: [`labs/summary_report.md`](labs/summary_report.md)

## Артефакты лаб. 9 (по шаблонам)

| Файл | Что содержит |
|---|---|
| [`labs/lab_9/flyway.toml`](labs/lab_9/flyway.toml) | конфигурация Flyway: `cleanDisabled = true`, `baselineOnMigrate = true`, `baselineVersion = "1"` |
| [`labs/lab_9/migrations/V002__add_products_category.sql`](labs/lab_9/migrations/V002__add_products_category.sql) | таблица `categories` + `products.category_id`, распределение по цене |
| [`labs/lab_9/migrations/V003__create_promo_codes.sql`](labs/lab_9/migrations/V003__create_promo_codes.sql) | таблица `promo_codes`, `orders.promo_code_id`, индекс `idx_orders_promo_code_id` |
| [`labs/lab_9/migrations/R__orders_summary_view.sql`](labs/lab_9/migrations/R__orders_summary_view.sql) | repeatable-миграция представления `orders_summary` |
| [`labs/lab_9/migration_plan_V003.md`](labs/lab_9/migration_plan_V003.md) | Migration Plan V003: цель, предусловия, риски, верификация, откат, чек-лист MR |

Артефакты прогнаны с нуля на отдельной БД: `baseline 1` → V002 → V003 → R__,
`flyway validate` проходит, `orders_summary` создаётся.

## Артефакты лаб. 10 (по шаблонам)

| Файл | Что содержит |
|---|---|
| [`labs/lab_10/V006__fix_manager_id.sql`](labs/lab_10/V006__fix_manager_id.sql) | фикс отозванной V005: `ADD COLUMN IF NOT EXISTS` → заполнение `0` → проверка → `SET NOT NULL` |
| [`labs/lab_10/V007__add_confirmed_at_safe.sql`](labs/lab_10/V007__add_confirmed_at_safe.sql) | zero-downtime `ADD NOT NULL` в 3 шага (`created_at` → `confirmed_at`) |
| [`labs/lab_10/V008__rename_customer_name.sql`](labs/lab_10/V008__rename_customer_name.sql) | zero-downtime `RENAME COLUMN` в 5 шагов (`name` → `full_name` + переключение `orders_summary`) |
| [`labs/lab_10/final_flyway_status.txt`](labs/lab_10/final_flyway_status.txt) | вывод `flyway info` (схема 008) и проверка целостности истории |
| [`labs/lab_10/eshop_final_schema.sql`](labs/lab_10/eshop_final_schema.sql) | слепок схемы `pg_dump --schema-only` |
| [`labs/lab_10/eshop_project_report.md`](labs/lab_10/eshop_project_report.md) | итоговый отчёт проекта по шаблону (9 разделов, ERD) |

Миграции V006–V008 прогнаны по порядку на отдельной БД: `manager_id` и `confirmed_at` становятся
`NOT NULL` с корректными значениями, `customers.name` переименовывается в `full_name`,
представление `orders_summary` продолжает работать.

### Как запустить

```powershell
cd labs\lab_9
$env:FLYWAY_PASSWORD = '<пароль роли postgres>'
& 'C:\tools\flyway-10\flyway.cmd' -configFiles=flyway.toml info
& 'C:\tools\flyway-10\flyway.cmd' -configFiles=flyway.toml migrate
```

## Рабочий проект миграций

[`eshop-migrations/`](eshop-migrations/) — полная история схемы `eshop`: V002–V008, отозванная V005,
`R__orders_summary_view.sql`, Migration Plan V003 (расширенная редакция) и V004,
а также `test-task2/` — отдельный проект и БД для проверки поведения при сбое миграции.

## Пароли и секреты

В репозитории **нет** паролей и ключей:

- в `flyway.toml` (и в рабочем проекте, и в артефактах) пароль не хранится — он передаётся
  через переменную окружения `FLYWAY_PASSWORD` либо плейсхолдер `<пароль роли postgres>`;
- ключ шифрования `pgcrypto` в отчётах не приводится;
- учётные данные ролей описаны только по именам, без значений.
