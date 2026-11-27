# Чек-лист информационной безопасности БД eshop

**Группа:** ПИ 4-1  
**Студент:** Исобаева Дарья Александровна  
**Дата проверки:** 2026-11-27  
**Инстанс:** localhost:5432

## 1. Аутентификация и авторизация

| Критерий | Статус | Комментарий |
|----------|--------|-------------|
| pg_hba.conf настроен | **да** | 7 правил: 2 `local`, 5 `host`, плюс `hostssl`/`hostnossl` для `app_backend`. Все с `scram-sha-256` — записей с `trust` или `md5` нет |
| Роли созданы | **да** | `postgres` (DBA, superuser), `app_backend` (член `eshop_app`), `analyst_ivanova` (член `eshop_readonly`), `analyst_petrov` (член `eshop_report`), `repl_user` (REPLICATION), групповые `eshop_app` / `eshop_readonly` / `eshop_report` (`NOLOGIN`), `eshop_auditor` (для объектного аудита) |
| Привилегии разграничены | **да** | `app_backend`: `SELECT` на `customers`, `products`; `INSERT/UPDATE/SELECT` на `orders`, `order_items`. `DELETE` нет ни на одной таблице, DDL нет. Аналитики — только `SELECT`. Прямых прав суперпользователя никому, кроме `postgres`, не выдано |
| RLS включён | **да** | `customers`, политика `customers_by_region`: `region = current_setting('app.current_region', true)`. Проверено: `analyst_ivanova` с `app.current_region = 'MSK'` видит **1 007** строк из 20 000, без параметра — 0 |
| Пароли соответствуют политике | **частично** | у всех LOGIN-ролей пароль хранится как SCRAM-хэш (`scram-sha-256`), пустых паролей нет. Но политика сложности не задана: у `postgres` короткий пароль, расширение `passwordcheck` не установлено |

## 2. Сеть и транспорт

| Критерий | Статус | Комментарий |
|----------|--------|-------------|
| SSL/TLS включён | **да** | `ssl = on`, `ssl_min_protocol_version = TLSv1.2`, сертификат `CN=localhost` (самоподписанный, 365 дней), файлы `server.crt` / `server.key` в каталоге данных |
| pg_stat_ssl показывает ssl=true | **да** | `ssl = t`, `version = TLSv1.3`, `cipher = TLS_AES_256_GCM_SHA384` |
| hostssl в pg_hba.conf | **да** | `hostssl eshop app_backend 127.0.0.1/32 scram-sha-256` + `hostnossl eshop app_backend 127.0.0.1/32 reject` (выше общих `host`-правил). Проверено: `sslmode=require` подключается (`ssl = t`), `sslmode=disable` → `FATAL: pg_hba.conf rejects connection ... no encryption` |
| Порт 5432 не открыт наружу | **нет** | `listen_addresses = '*'` — сервер принимает подключения на всех интерфейсах, а не только на localhost. Нужно `listen_addresses = 'localhost'` либо правило firewall «только из подсети приложений». Это главное сетевое замечание |

## 3. Аудит

| Критерий | Статус | Комментарий |
|----------|--------|-------------|
| pgAudit установлен | **да** | `pgaudit 18.0` (Windows x64, MSVC); `shared_preload_libraries = 'pg_stat_statements,pgaudit'`, расширение создано в `eshop` |
| AUDIT-записи в логах | **да** | за один сеанс — **21** строка `AUDIT:`. Примеры ниже |
| Аудит DDL включён | **да** | `pgaudit.log = 'write,ddl,role'`, `pgaudit.log_relation = on`: `CREATE TABLE`, `CREATE INDEX`, `CREATE SEQUENCE`, `ALTER SEQUENCE`, `DROP TABLE` — с именами объектов |
| Аудит DML включён | **да** | `INSERT`, `UPDATE`, `DELETE` по `public.customers` с текстом запроса |

Примеры записей (файл `data/log/postgresql-2026-11-27_190305.log`):

```text
LOG:  AUDIT: SESSION,1,1,WRITE,INSERT,TABLE,public.customers,"INSERT INTO customers (full_name, email, region) VALUES ('Аудит-тест', 'audit@test.com', 'MSK')",<not logged>
LOG:  AUDIT: SESSION,2,1,WRITE,UPDATE,TABLE,public.customers,UPDATE customers SET phone = '+7-999-999-99-99' WHERE email = 'audit@test.com',<not logged>
LOG:  AUDIT: SESSION,3,1,WRITE,DELETE,TABLE,public.customers,DELETE FROM customers WHERE email = 'audit@test.com',<not logged>
LOG:  AUDIT: SESSION,4,1,DDL,CREATE TABLE,TABLE,public.audit_test_table,"CREATE TABLE audit_test_table (id SERIAL PRIMARY KEY, val TEXT)",<not logged>
LOG:  AUDIT: SESSION,5,1,DDL,DROP TABLE,TABLE,public.audit_test_table,DROP TABLE audit_test_table,<not logged>
LOG:  AUDIT: OBJECT,1,1,READ,SELECT,TABLE,public.customers,SELECT count(*) FROM customers,<not logged>
```

> Последняя строка — проверка объектного аудита (п. 1.4 лабы): роль `eshop_auditor` получила `SELECT`
> на `customers` и `orders`, `pgaudit.role = 'eshop_auditor'` включался на время сеанса (`SET`),
> чтобы не дублировать каждую выборку в журнале. При постоянной настройке в `postgresql.conf`
> каждая выборка из этих таблиц любым пользователем даёт запись `AUDIT: OBJECT,...,READ,SELECT`.

## 4. Шифрование данных

| Критерий | Статус | Комментарий |
|----------|--------|-------------|
| pgcrypto установлен | **да** | `pgcrypto 1.4` |
| Чувствительные данные зашифрованы | **да** | `customers.phone_encrypted BYTEA`, `pgp_sym_encrypt(phone, key)` (AES + MDC), **20 000** строк. Открытый `customers.phone` замаскирован (`'***'`) |
| pgp_sym_decrypt работает | **да** | расшифровка совпала с исходными номерами в **20 000 из 20 000** строк; неверный ключ → `ERROR: Wrong key or corrupt data` |

## 5. Соответствие 152-ФЗ

| Критерий | Статус | Комментарий |
|----------|--------|-------------|
| Категории ПДн определены | **да** | обрабатываются **общие** категории: ФИО, email, телефон. Специальных категорий и биометрии нет, субъектов < 100 000 → **3-й уровень защищённости (УЗ-3)** по ПП РФ № 1119 |
| Локализация БД на РФ | **да** | сервер `DESKTOP-DR4C95N` в РФ, реплик и внешних сервисов за пределами РФ нет |
| Шифрование ПДн | **да** | телефон хранится только в `phone_encrypted`; открытая колонка замаскирована |
| Аудит доступа к ПДн | **да** | `pgaudit` пишет `WRITE` по `customers`; объектный аудит `READ` проверен через `eshop_auditor` |
| Документация по ИБ | **частично** | есть `backup/backup_policy.md` и этот чек-лист. Отсутствуют: приказ об ответственном за обработку ПДн, акт определения УЗ и модель угроз, политика обработки ПДн, согласия субъектов |

## 6. Итоговый статус

| Раздел | Статус |
|--------|--------|
| Аутентификация и авторизация | **✓** |
| Сеть и транспорт | **~** |
| Аудит | **✓** |
| Шифрование данных | **~** |
| 152-ФЗ | **~** |

**Дата проверки:** 2026-11-27  
**Проверил:** Исобаева Д. А., группа ПИ 4-1

**Замечания:**

1. `listen_addresses = '*'` — сервер слушает все интерфейсы. Для production: `localhost` либо firewall
   только из подсети приложений (иначе `scram` и TLS защищают, но поверхность атаки лишняя).
2. Политика паролей не формализована: нет `passwordcheck`, у `postgres` короткий пароль.
3. Ключ шифрования передаётся в тексте SQL строковой константой. Для production — Vault/HSM,
   ключ передаёт приложение при каждом запросе; в БД ключ хранить нельзя.
4. Резервные копии (`C:\backup\eshop`) не шифруются — добавить `gpg -e` / `openssl enc` в регламент.
5. Журнал аудита пишется в общий лог PostgreSQL; нет отдельного хранилища с периодом хранения 1 год
   (требование 152-ФЗ) и защиты от изменения.
6. Организационные документы по 152-ФЗ (ответственный, акт УЗ, согласия) отсутствуют — вне стенда.
