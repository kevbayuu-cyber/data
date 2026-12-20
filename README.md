# Joara microservices – load test scripts and results

Test plans, automation scripts, and summarized results for the article
**"Performance and scalability analysis of Joara food-ordering microservices using Docker Compose and JMeter"**
(*Nuansa Informatika*, 2026) by Muhammad Vigar Septianta Pratama, Mohammad Dani Anwar,
Ahmad Isnainil Fadhili, and Muhammad Kevin Bayu Maulidi.

The system under test is the Joara application (user, order, and payment services, each with its own
PostgreSQL database) run with Docker Compose on a single laptop, with one replica per service.

- Application repository (docker-compose.yml): `<add link to the Joara repository>`
- Raw measurement data (about 500 MB, 240 CSV files): `<add Zenodo DOI>`

## Contents

| Path | Purpose |
|---|---|
| `login.jmx` | Experiment 1, login-only scenario |
| `alur.jmx` | Experiment 1, order-payment flow (login, create order, create QRIS, mock payment) |
| `endpoint.jmx` | Experiment 2, 12 endpoints tested one at a time |
| `seed-orders.sql`, `seed-payments.sql` | Synthetic data seeding templates (`__N__` rows, `__MEMBER__` user) |
| `jalankan-uji.ps1` | Runs Experiment 1 (`-Skenario login` or `alur`) |
| `jalankan-endpoint.ps1` | Runs Experiment 2 (phases 1–3) |
| `rangkum-hasil.ps1`, `rangkum-endpoint.ps1` | Summarize raw results into `ringkasan*.csv` |
| `bukti-query.ps1` | Collects `EXPLAIN ANALYZE` evidence for the heavy queries |
| `results/` | Summarized results and query-plan output (see below) |

Script comments and console messages are in Indonesian; parameter names are listed below.

## Requirements

- Windows with PowerShell 5.1 or later
- Docker Desktop (the study used about 6.7 GiB of memory allocated to Docker)
- Apache JMeter 5.6.3 and Java 21
- The Joara repository cloned next to this folder (`..\joara-microservices`), or pass `-ComposeDir`

Default JMeter path is `C:\apache-jmeter-5.6.3\bin\jmeter.bat`; override it with `-Jmeter`.

## How to run

Open PowerShell in this folder, make sure Docker Desktop is running, and avoid running other heavy applications.

```powershell
# Experiment 1: 10/50/100/200 virtual users, 3 repetitions, 60 s each
.\jalankan-uji.ps1                    # login-only
.\jalankan-uji.ps1 -Skenario alur     # order-payment flow
.\rangkum-hasil.ps1

# Experiment 2, phase 1: 12 endpoints x 50 users x 3 repetitions
.\jalankan-endpoint.ps1
.\rangkum-endpoint.ps1

# Experiment 2, phase 2: user scalability on three heavy endpoints
.\jalankan-endpoint.ps1 -Endpoints register,orders_super,pay_decode -Users 10,100,200

# Experiment 2, phase 3: data volume
.\jalankan-endpoint.ps1 -Endpoints orders_super,orders_admin,pay_decode,pay_order -Users 50 -DataSize 1000,10000,50000

# Query-plan evidence at 50,000 rows
.\bukti-query.ps1 -DataSize 50000
```

Endpoint names: `me, login, register, orders_member, orders_id, orders_admin, orders_super,
pay_order, pay_decode, patch_status, patch_markpaid, patch_paystatus`.
Useful parameters: `-Reps` (default 3), `-Duration` (seconds, default 60), `-Users`, `-DataSize`.

The scripts create test accounts (`uji@demo.com`, `kurir@demo.com`, password `demo123`) and staff
accounts through the application's own endpoints, and read `APP_KEY` and `INTERNAL_KEY` from the running
containers. No credentials are stored in this repository. The scripts write a temporary properties file
with access tokens and delete it after each run; it is ignored by `.gitignore`.

## Raw data naming (published separately)

Raw files are written to a `data/` folder next to the scripts:

- `login_<users>user_<rep>.csv`, `alur_<users>user_<rep>.csv`: JMeter results for Experiment 1
- `ep_<endpoint>_<users>user_<rep>_n<rows>.csv`: JMeter results for Experiment 2
- `stats_<same name>.csv`: `docker stats` samples (`time,container,cpu,mem`) taken during the run

JMeter result columns are the standard CSV fields (`timeStamp, elapsed, label, responseCode, success, bytes, Latency, ...`).
Response bodies and request headers are not recorded.

## Results in `results/`

| File | Content |
|---|---|
| `ringkasan_login.csv` | Experiment 1, login-only: one row per users × repetition (requests, mean, P95, max, throughput, error %, peak CPU and RAM) |
| `ringkasan_endpoint_session1.csv` | Experiment 2 summary, earlier test session |
| `ringkasan_endpoint_session2.csv` | Experiment 2 summary, later test session (2 December 2026) |
| `bukti-query.txt` | `EXPLAIN ANALYZE` output at 50,000 rows |

Some conditions in the article were measured in different sessions and are marked † there; compare
trends only among cells from the same session. Column names follow the scripts: `pengguna` = users,
`ulangan` = repetition, `data_baris` = seeded rows, `error_persen` = error rate (%).

## Limitations

One laptop shared by JMeter and the services, one replica per service, mock-mode payment, synthetic data,
closed-loop load model, 60-second trials, and three repetitions per configuration. Results apply to the
tested configuration and should not be generalized to production environments.

## License

Scripts and test plans: MIT (see `LICENSE`). Results and data: CC BY 4.0.
