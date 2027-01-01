// GENERATED CODE - DO NOT MODIFY BY HAND (by tool/embed_fixtures.dart).
// ignore_for_file: type=lint

/// The files of each built-in drill, by the name of its folder.
const Map<String, Map<String, String>> fixtures = {
  "01_pivot_sum": {
    "DOCS-task.md":
        "# Pivot quarters into columns with SUM(CASE WHEN)\n\n`shop_sales` holds one row per sale. Report the total amount per region with\none column per quarter.\n\nOutput columns (no header): `region`, `Q1`, `Q2`, `Q3`, `Q4`.\n\n- A region with no sales in a quarter shows `0`, never `NULL`.\n- Order by `region` ascending.\n",
    "expected.txt":
        "East\t0\t300\t0\t25\nNorth\t200\t150\t0\t200\nSouth\t90\t0\t100\t0\nWest\t10\t0\t0\t0\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"pivot\"}\n",
    "schema.sql":
        "CREATE TABLE shop_sales (\n  id      INT PRIMARY KEY,\n  region  VARCHAR(20) NOT NULL,\n  quarter CHAR(2)     NOT NULL,\n  amount  INT         NOT NULL\n);\nINSERT INTO shop_sales (id, region, quarter, amount) VALUES\n  (1, 'North', 'Q1', 120), (2, 'North', 'Q1', 80),\n  (3, 'North', 'Q2', 150), (4, 'North', 'Q4', 200),\n  (5, 'South', 'Q1', 90),  (6, 'South', 'Q3', 60),\n  (7, 'South', 'Q3', 40),  (8, 'East', 'Q2', 300),\n  (9, 'East', 'Q4', 25),   (10, 'West', 'Q1', 10);\n",
    "tables.json":
        "{\n \"shop_sales\": {\n  \"columns\": [\n   \"id\",\n   \"region\",\n   \"quarter\",\n   \"amount\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"North\",\n    \"Q1\",\n    \"120\"\n   ],\n   [\n    \"2\",\n    \"North\",\n    \"Q1\",\n    \"80\"\n   ],\n   [\n    \"3\",\n    \"North\",\n    \"Q2\",\n    \"150\"\n   ],\n   [\n    \"4\",\n    \"North\",\n    \"Q4\",\n    \"200\"\n   ],\n   [\n    \"5\",\n    \"South\",\n    \"Q1\",\n    \"90\"\n   ],\n   [\n    \"6\",\n    \"South\",\n    \"Q3\",\n    \"60\"\n   ],\n   [\n    \"7\",\n    \"South\",\n    \"Q3\",\n    \"40\"\n   ],\n   [\n    \"8\",\n    \"East\",\n    \"Q2\",\n    \"300\"\n   ],\n   [\n    \"9\",\n    \"East\",\n    \"Q4\",\n    \"25\"\n   ],\n   [\n    \"10\",\n    \"West\",\n    \"Q1\",\n    \"10\"\n   ]\n  ]\n }\n}\n",
  },
  "02_pivot_max": {
    "DOCS-task.md":
        "# Pivot text attributes with MAX(CASE WHEN)\n\n`person_attrs` stores one attribute per row (`email`, `phone`, `city`) in a\ntext column. Turn it into one row per person.\n\nOutput columns (no header): `person`, `email`, `phone`, `city`.\n\n- A missing attribute prints as `NULL`.\n- Order by `person` ascending.\n- Hint: `SUM` cannot pivot text; think about which aggregate can.\n",
    "expected.txt":
        "Ida\tida@example.org\t555-0103\tKrakow\nMax\tNULL\t555-0102\tLodz\nOla\tola@example.org\tNULL\tNULL\nZed\tzed@example.org\t555-0101\tGdansk\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"pivot\"}\n",
    "schema.sql":
        "CREATE TABLE person_attrs (\n  person VARCHAR(20) NOT NULL,\n  attr   VARCHAR(10) NOT NULL,\n  val    VARCHAR(40) NOT NULL,\n  PRIMARY KEY (person, attr)\n);\nINSERT INTO person_attrs (person, attr, val) VALUES\n  ('Zed', 'email', 'zed@example.org'), ('Zed', 'city', 'Gdansk'),\n  ('Zed', 'phone', '555-0101'), ('Ola', 'email', 'ola@example.org'),\n  ('Max', 'city', 'Lodz'), ('Max', 'phone', '555-0102'),\n  ('Ida', 'phone', '555-0103'), ('Ida', 'email', 'ida@example.org'),\n  ('Ida', 'city', 'Krakow');\n",
    "tables.json":
        "{\n \"person_attrs\": {\n  \"columns\": [\n   \"person\",\n   \"attr\",\n   \"val\"\n  ],\n  \"rows\": [\n   [\n    \"Ida\",\n    \"city\",\n    \"Krakow\"\n   ],\n   [\n    \"Ida\",\n    \"email\",\n    \"ida@example.org\"\n   ],\n   [\n    \"Ida\",\n    \"phone\",\n    \"555-0103\"\n   ],\n   [\n    \"Max\",\n    \"city\",\n    \"Lodz\"\n   ],\n   [\n    \"Max\",\n    \"phone\",\n    \"555-0102\"\n   ],\n   [\n    \"Ola\",\n    \"email\",\n    \"ola@example.org\"\n   ],\n   [\n    \"Zed\",\n    \"city\",\n    \"Gdansk\"\n   ],\n   [\n    \"Zed\",\n    \"email\",\n    \"zed@example.org\"\n   ],\n   [\n    \"Zed\",\n    \"phone\",\n    \"555-0101\"\n   ]\n  ]\n }\n}\n",
  },
  "03_month_bucket": {
    "DOCS-task.md":
        "# Month buckets with DATE_FORMAT and conditional aggregation\n\n`orders` has one row per order with a status of `shipped`, `pending` or\n`cancelled`. Summarise per calendar month.\n\nOutput columns (no header): `month` (as `YYYY-MM`), total orders, shipped\norders, cancelled orders, revenue of shipped orders only.\n\n- Revenue is `0.00` for a month with no shipped orders.\n- Only months that have at least one order appear.\n- Order by `month` ascending.\n",
    "expected.txt":
        "2022-12\t1\t1\t0\t10.00\n2023-01\t3\t2\t1\t125.50\n2023-02\t3\t1\t1\t80.00\n2023-04\t3\t2\t1\t215.25\n2023-06\t1\t0\t0\t0.00\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"dates\"}\n",
    "schema.sql":
        "CREATE TABLE orders (\n  id         INT PRIMARY KEY,\n  customer   VARCHAR(20)   NOT NULL,\n  order_date DATETIME      NOT NULL,\n  status     VARCHAR(10)   NOT NULL,\n  total      DECIMAL(8, 2) NOT NULL\n);\nINSERT INTO orders (id, customer, order_date, status, total) VALUES\n  (1, 'Ann', '2023-01-05 10:00:00', 'shipped', 100.00),\n  (2, 'Bob', '2023-01-20 11:30:00', 'cancelled', 50.00),\n  (3, 'Ann', '2023-01-31 23:59:59', 'shipped', 25.50),\n  (4, 'Cy',  '2023-02-01 00:00:00', 'shipped', 80.00),\n  (5, 'Bob', '2023-02-14 09:15:00', 'pending', 60.00),\n  (6, 'Dan', '2023-02-28 18:00:00', 'cancelled', 30.00),\n  (7, 'Ann', '2023-04-02 08:00:00', 'shipped', 200.00),\n  (8, 'Cy',  '2023-04-30 23:00:00', 'shipped', 15.25),\n  (9, 'Dan', '2023-04-30 12:00:00', 'cancelled', 99.99),\n  (10, 'Bob', '2022-12-31 22:00:00', 'shipped', 10.00),\n  (11, 'Eve', '2023-06-10 10:00:00', 'pending', 70.00);\n",
    "tables.json":
        "{\n \"orders\": {\n  \"columns\": [\n   \"id\",\n   \"customer\",\n   \"order_date\",\n   \"status\",\n   \"total\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Ann\",\n    \"2023-01-05 10:00:00\",\n    \"shipped\",\n    \"100.00\"\n   ],\n   [\n    \"2\",\n    \"Bob\",\n    \"2023-01-20 11:30:00\",\n    \"cancelled\",\n    \"50.00\"\n   ],\n   [\n    \"3\",\n    \"Ann\",\n    \"2023-01-31 23:59:59\",\n    \"shipped\",\n    \"25.50\"\n   ],\n   [\n    \"4\",\n    \"Cy\",\n    \"2023-02-01 00:00:00\",\n    \"shipped\",\n    \"80.00\"\n   ],\n   [\n    \"5\",\n    \"Bob\",\n    \"2023-02-14 09:15:00\",\n    \"pending\",\n    \"60.00\"\n   ],\n   [\n    \"6\",\n    \"Dan\",\n    \"2023-02-28 18:00:00\",\n    \"cancelled\",\n    \"30.00\"\n   ],\n   [\n    \"7\",\n    \"Ann\",\n    \"2023-04-02 08:00:00\",\n    \"shipped\",\n    \"200.00\"\n   ],\n   [\n    \"8\",\n    \"Cy\",\n    \"2023-04-30 23:00:00\",\n    \"shipped\",\n    \"15.25\"\n   ],\n   [\n    \"9\",\n    \"Dan\",\n    \"2023-04-30 12:00:00\",\n    \"cancelled\",\n    \"99.99\"\n   ],\n   [\n    \"10\",\n    \"Bob\",\n    \"2022-12-31 22:00:00\",\n    \"shipped\",\n    \"10.00\"\n   ],\n   [\n    \"11\",\n    \"Eve\",\n    \"2023-06-10 10:00:00\",\n    \"pending\",\n    \"70.00\"\n   ]\n  ]\n }\n}\n",
  },
  "04_date_format": {
    "DOCS-task.md":
        "# Date formatting: %i is minutes, %M is the month name\n\n`events` has a `DATETIME` column. Print each event in two display formats.\n\nOutput columns (no header): `id`, then the start as\n`Friday, 05 March 2021 09:07` (weekday name, 2-digit day, month name, year,\n24-hour `HH:MM`), then the 12-hour time as `09:07 AM`.\n\n- Order by `id` ascending.\n- Trap: mixing up `%i` (minutes) with `%M` (month name), and `%h` (12-hour)\n  with `%H` (24-hour).\n",
    "expected.txt":
        "1\tFriday, 05 March 2021 09:07\t09:07 AM\n2\tWednesday, 30 November 2022 17:45\t05:45 PM\n3\tSaturday, 29 February 2020 00:05\t12:05 AM\n4\tTuesday, 04 July 2023 12:00\t12:00 PM\n5\tTuesday, 31 December 2019 23:59\t11:59 PM\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"dates\"}\n",
    "schema.sql":
        "CREATE TABLE events (\n  id        INT PRIMARY KEY,\n  name      VARCHAR(30) NOT NULL,\n  starts_at DATETIME    NOT NULL\n);\nINSERT INTO events (id, name, starts_at) VALUES\n  (1, 'Launch party', '2021-03-05 09:07:00'),\n  (2, 'Retro',        '2022-11-30 17:45:10'),\n  (3, 'Offsite',      '2020-02-29 00:05:00'),\n  (4, 'Standup',      '2023-07-04 12:00:00'),\n  (5, 'Closing',      '2019-12-31 23:59:59');\n",
    "tables.json":
        "{\n \"events\": {\n  \"columns\": [\n   \"id\",\n   \"name\",\n   \"starts_at\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Launch party\",\n    \"2021-03-05 09:07:00\"\n   ],\n   [\n    \"2\",\n    \"Retro\",\n    \"2022-11-30 17:45:10\"\n   ],\n   [\n    \"3\",\n    \"Offsite\",\n    \"2020-02-29 00:05:00\"\n   ],\n   [\n    \"4\",\n    \"Standup\",\n    \"2023-07-04 12:00:00\"\n   ],\n   [\n    \"5\",\n    \"Closing\",\n    \"2019-12-31 23:59:59\"\n   ]\n  ]\n }\n}\n",
  },
  "05_str_to_date": {
    "DOCS-task.md":
        "# Parse text dates with STR_TO_DATE\n\n`signups.signup_text` stores a timestamp as text in the US layout\n`MM/DD/YYYY HH:MM` (for example `03/14/2022 18:45`).\n\nOutput columns (no header): `id`, then the signup date as `YYYY-MM-DD`.\n\n- Keep only signups on or after 2022-03-01 (compare real dates, not text).\n- Order by the parsed timestamp ascending.\n- Trap: ordering the raw text sorts by month first, across years.\n",
    "expected.txt":
        "6\t2022-03-01\n3\t2022-03-02\n1\t2022-03-14\n4\t2022-11-30\n7\t2023-02-28\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"dates\"}\n",
    "schema.sql":
        "CREATE TABLE signups (\n  id          INT PRIMARY KEY,\n  email       VARCHAR(40) NOT NULL,\n  signup_text VARCHAR(20) NOT NULL\n);\nINSERT INTO signups (id, email, signup_text) VALUES\n  (1, 'a@example.org', '03/14/2022 18:45'),\n  (2, 'b@example.org', '12/01/2021 08:00'),\n  (3, 'c@example.org', '03/02/2022 23:10'),\n  (4, 'd@example.org', '11/30/2022 00:00'),\n  (5, 'e@example.org', '01/09/2022 12:30'),\n  (6, 'f@example.org', '03/01/2022 00:00'),\n  (7, 'g@example.org', '02/28/2023 07:05');\n",
    "tables.json":
        "{\n \"signups\": {\n  \"columns\": [\n   \"id\",\n   \"email\",\n   \"signup_text\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"a@example.org\",\n    \"03/14/2022 18:45\"\n   ],\n   [\n    \"2\",\n    \"b@example.org\",\n    \"12/01/2021 08:00\"\n   ],\n   [\n    \"3\",\n    \"c@example.org\",\n    \"03/02/2022 23:10\"\n   ],\n   [\n    \"4\",\n    \"d@example.org\",\n    \"11/30/2022 00:00\"\n   ],\n   [\n    \"5\",\n    \"e@example.org\",\n    \"01/09/2022 12:30\"\n   ],\n   [\n    \"6\",\n    \"f@example.org\",\n    \"03/01/2022 00:00\"\n   ],\n   [\n    \"7\",\n    \"g@example.org\",\n    \"02/28/2023 07:05\"\n   ]\n  ]\n }\n}\n",
  },
  "06_number_traps": {
    "DOCS-task.md":
        "# Number traps: AVG scale, ROUND, CAST AS DECIMAL\n\n`team_results` has one row per team per season.\n\nOutput columns (no header), per team:\n\n1. `team`\n2. average wins, `ROUND`ed to 2 decimals\n3. average games, NOT rounded (print whatever MySQL gives you)\n4. win percentage `100 * SUM(wins) / SUM(games)` as `DECIMAL(5,1)`\n   via `CAST`\n\n- Order by `team` ascending.\n- Trap: `AVG()` of an integer column returns 4 decimals (`2.5000`), and\n  `/` is decimal division in MySQL (use `DIV` for the integer kind).\n",
    "expected.txt":
        "Hawks\t8.33\t12.6667\t65.8\nLions\t5.50\t10.0000\t55.0\nOwls\t0.00\t8.0000\t0.0\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"number-format\"}\n",
    "schema.sql":
        "CREATE TABLE team_results (\n  id     INT PRIMARY KEY,\n  team   VARCHAR(20) NOT NULL,\n  season INT         NOT NULL,\n  wins   INT         NOT NULL,\n  games  INT         NOT NULL\n);\nINSERT INTO team_results (id, team, season, wins, games) VALUES\n  (1, 'Hawks', 2021, 7, 12), (2, 'Hawks', 2022, 8, 12),\n  (3, 'Hawks', 2023, 10, 14), (4, 'Lions', 2021, 5, 10),\n  (5, 'Lions', 2022, 6, 10), (6, 'Owls', 2022, 0, 8);\n",
    "tables.json":
        "{\n \"team_results\": {\n  \"columns\": [\n   \"id\",\n   \"team\",\n   \"season\",\n   \"wins\",\n   \"games\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Hawks\",\n    \"2021\",\n    \"7\",\n    \"12\"\n   ],\n   [\n    \"2\",\n    \"Hawks\",\n    \"2022\",\n    \"8\",\n    \"12\"\n   ],\n   [\n    \"3\",\n    \"Hawks\",\n    \"2023\",\n    \"10\",\n    \"14\"\n   ],\n   [\n    \"4\",\n    \"Lions\",\n    \"2021\",\n    \"5\",\n    \"10\"\n   ],\n   [\n    \"5\",\n    \"Lions\",\n    \"2022\",\n    \"6\",\n    \"10\"\n   ],\n   [\n    \"6\",\n    \"Owls\",\n    \"2022\",\n    \"0\",\n    \"8\"\n   ]\n  ]\n }\n}\n",
  },
  "07_number_format": {
    "DOCS-task.md":
        "# Thousands separators with FORMAT\n\n`invoices` has one row per invoice.\n\nOutput columns (no header), per customer:\n\n1. `customer`\n2. total amount with thousands separators and 2 decimals (`35,200.59`)\n3. average amount with thousands separators and 0 decimals\n\n- Order by the numeric total descending (not the formatted text).\n- Trap: `FORMAT` returns text, so sort on the `SUM`, and `FORMAT(x, 0)` is\n  not the same string as `ROUND(x)` (no separators).\n",
    "expected.txt":
        "Cog\t1,002,500.25\t501,250\nAcme\t35,200.59\t11,734\nBolt\t999.99\t1,000\nDyn\t9.00\t5\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"number-format\"}\n",
    "schema.sql":
        "CREATE TABLE invoices (\n  id       INT PRIMARY KEY,\n  customer VARCHAR(20)    NOT NULL,\n  amount   DECIMAL(12, 2) NOT NULL\n);\nINSERT INTO invoices (id, customer, amount) VALUES\n  (1, 'Acme', 1200.50), (2, 'Acme', 33999.99), (3, 'Acme', 0.10),\n  (4, 'Bolt', 999.99), (5, 'Cog', 1000000.00), (6, 'Cog', 2500.25),\n  (7, 'Dyn', 5.00), (8, 'Dyn', 4.00);\n",
    "tables.json":
        "{\n \"invoices\": {\n  \"columns\": [\n   \"id\",\n   \"customer\",\n   \"amount\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Acme\",\n    \"1200.50\"\n   ],\n   [\n    \"2\",\n    \"Acme\",\n    \"33999.99\"\n   ],\n   [\n    \"3\",\n    \"Acme\",\n    \"0.10\"\n   ],\n   [\n    \"4\",\n    \"Bolt\",\n    \"999.99\"\n   ],\n   [\n    \"5\",\n    \"Cog\",\n    \"1000000.00\"\n   ],\n   [\n    \"6\",\n    \"Cog\",\n    \"2500.25\"\n   ],\n   [\n    \"7\",\n    \"Dyn\",\n    \"5.00\"\n   ],\n   [\n    \"8\",\n    \"Dyn\",\n    \"4.00\"\n   ]\n  ]\n }\n}\n",
  },
  "08_anti_join": {
    "DOCS-task.md":
        "# LEFT JOIN anti-join and NULL handling\n\nList customers who have never placed a valid order. An order is valid when\nits status is not `cancelled`; a customer with only cancelled orders (or no\norders) qualifies.\n\nOutput columns (no header): `name`, `phone`, where a missing phone prints as\n`n/a`.\n\n- Order by `name` ascending.\n- Trap: put the status condition in the `ON` clause, not in `WHERE`, or the\n  cancelled-only customers vanish.\n",
    "expected.txt": "Boris\tn/a\nCleo\t555-0103\nDara\tn/a\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"joins-null\"}\n",
    "schema.sql":
        "CREATE TABLE customers (\n  id    INT PRIMARY KEY,\n  name  VARCHAR(20) NOT NULL,\n  phone VARCHAR(20) NULL\n);\nCREATE TABLE orders (\n  id          INT PRIMARY KEY,\n  customer_id INT         NOT NULL,\n  status      VARCHAR(10) NOT NULL\n);\nINSERT INTO customers (id, name, phone) VALUES\n  (1, 'Alma', '555-0101'), (2, 'Boris', NULL), (3, 'Cleo', '555-0103'),\n  (4, 'Dara', NULL), (5, 'Egon', '555-0105');\nINSERT INTO orders (id, customer_id, status) VALUES\n  (1, 1, 'shipped'), (2, 3, 'cancelled'), (3, 3, 'cancelled'),\n  (4, 5, 'pending'), (5, 1, 'cancelled');\n",
    "tables.json":
        "{\n \"customers\": {\n  \"columns\": [\n   \"id\",\n   \"name\",\n   \"phone\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Alma\",\n    \"555-0101\"\n   ],\n   [\n    \"2\",\n    \"Boris\",\n    \"NULL\"\n   ],\n   [\n    \"3\",\n    \"Cleo\",\n    \"555-0103\"\n   ],\n   [\n    \"4\",\n    \"Dara\",\n    \"NULL\"\n   ],\n   [\n    \"5\",\n    \"Egon\",\n    \"555-0105\"\n   ]\n  ]\n },\n \"orders\": {\n  \"columns\": [\n   \"id\",\n   \"customer_id\",\n   \"status\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"1\",\n    \"shipped\"\n   ],\n   [\n    \"2\",\n    \"3\",\n    \"cancelled\"\n   ],\n   [\n    \"3\",\n    \"3\",\n    \"cancelled\"\n   ],\n   [\n    \"4\",\n    \"5\",\n    \"pending\"\n   ],\n   [\n    \"5\",\n    \"1\",\n    \"cancelled\"\n   ]\n  ]\n }\n}\n",
  },
  "09_group_having": {
    "DOCS-task.md":
        "# GROUP BY with WHERE versus HAVING\n\n`tickets` holds support tickets with hours spent. Ignoring `low` priority\ntickets, find teams with at least 3 tickets AND at least 10 total hours.\n\nOutput columns (no header): `team`, ticket count, total hours.\n\n- Order by total hours descending, then `team` ascending.\n- Row filters (`priority`) go in `WHERE`; aggregate filters in `HAVING`.\n",
    "expected.txt": "Gamma\t4\t16.0\nAlpha\t3\t11.0\nEps\t3\t10.0\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"group-having\"}\n",
    "schema.sql":
        "CREATE TABLE tickets (\n  id       INT PRIMARY KEY,\n  team     VARCHAR(10)   NOT NULL,\n  priority VARCHAR(10)   NOT NULL,\n  hours    DECIMAL(5, 1) NOT NULL\n);\nINSERT INTO tickets (id, team, priority, hours) VALUES\n  (1, 'Alpha', 'high', 5.0), (2, 'Alpha', 'medium', 3.5),\n  (3, 'Alpha', 'low', 9.0), (4, 'Alpha', 'high', 2.5),\n  (5, 'Beta', 'medium', 4.0), (6, 'Beta', 'high', 6.0),\n  (7, 'Gamma', 'high', 4.0), (8, 'Gamma', 'medium', 4.0),\n  (9, 'Gamma', 'high', 4.0), (10, 'Gamma', 'medium', 4.0),\n  (11, 'Delta', 'medium', 1.0), (12, 'Delta', 'medium', 1.0),\n  (13, 'Delta', 'low', 50.0), (14, 'Delta', 'high', 1.0),\n  (15, 'Eps', 'medium', 3.5), (16, 'Eps', 'medium', 3.5),\n  (17, 'Eps', 'high', 3.0);\n",
    "tables.json":
        "{\n \"tickets\": {\n  \"columns\": [\n   \"id\",\n   \"team\",\n   \"priority\",\n   \"hours\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Alpha\",\n    \"high\",\n    \"5.0\"\n   ],\n   [\n    \"2\",\n    \"Alpha\",\n    \"medium\",\n    \"3.5\"\n   ],\n   [\n    \"3\",\n    \"Alpha\",\n    \"low\",\n    \"9.0\"\n   ],\n   [\n    \"4\",\n    \"Alpha\",\n    \"high\",\n    \"2.5\"\n   ],\n   [\n    \"5\",\n    \"Beta\",\n    \"medium\",\n    \"4.0\"\n   ],\n   [\n    \"6\",\n    \"Beta\",\n    \"high\",\n    \"6.0\"\n   ],\n   [\n    \"7\",\n    \"Gamma\",\n    \"high\",\n    \"4.0\"\n   ],\n   [\n    \"8\",\n    \"Gamma\",\n    \"medium\",\n    \"4.0\"\n   ],\n   [\n    \"9\",\n    \"Gamma\",\n    \"high\",\n    \"4.0\"\n   ],\n   [\n    \"10\",\n    \"Gamma\",\n    \"medium\",\n    \"4.0\"\n   ],\n   [\n    \"11\",\n    \"Delta\",\n    \"medium\",\n    \"1.0\"\n   ],\n   [\n    \"12\",\n    \"Delta\",\n    \"medium\",\n    \"1.0\"\n   ],\n   [\n    \"13\",\n    \"Delta\",\n    \"low\",\n    \"50.0\"\n   ],\n   [\n    \"14\",\n    \"Delta\",\n    \"high\",\n    \"1.0\"\n   ],\n   [\n    \"15\",\n    \"Eps\",\n    \"medium\",\n    \"3.5\"\n   ],\n   [\n    \"16\",\n    \"Eps\",\n    \"medium\",\n    \"3.5\"\n   ],\n   [\n    \"17\",\n    \"Eps\",\n    \"high\",\n    \"3.0\"\n   ]\n  ]\n }\n}\n",
  },
  "10_window_topn": {
    "DOCS-task.md":
        "# Top-N per group with DENSE_RANK\n\nShow employees whose salary is among the two highest DISTINCT salaries in\ntheir department (ties share a rank, so more than two people can appear).\n\nOutput columns (no header): `dept`, `name`, `salary`, the dense rank.\n\n- Order by `dept`, then rank, then `name` ascending.\n- `RANK()` would skip numbers after ties; this drill wants `DENSE_RANK()`.\n",
    "expected.txt":
        "Eng\tAva\t150\t1\nEng\tBen\t150\t1\nEng\tCal\t130\t2\nOps\tFay\t90\t1\nOps\tGus\t80\t2\nSales\tIvy\t100\t1\nSales\tJon\t100\t1\nSales\tKim\t100\t1\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"window\"}\n",
    "schema.sql":
        "CREATE TABLE employees (\n  id     INT PRIMARY KEY,\n  name   VARCHAR(10) NOT NULL,\n  dept   VARCHAR(10) NOT NULL,\n  salary INT         NOT NULL\n);\nINSERT INTO employees (id, name, dept, salary) VALUES\n  (1, 'Ava', 'Eng', 150), (2, 'Ben', 'Eng', 150), (3, 'Cal', 'Eng', 130),\n  (4, 'Dev', 'Eng', 120), (5, 'Eli', 'Eng', 120), (6, 'Fay', 'Ops', 90),\n  (7, 'Gus', 'Ops', 80), (8, 'Hal', 'Ops', 70), (9, 'Ivy', 'Sales', 100),\n  (10, 'Jon', 'Sales', 100), (11, 'Kim', 'Sales', 100);\n",
    "tables.json":
        "{\n \"employees\": {\n  \"columns\": [\n   \"id\",\n   \"name\",\n   \"dept\",\n   \"salary\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Ava\",\n    \"Eng\",\n    \"150\"\n   ],\n   [\n    \"2\",\n    \"Ben\",\n    \"Eng\",\n    \"150\"\n   ],\n   [\n    \"3\",\n    \"Cal\",\n    \"Eng\",\n    \"130\"\n   ],\n   [\n    \"4\",\n    \"Dev\",\n    \"Eng\",\n    \"120\"\n   ],\n   [\n    \"5\",\n    \"Eli\",\n    \"Eng\",\n    \"120\"\n   ],\n   [\n    \"6\",\n    \"Fay\",\n    \"Ops\",\n    \"90\"\n   ],\n   [\n    \"7\",\n    \"Gus\",\n    \"Ops\",\n    \"80\"\n   ],\n   [\n    \"8\",\n    \"Hal\",\n    \"Ops\",\n    \"70\"\n   ],\n   [\n    \"9\",\n    \"Ivy\",\n    \"Sales\",\n    \"100\"\n   ],\n   [\n    \"10\",\n    \"Jon\",\n    \"Sales\",\n    \"100\"\n   ],\n   [\n    \"11\",\n    \"Kim\",\n    \"Sales\",\n    \"100\"\n   ]\n  ]\n }\n}\n",
  },
  "11_lag_gap": {
    "DOCS-task.md":
        "# LAG and DATEDIFF: find long gaps between logins\n\n`logins` has one row per user per day they logged in. Find every pair of\nconsecutive logins by the same user that are 7 or more days apart.\n\nOutput columns (no header): `user_name`, previous login date, login date,\ngap in days.\n\n- Order by `user_name`, then login date ascending.\n- Window functions cannot appear in `WHERE`; wrap them in a CTE or subquery.\n",
    "expected.txt":
        "amy\t2023-01-02\t2023-01-10\t8\namy\t2023-01-10\t2023-01-17\t7\namy\t2023-01-17\t2023-02-01\t15\ndan\t2024-02-20\t2024-03-01\t10\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"window\"}\n",
    "schema.sql":
        "CREATE TABLE logins (\n  user_name VARCHAR(10) NOT NULL,\n  login_on  DATE        NOT NULL,\n  PRIMARY KEY (user_name, login_on)\n);\nINSERT INTO logins (user_name, login_on) VALUES\n  ('amy', '2023-01-01'), ('amy', '2023-01-02'), ('amy', '2023-01-10'),\n  ('amy', '2023-01-17'), ('amy', '2023-02-01'), ('bo', '2023-03-01'),\n  ('bo', '2023-03-05'), ('cat', '2023-01-05'), ('dan', '2024-02-20'),\n  ('dan', '2024-03-01');\n",
    "tables.json":
        "{\n \"logins\": {\n  \"columns\": [\n   \"user_name\",\n   \"login_on\"\n  ],\n  \"rows\": [\n   [\n    \"amy\",\n    \"2023-01-01\"\n   ],\n   [\n    \"amy\",\n    \"2023-01-02\"\n   ],\n   [\n    \"amy\",\n    \"2023-01-10\"\n   ],\n   [\n    \"amy\",\n    \"2023-01-17\"\n   ],\n   [\n    \"amy\",\n    \"2023-02-01\"\n   ],\n   [\n    \"bo\",\n    \"2023-03-01\"\n   ],\n   [\n    \"bo\",\n    \"2023-03-05\"\n   ],\n   [\n    \"cat\",\n    \"2023-01-05\"\n   ],\n   [\n    \"dan\",\n    \"2024-02-20\"\n   ],\n   [\n    \"dan\",\n    \"2024-03-01\"\n   ]\n  ]\n }\n}\n",
  },
  "12_concat_percent": {
    "DOCS-task.md":
        "# CONCAT and percentage formatting\n\n`poll_votes` has the vote count per option for several polls. For each\noption print its share of its own poll's votes with one decimal.\n\nOutput columns (no header): `poll_id`, then text like `Red: 42.9%`.\n\n- Order by `poll_id`, then votes descending, then option name ascending.\n- A share of exactly 50 prints `50.0%` and zero prints `0.0%`.\n- Trap: `ROUND(x, 1)` keeps the trailing `.0` only on a DECIMAL, so do the\n  arithmetic in decimal, not by dividing integers with `DIV`.\n",
    "expected.txt":
        "1\tGreen: 42.9%\n1\tRed: 42.9%\n1\tBlue: 14.3%\n2\tNo: 50.0%\n2\tYes: 50.0%\n3\tSure: 100.0%\n3\tMaybe: 0.0%\n",
    "meta.json": "{\"kind\": \"write\", \"topic\": \"strings\"}\n",
    "schema.sql":
        "CREATE TABLE poll_votes (\n  poll_id     INT         NOT NULL,\n  option_name VARCHAR(10) NOT NULL,\n  votes       INT         NOT NULL,\n  PRIMARY KEY (poll_id, option_name)\n);\nINSERT INTO poll_votes (poll_id, option_name, votes) VALUES\n  (1, 'Red', 3), (1, 'Green', 3), (1, 'Blue', 1),\n  (2, 'Yes', 5), (2, 'No', 5),\n  (3, 'Maybe', 0), (3, 'Sure', 4);\n",
    "tables.json":
        "{\n \"poll_votes\": {\n  \"columns\": [\n   \"poll_id\",\n   \"option_name\",\n   \"votes\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Blue\",\n    \"1\"\n   ],\n   [\n    \"1\",\n    \"Green\",\n    \"3\"\n   ],\n   [\n    \"1\",\n    \"Red\",\n    \"3\"\n   ],\n   [\n    \"2\",\n    \"No\",\n    \"5\"\n   ],\n   [\n    \"2\",\n    \"Yes\",\n    \"5\"\n   ],\n   [\n    \"3\",\n    \"Maybe\",\n    \"0\"\n   ],\n   [\n    \"3\",\n    \"Sure\",\n    \"4\"\n   ]\n  ]\n }\n}\n",
  },
  "t01_null_not_equal": {
    "DOCS-task.md":
        "# Predict: NULL and !=\n\nWhich customers does a `!=` filter keep when some `referee` values are NULL?\n\nPredict the exact output of the query before running it: one grid row per\nresult row, `NULL` for SQL NULL, no header. If the query fails, type `ERROR`\nin the first cell.\n",
    "expected.txt": "Bob\n",
    "meta.json": "{\"kind\": \"predict\", \"topic\": \"basics\"}\n",
    "query.sql": "SELECT name FROM customers WHERE referee != 2 ORDER BY id;\n",
    "schema.sql":
        "CREATE TABLE customers (id INT, name VARCHAR(10), referee INT);\nINSERT INTO customers VALUES (1, 'Ann', NULL), (2, 'Bob', 1), (3, 'Cid', 2), (4, 'Dee', NULL);\nCREATE TABLE orders (id INT, customer_id INT, amount INT, status VARCHAR(10));\nINSERT INTO orders VALUES (10, 1, 50, 'paid'), (11, 1, 70, 'refunded'), (12, 2, 30, 'paid');\n",
    "tables.json":
        "{\n \"customers\": {\n  \"columns\": [\n   \"id\",\n   \"name\",\n   \"referee\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Ann\",\n    \"NULL\"\n   ],\n   [\n    \"2\",\n    \"Bob\",\n    \"1\"\n   ],\n   [\n    \"3\",\n    \"Cid\",\n    \"2\"\n   ],\n   [\n    \"4\",\n    \"Dee\",\n    \"NULL\"\n   ]\n  ]\n },\n \"orders\": {\n  \"columns\": [\n   \"id\",\n   \"customer_id\",\n   \"amount\",\n   \"status\"\n  ],\n  \"rows\": [\n   [\n    \"10\",\n    \"1\",\n    \"50\",\n    \"paid\"\n   ],\n   [\n    \"11\",\n    \"1\",\n    \"70\",\n    \"refunded\"\n   ],\n   [\n    \"12\",\n    \"2\",\n    \"30\",\n    \"paid\"\n   ]\n  ]\n }\n}\n",
  },
  "t02_null_is_null": {
    "DOCS-task.md":
        "# Predict: NULL needs IS NULL\n\nThe same filter, now with an explicit NULL branch. How many rows, and why does it differ from the plain `!=` version?\n\nPredict the exact output of the query before running it: one grid row per\nresult row, `NULL` for SQL NULL, no header. If the query fails, type `ERROR`\nin the first cell.\n",
    "expected.txt": "Ann\nBob\nDee\n",
    "meta.json": "{\"kind\": \"predict\", \"topic\": \"basics\"}\n",
    "query.sql":
        "SELECT name FROM customers WHERE referee != 2 OR referee IS NULL ORDER BY id;\n",
    "schema.sql":
        "CREATE TABLE customers (id INT, name VARCHAR(10), referee INT);\nINSERT INTO customers VALUES (1, 'Ann', NULL), (2, 'Bob', 1), (3, 'Cid', 2), (4, 'Dee', NULL);\nCREATE TABLE orders (id INT, customer_id INT, amount INT, status VARCHAR(10));\nINSERT INTO orders VALUES (10, 1, 50, 'paid'), (11, 1, 70, 'refunded'), (12, 2, 30, 'paid');\n",
    "tables.json":
        "{\n \"customers\": {\n  \"columns\": [\n   \"id\",\n   \"name\",\n   \"referee\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Ann\",\n    \"NULL\"\n   ],\n   [\n    \"2\",\n    \"Bob\",\n    \"1\"\n   ],\n   [\n    \"3\",\n    \"Cid\",\n    \"2\"\n   ],\n   [\n    \"4\",\n    \"Dee\",\n    \"NULL\"\n   ]\n  ]\n },\n \"orders\": {\n  \"columns\": [\n   \"id\",\n   \"customer_id\",\n   \"amount\",\n   \"status\"\n  ],\n  \"rows\": [\n   [\n    \"10\",\n    \"1\",\n    \"50\",\n    \"paid\"\n   ],\n   [\n    \"11\",\n    \"1\",\n    \"70\",\n    \"refunded\"\n   ],\n   [\n    \"12\",\n    \"2\",\n    \"30\",\n    \"paid\"\n   ]\n  ]\n }\n}\n",
  },
  "t03_left_join_on": {
    "DOCS-task.md":
        "# Predict: LEFT JOIN condition in ON\n\nThe extra condition sits in the `ON` clause. Which customers appear, and what is in `o.id` for each?\n\nPredict the exact output of the query before running it: one grid row per\nresult row, `NULL` for SQL NULL, no header. If the query fails, type `ERROR`\nin the first cell.\n",
    "expected.txt": "Ann\t10\nBob\t12\nCid\tNULL\nDee\tNULL\n",
    "meta.json": "{\"kind\": \"predict\", \"topic\": \"basics\"}\n",
    "query.sql":
        "SELECT c.name, o.id FROM customers c\nLEFT JOIN orders o ON o.customer_id = c.id AND o.status = 'paid'\nORDER BY c.id, o.id;\n",
    "schema.sql":
        "CREATE TABLE customers (id INT, name VARCHAR(10), referee INT);\nINSERT INTO customers VALUES (1, 'Ann', NULL), (2, 'Bob', 1), (3, 'Cid', 2), (4, 'Dee', NULL);\nCREATE TABLE orders (id INT, customer_id INT, amount INT, status VARCHAR(10));\nINSERT INTO orders VALUES (10, 1, 50, 'paid'), (11, 1, 70, 'refunded'), (12, 2, 30, 'paid');\n",
    "tables.json":
        "{\n \"customers\": {\n  \"columns\": [\n   \"id\",\n   \"name\",\n   \"referee\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Ann\",\n    \"NULL\"\n   ],\n   [\n    \"2\",\n    \"Bob\",\n    \"1\"\n   ],\n   [\n    \"3\",\n    \"Cid\",\n    \"2\"\n   ],\n   [\n    \"4\",\n    \"Dee\",\n    \"NULL\"\n   ]\n  ]\n },\n \"orders\": {\n  \"columns\": [\n   \"id\",\n   \"customer_id\",\n   \"amount\",\n   \"status\"\n  ],\n  \"rows\": [\n   [\n    \"10\",\n    \"1\",\n    \"50\",\n    \"paid\"\n   ],\n   [\n    \"11\",\n    \"1\",\n    \"70\",\n    \"refunded\"\n   ],\n   [\n    \"12\",\n    \"2\",\n    \"30\",\n    \"paid\"\n   ]\n  ]\n }\n}\n",
  },
  "t04_left_join_where": {
    "DOCS-task.md":
        "# Predict: LEFT JOIN condition in WHERE\n\nThe same condition moved to `WHERE`. Which customers disappear, and why?\n\nPredict the exact output of the query before running it: one grid row per\nresult row, `NULL` for SQL NULL, no header. If the query fails, type `ERROR`\nin the first cell.\n",
    "expected.txt": "Ann\t10\nBob\t12\n",
    "meta.json": "{\"kind\": \"predict\", \"topic\": \"basics\"}\n",
    "query.sql":
        "SELECT c.name, o.id FROM customers c\nLEFT JOIN orders o ON o.customer_id = c.id\nWHERE o.status = 'paid'\nORDER BY c.id, o.id;\n",
    "schema.sql":
        "CREATE TABLE customers (id INT, name VARCHAR(10), referee INT);\nINSERT INTO customers VALUES (1, 'Ann', NULL), (2, 'Bob', 1), (3, 'Cid', 2), (4, 'Dee', NULL);\nCREATE TABLE orders (id INT, customer_id INT, amount INT, status VARCHAR(10));\nINSERT INTO orders VALUES (10, 1, 50, 'paid'), (11, 1, 70, 'refunded'), (12, 2, 30, 'paid');\n",
    "tables.json":
        "{\n \"customers\": {\n  \"columns\": [\n   \"id\",\n   \"name\",\n   \"referee\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Ann\",\n    \"NULL\"\n   ],\n   [\n    \"2\",\n    \"Bob\",\n    \"1\"\n   ],\n   [\n    \"3\",\n    \"Cid\",\n    \"2\"\n   ],\n   [\n    \"4\",\n    \"Dee\",\n    \"NULL\"\n   ]\n  ]\n },\n \"orders\": {\n  \"columns\": [\n   \"id\",\n   \"customer_id\",\n   \"amount\",\n   \"status\"\n  ],\n  \"rows\": [\n   [\n    \"10\",\n    \"1\",\n    \"50\",\n    \"paid\"\n   ],\n   [\n    \"11\",\n    \"1\",\n    \"70\",\n    \"refunded\"\n   ],\n   [\n    \"12\",\n    \"2\",\n    \"30\",\n    \"paid\"\n   ]\n  ]\n }\n}\n",
  },
  "t05_anti_join": {
    "DOCS-task.md":
        "# Predict: Anti-join\n\nCustomers with no order at all.\n\nPredict the exact output of the query before running it: one grid row per\nresult row, `NULL` for SQL NULL, no header. If the query fails, type `ERROR`\nin the first cell.\n",
    "expected.txt": "Cid\nDee\n",
    "meta.json": "{\"kind\": \"predict\", \"topic\": \"basics\"}\n",
    "query.sql":
        "SELECT c.name FROM customers c\nLEFT JOIN orders o ON o.customer_id = c.id\nWHERE o.id IS NULL\nORDER BY c.id;\n",
    "schema.sql":
        "CREATE TABLE customers (id INT, name VARCHAR(10), referee INT);\nINSERT INTO customers VALUES (1, 'Ann', NULL), (2, 'Bob', 1), (3, 'Cid', 2), (4, 'Dee', NULL);\nCREATE TABLE orders (id INT, customer_id INT, amount INT, status VARCHAR(10));\nINSERT INTO orders VALUES (10, 1, 50, 'paid'), (11, 1, 70, 'refunded'), (12, 2, 30, 'paid');\n",
    "tables.json":
        "{\n \"customers\": {\n  \"columns\": [\n   \"id\",\n   \"name\",\n   \"referee\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Ann\",\n    \"NULL\"\n   ],\n   [\n    \"2\",\n    \"Bob\",\n    \"1\"\n   ],\n   [\n    \"3\",\n    \"Cid\",\n    \"2\"\n   ],\n   [\n    \"4\",\n    \"Dee\",\n    \"NULL\"\n   ]\n  ]\n },\n \"orders\": {\n  \"columns\": [\n   \"id\",\n   \"customer_id\",\n   \"amount\",\n   \"status\"\n  ],\n  \"rows\": [\n   [\n    \"10\",\n    \"1\",\n    \"50\",\n    \"paid\"\n   ],\n   [\n    \"11\",\n    \"1\",\n    \"70\",\n    \"refunded\"\n   ],\n   [\n    \"12\",\n    \"2\",\n    \"30\",\n    \"paid\"\n   ]\n  ]\n }\n}\n",
  },
  "t06_alias_in_where": {
    "DOCS-task.md":
        "# Predict: Execution order: alias in WHERE\n\nThink about the logical order FROM, JOIN, WHERE, GROUP BY, HAVING, SELECT, ORDER BY, LIMIT.\n\nPredict the exact output of the query before running it: one grid row per\nresult row, `NULL` for SQL NULL, no header. If the query fails, type `ERROR`\nin the first cell.\n",
    "expected.txt": "ERROR 1054\n",
    "meta.json":
        "{\"kind\": \"predict\", \"topic\": \"basics\", \"error_code\": 1054, \"error_message\": \"ERROR 1054 (42S22) at line 1: Unknown column 'total' in 'where clause'\"}\n",
    "query.sql":
        "SELECT customer_id, SUM(amount) AS total FROM orders WHERE total > 60 GROUP BY customer_id;\n",
    "schema.sql":
        "CREATE TABLE customers (id INT, name VARCHAR(10), referee INT);\nINSERT INTO customers VALUES (1, 'Ann', NULL), (2, 'Bob', 1), (3, 'Cid', 2), (4, 'Dee', NULL);\nCREATE TABLE orders (id INT, customer_id INT, amount INT, status VARCHAR(10));\nINSERT INTO orders VALUES (10, 1, 50, 'paid'), (11, 1, 70, 'refunded'), (12, 2, 30, 'paid');\n",
    "tables.json":
        "{\n \"customers\": {\n  \"columns\": [\n   \"id\",\n   \"name\",\n   \"referee\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Ann\",\n    \"NULL\"\n   ],\n   [\n    \"2\",\n    \"Bob\",\n    \"1\"\n   ],\n   [\n    \"3\",\n    \"Cid\",\n    \"2\"\n   ],\n   [\n    \"4\",\n    \"Dee\",\n    \"NULL\"\n   ]\n  ]\n },\n \"orders\": {\n  \"columns\": [\n   \"id\",\n   \"customer_id\",\n   \"amount\",\n   \"status\"\n  ],\n  \"rows\": [\n   [\n    \"10\",\n    \"1\",\n    \"50\",\n    \"paid\"\n   ],\n   [\n    \"11\",\n    \"1\",\n    \"70\",\n    \"refunded\"\n   ],\n   [\n    \"12\",\n    \"2\",\n    \"30\",\n    \"paid\"\n   ]\n  ]\n }\n}\n",
  },
  "t07_having_alias": {
    "DOCS-task.md":
        "# Predict: HAVING sees the alias\n\nThe fixed form of the previous query. Why does `HAVING` see `total` when `WHERE` could not?\n\nPredict the exact output of the query before running it: one grid row per\nresult row, `NULL` for SQL NULL, no header. If the query fails, type `ERROR`\nin the first cell.\n",
    "expected.txt": "1\t120\n",
    "meta.json": "{\"kind\": \"predict\", \"topic\": \"basics\"}\n",
    "query.sql":
        "SELECT customer_id, SUM(amount) AS total FROM orders GROUP BY customer_id HAVING total > 60 ORDER BY customer_id;\n",
    "schema.sql":
        "CREATE TABLE customers (id INT, name VARCHAR(10), referee INT);\nINSERT INTO customers VALUES (1, 'Ann', NULL), (2, 'Bob', 1), (3, 'Cid', 2), (4, 'Dee', NULL);\nCREATE TABLE orders (id INT, customer_id INT, amount INT, status VARCHAR(10));\nINSERT INTO orders VALUES (10, 1, 50, 'paid'), (11, 1, 70, 'refunded'), (12, 2, 30, 'paid');\n",
    "tables.json":
        "{\n \"customers\": {\n  \"columns\": [\n   \"id\",\n   \"name\",\n   \"referee\"\n  ],\n  \"rows\": [\n   [\n    \"1\",\n    \"Ann\",\n    \"NULL\"\n   ],\n   [\n    \"2\",\n    \"Bob\",\n    \"1\"\n   ],\n   [\n    \"3\",\n    \"Cid\",\n    \"2\"\n   ],\n   [\n    \"4\",\n    \"Dee\",\n    \"NULL\"\n   ]\n  ]\n },\n \"orders\": {\n  \"columns\": [\n   \"id\",\n   \"customer_id\",\n   \"amount\",\n   \"status\"\n  ],\n  \"rows\": [\n   [\n    \"10\",\n    \"1\",\n    \"50\",\n    \"paid\"\n   ],\n   [\n    \"11\",\n    \"1\",\n    \"70\",\n    \"refunded\"\n   ],\n   [\n    \"12\",\n    \"2\",\n    \"30\",\n    \"paid\"\n   ]\n  ]\n }\n}\n",
  },
};
