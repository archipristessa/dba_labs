# Отчёт по анализу запросов eshop

**Группа:** ПИ 4-1  
**Студент:** Исобаева Дарья Александровна  
**Дата:** 2026-11-27

> **Методика замеров.** Раздел 1 — прогон от 2026-11-05 в базе `eshop` с подключённым `pg_stat_statements`
> (сброс статистики, затем Q1–Q3 по 9 раз). Раздел 2–3 — контрольный прогон от 2026-11-27 в копии
> `eshop_lab6`: та же схема и те же данные (`setseed(0.42)`: 20 000 клиентов, 1 000 товаров,
> 200 000 заказов, 600 000 позиций, 1 007 клиентов MSK). Каждый замер выполнен 3 раза, в отчёт взят
> последний прогон. Абсолютные времена между прогонами расходятся заметно (разный прогрев кэша и загрузка
> машины), поэтому сравнение «до/после» делается строго внутри одного прогона.

## 1. pg_stat_statements

### 1.1. Статус подключения

```sql
SELECT count(*) FROM pg_stat_statements;
```

Результат: **2** (сразу после `CREATE EXTENSION IF NOT EXISTS pg_stat_statements`), затем представление
пополнилось записями по Q1–Q3. Ошибки `pg_stat_statements must be loaded via "shared_preload_libraries"` на момент прогона
не было: библиотека была указана в `shared_preload_libraries` и применена перезапуском службы.

### 1.2. Топ-10 запросов

```sql
SELECT LEFT(regexp_replace(query,'\s+',' ','g'),60) AS query_preview, calls,
       ROUND(total_exec_time::numeric,2)  AS total_ms,
       ROUND(mean_exec_time::numeric,2)   AS mean_ms,
       ROUND(stddev_exec_time::numeric,2) AS stddev_ms,
       shared_blks_hit, shared_blks_read
FROM   pg_stat_statements
WHERE  dbid = (SELECT oid FROM pg_database WHERE datname = current_database())
  AND  query NOT ILIKE '%pg_stat%' AND query NOT ILIKE '%pg_catalog%'
ORDER  BY total_exec_time DESC LIMIT 10;
```

| query_preview | calls | mean_ms | stddev_ms | pages/calls |
|---------------|-------|---------|-----------|-------------|
| `SELECT c.name, COUNT(o.id) AS order_count, SUM(o.total_amoun` (Q1) | 9 | 172,85 | 16,60 | (16 067 + 2 005) / 9 ≈ **2 008** |
| `SELECT p.name, SUM(oi.quantity) AS total_sold FROM products` (Q3) | 9 | 143,14 | 8,06 | (9 562 + 35 842) / 9 ≈ **5 045** |
| `SELECT * FROM orders WHERE status = $1 ORDER BY created_at` (Q2) | 9 | 98,61 | 6,23 | (16 119 + 0) / 9 ≈ **1 791** |

> В таблице 3 строки, а не 10: фильтр исключает служебные запросы клиента и `pg_catalog`, а в прогоне
> выполнялись только Q1–Q3 — остальные записи представления к этим запросам не относятся.

### 1.3. Запросы, читающие всю таблицу (Q1–Q3)

Размеры таблиц: `orders` — 1 788 страниц (14 МБ), `order_items` — 5 000 страниц (39 МБ),
`customers` — 217 страниц (1 736 кБ).

| Запрос | Читает всю таблицу? | Обоснование |
|--------|---------------------|-------------|
| Q1 | **да** | 2 008 страниц за вызов ≈ 1 788 (`orders`) + 217 (`customers`) = 2 005: `LEFT JOIN` требует всех клиентов, агрегат — всех заказов |
| Q2 | **да** | 1 791 страница при 1 788 страницах в `orders`: `Seq Scan`, индекс по `status` не создан, а фильтр отбирает 20 % строк |
| Q3 | **да** | 5 045 страниц при 5 000 страницах в `order_items`: нужны все 600 000 позиций, чтобы просуммировать количество по товарам |

## 2. EXPLAIN ANALYZE: до и после создания индексов

Индексы, созданные в п. 2.4 лабы: `idx_customers_region(region)`, `idx_orders_created_at(created_at)`,
`idx_orders_customer_id(customer_id)`, `idx_order_items_order(order_id)`.

### 2.1. Запрос Q1

```sql
SELECT c.name, COUNT(o.id) AS order_count, SUM(o.total_amount) AS revenue
FROM   customers c LEFT JOIN orders o ON o.customer_id = c.id
GROUP  BY c.id, c.name
ORDER  BY revenue DESC NULLS LAST;
```

**До индекса:**

```
Sort  (cost=8158.88..8208.88 rows=20000 width=66) (actual time=262.153..263.435 rows=20000.00 loops=1)
  Sort Key: (sum(o.total_amount)) DESC NULLS LAST
  Sort Method: quicksort  Memory: 2172kB
  Buffers: shared hit=2008, temp read=40 written=107
  ->  HashAggregate  (cost=6480.11..6730.11 rows=20000 width=66) (actual time=242.156..253.370 rows=20000.00 loops=1)
        Group Key: c.id
        Batches: 5  Memory Usage: 8241kB  Disk Usage: 656kB
        Buffers: shared hit=2005, temp read=40 written=107
        ->  Hash Right Join  (cost=667.00..4980.11 rows=200000 width=40) (actual time=7.496..123.147 rows=200002.00 loops=1)
              Hash Cond: (o.customer_id = c.id)
              Buffers: shared hit=2005
              ->  Seq Scan on orders o  (cost=0.00..3788.00 rows=200000 width=22) (actual time=0.036..21.154 rows=200000.00 loops=1)
                    Buffers: shared hit=1788
              ->  Hash  (cost=417.00..417.00 rows=20000 width=26) (actual time=7.330..7.331 rows=20000.00 loops=1)
                    Buckets: 32768  Batches: 1  Memory Usage: 1506kB
                    Buffers: shared hit=217
                    ->  Seq Scan on customers c  (cost=0.00..417.00 rows=20000 width=26) (actual time=0.029..3.456 rows=20000.00 loops=1)
                          Buffers: shared hit=217
Planning:
  Buffers: shared hit=175
Planning Time: 4.968 ms
Execution Time: 274.857 ms
```

**После индекса:**

```
Sort  (cost=8158.88..8208.88 rows=20000 width=66) (actual time=227.190..228.536 rows=20000.00 loops=1)
  Sort Key: (sum(o.total_amount)) DESC NULLS LAST
  Sort Method: quicksort  Memory: 2172kB
  Buffers: shared hit=2008, temp read=40 written=107
  ->  HashAggregate  (cost=6480.11..6730.11 rows=20000 width=66) (actual time=207.626..218.493 rows=20000.00 loops=1)
        Group Key: c.id
        Batches: 5  Memory Usage: 8241kB  Disk Usage: 656kB
        Buffers: shared hit=2005, temp read=40 written=107
        ->  Hash Right Join  (cost=667.00..4980.11 rows=200000 width=40) (actual time=6.101..103.356 rows=200002.00 loops=1)
              Hash Cond: (o.customer_id = c.id)
              Buffers: shared hit=2005
              ->  Seq Scan on orders o  (cost=0.00..3788.00 rows=200000 width=22) (actual time=0.016..17.467 rows=200000.00 loops=1)
                    Buffers: shared hit=1788
              ->  Hash  (cost=417.00..417.00 rows=20000 width=26) (actual time=5.917..5.918 rows=20000.00 loops=1)
                    Buckets: 32768  Batches: 1  Memory Usage: 1506kB
                    Buffers: shared hit=217
                    ->  Seq Scan on customers c  (cost=0.00..417.00 rows=20000 width=26) (actual time=0.042..2.784 rows=20000.00 loops=1)
                          Buffers: shared hit=217
Planning:
  Buffers: shared hit=233
Planning Time: 6.162 ms
Execution Time: 239.791 ms
```

### 2.2. Сравнение

| Запрос | Node type (до) | Время (до, мс) | Node type (после) | Время (после, мс) | Buffers (до) | Buffers (после) |
|--------|----------------|----------------|-------------------|-------------------|--------------|-----------------|
| Q1 (выручка по клиентам) | `Seq Scan on orders` + `Hash Right Join` + `HashAggregate` | 274,86 | то же | 239,79 | 2 008 + 40 = **2 048** | **2 048** |
| Q2 (`status = 'pending'`) | `Seq Scan on orders` | 42,46 | `Seq Scan on orders` | 39,61 | **1 791** | **1 791** |
| Q3 (продажи по товарам) | `Parallel Seq Scan on order_items` + `Hash Join` | 222,94 | то же | 210,59 | **5 046** | **5 046** |
| Запрос п. 2.3 лабы (2 JOIN) | `Parallel Seq Scan on order_items` + `Parallel Seq Scan on orders` | 184,15 | `Index Scan using idx_order_items_order` + `Bitmap Heap Scan` по `idx_orders_created_at` + `Nested Loop` | **17,65** | **7 474** | **4 487** |

**Вывод по таблице.** Индексы из п. 2.4 лабы нацелены на конкретный запрос с двумя JOIN (п. 2.3) —
он ускорился в **10,4 раза** (184,15 → 17,65 мс), число прочитанных страниц упало на 40 %.
На Q1–Q3 они не влияют: Q1 читает все заказы (индекс по `customer_id` не помогает агрегату),
Q2 фильтрует 20 % строк (индекса по `status` нет), Q3 соединяется по `product_id`, а не по `order_id`.
Небольшое ускорение Q1–Q3 после создания индексов (5–7 %) — это прогрев кэша, а не эффект индексов:
`Buffers` в обоих замерах одинаковые.

## 3. Анализ проблемного запроса

**Запрос:**
```sql
SELECT c.name, COUNT(o.id) AS order_count, SUM(o.total_amount) AS revenue
FROM   customers c LEFT JOIN orders o ON o.customer_id = c.id
GROUP  BY c.id, c.name
ORDER  BY revenue DESC NULLS LAST;
```

**Причина медленной работы:** агрегация выполняется **после** соединения, над 200 002 строками.
`HashAggregate` не помещается в `work_mem` (4 МБ): `Batches: 5`, `Memory Usage: 8241kB`,
`Disk Usage: 656kB`, `temp read=40 written=107` — часть хеш-таблицы сбрасывается на диск.
При этом 200 000 строк заказов проходят через соединение только для того, чтобы свернуться
в 20 000 групп по клиентам.

**Решение:** агрегировать `orders` по `customer_id` в подзапросе **до** соединения —
через JOIN идут уже сгруппированные строки, и `HashAggregate` работает без сброса на диск.

```sql
SELECT c.name,
       COALESCE(s.order_count, 0) AS order_count,
       s.revenue
FROM   customers c
LEFT   JOIN (SELECT customer_id, COUNT(*) AS order_count, SUM(total_amount) AS revenue
             FROM   orders
             GROUP  BY customer_id) s ON s.customer_id = c.id
ORDER  BY s.revenue DESC NULLS LAST;
```

**Эффект:**

| Метрика | До | После |
|---------|----|-------|
| Время | 239,79 мс | **131,31 мс** (−45 %) |
| Buffers | 2 048 (`hit=2008`, `read=40`, `temp written=107`) | **2 008** (`hit=2008`, `read=0`, temp-файлов нет) |
| `HashAggregate` | `Batches: 5`, 656 кБ на диск | `Batches: 1`, только память (7 953 кБ) |
| Строк в результате | 20 000 | 20 000 (эквивалентность проверена) |

> Увеличение `work_mem` до 16 МБ само по себе убирает `Batches: 5`, но не ускоряет запрос
> (173,5 мс в первом прогоне): узкое место — не сброс на диск, а объём строк, проходящих через
> соединение. Правильное решение — переписать запрос.

---

## Приложение А. Полные планы запроса п. 2.3 лабы (для сравнения)

**До индексов:**

```
Sort  (cost=13853.15..13856.42 rows=1311 width=71) (actual time=176.668..183.920 rows=412.00 loops=1)
  Sort Key: (sum((oi.unit_price * (oi.quantity)::numeric))) DESC
  Sort Method: quicksort  Memory: 52kB
  Buffers: shared hit=7474
  ->  GroupAggregate  (cost=13599.80..13785.26 rows=1311 width=71) (actual time=175.040..183.568 rows=412.00 loops=1)
        Group Key: o.id, c.email
        Buffers: shared hit=7471
        ->  Gather Merge  (cost=13599.80..13752.49 rows=1311 width=49) (actual time=174.982..182.593 rows=1236.00 loops=1)
              Workers Planned: 2
              Workers Launched: 2
              Buffers: shared hit=7471
              ->  Sort  (cost=12599.77..12601.14 rows=546 width=49) (actual time=112.399..112.431 rows=412.00 loops=3)
                    Sort Key: o.id, c.email
                    Sort Method: quicksort  Memory: 60kB
                    Buffers: shared hit=7471
                    Worker 0:  Sort Method: quicksort  Memory: 53kB
                    Worker 1:  Sort Method: quicksort  Memory: 47kB
                    ->  Hash Join  (cost=4390.21..12574.95 rows=546 width=49) (actual time=33.224..111.899 rows=412.00 loops=3)
                          Hash Cond: (o.customer_id = c.id)
                          Buffers: shared hit=7439
                          ->  Parallel Hash Join  (cost=3910.62..12066.88 rows=10845 width=35) (actual time=27.798..103.658 rows=8124.00 loops=3)
                                Hash Cond: (oi.order_id = o.id)
                                Buffers: shared hit=6788
                                ->  Parallel Seq Scan on order_items oi  (cost=0.00..7500.00 rows=250000 width=18) (actual time=0.016..24.496 rows=200000.00 loops=3)
                                      Buffers: shared hit=5000
                                ->  Parallel Hash  (cost=3846.82..3846.82 rows=5104 width=25) (actual time=27.624..27.625 rows=2708.00 loops=3)
                                      Buckets: 16384  Batches: 1  Memory Usage: 672kB
                                      Buffers: shared hit=1788
                                      ->  Parallel Seq Scan on orders o  (cost=0.00..3846.82 rows=5104 width=25) (actual time=0.042..39.297 rows=4062.00 loops=2)
                                            Filter: (created_at > (now() - '30 days'::interval))
                                            Rows Removed by Filter: 95938
                                            Buffers: shared hit=1788
                          ->  Hash  (cost=467.00..467.00 rows=1007 width=30) (actual time=5.120..5.121 rows=1007.00 loops=3)
                                Buckets: 1024  Batches: 1  Memory Usage: 71kB
                                Buffers: shared hit=651
                                ->  Seq Scan on customers c  (cost=0.00..467.00 rows=1007 width=30) (actual time=0.737..4.783 rows=1007.00 loops=3)
                                      Filter: (region = 'MSK'::text)
                                      Rows Removed by Filter: 18993
                                      Buffers: shared hit=651
Planning:
  Buffers: shared hit=243
Planning Time: 7.233 ms
Execution Time: 184.147 ms
```

**После индексов:**

```
Sort  (cost=3922.53..3925.69 rows=1263 width=71) (actual time=17.354..17.371 rows=412.00 loops=1)
  Sort Key: (sum((oi.unit_price * (oi.quantity)::numeric))) DESC
  Sort Method: quicksort  Memory: 52kB
  Buffers: shared hit=4487
  ->  HashAggregate  (cost=3841.69..3857.47 rows=1263 width=71) (actual time=17.011..17.160 rows=412.00 loops=1)
        Group Key: o.id, c.email
        Batches: 1  Memory Usage: 209kB
        Buffers: shared hit=4484
        ->  Nested Loop  (cost=415.85..3825.90 rows=1263 width=49) (actual time=2.200..16.149 rows=1236.00 loops=1)
              Buffers: shared hit=4484
              ->  Hash Join  (cost=415.43..2371.53 rows=421 width=39) (actual time=2.178..10.329 rows=412.00 loops=1)
                    Hash Cond: (o.customer_id = c.id)
                    Buffers: shared hit=2012
                    ->  Bitmap Heap Scan on orders o  (cost=161.16..2095.34 rows=8353 width=25) (actual time=0.939..8.046 rows=8124.00 loops=1)
                          Recheck Cond: (created_at > (now() - '30 days'::interval))
                          Heap Blocks: exact=1769
                          Buffers: shared hit=1794
                          ->  Bitmap Index Scan on idx_orders_created_at  (cost=0.00..159.07 rows=8353 width=0) (actual time=0.704..0.705 rows=8124.00 loops=1)
                                Index Cond: (created_at > (now() - '30 days'::interval))
                                Index Searches: 1
                                Buffers: shared hit=25
                    ->  Hash  (cost=241.68..241.68 rows=1007 width=30) (actual time=1.228..1.228 rows=1007.00 loops=1)
                          Buckets: 1024  Batches: 1  Memory Usage: 71kB
                          Buffers: shared hit=218
                          ->  Bitmap Heap Scan on customers c  (cost=12.09..241.68 rows=1007 width=30) (actual time=0.089..1.062 rows=1007.00 loops=1)
                                Recheck Cond: (region = 'MSK'::text)
                                Heap Blocks: exact=216
                                Buffers: shared hit=218
                                ->  Bitmap Index Scan on idx_customers_region  (cost=0.00..11.84 rows=1007 width=0) (actual time=0.057..0.057 rows=1007.00 loops=1)
                                      Index Cond: (region = 'MSK'::text)
                                      Index Searches: 1
                                      Buffers: shared hit=2
              ->  Index Scan using idx_order_items_order on order_items oi  (cost=0.42..3.42 rows=3 width=18) (actual time=0.007..0.013 rows=3.00 loops=412)
                    Index Cond: (order_id = o.id)
                    Index Searches: 412
                    Buffers: shared hit=2472
Planning:
  Buffers: shared hit=324
Planning Time: 10.783 ms
Execution Time: 17.649 ms
```
