# HydroMax Shop — ST0525 DBS CA1

Node.js/Express and PostgreSQL application for product reviews, threaded comments and administrator sales-order analytics.

## Prerequisites

- PostgreSQL 18 (the version used for development and testing), with a running local server.
- Node.js and npm (a version supported by the dependencies in `ecommerce/package.json`).
- PostgreSQL command-line utilities (`pg_restore`, `psql`, `createdb`) or pgAdmin.

## Setup

1. Extract the submitted source ZIP and database ZIP separately.
2. Create an empty PostgreSQL database named `dbs_ca1`. Restore the submitted full database backup, `dbs_ca1.sql`, into it. Following the school backup guide, the file uses PostgreSQL Custom archive format despite its `.sql` extension. In pgAdmin, right-click the new empty database, select Restore, choose Custom or tar, select the backup file, and switch on Owner and Privileges under Do not save. Alternatively, run the following commands from a terminal with PostgreSQL utilities on PATH, replacing the path to the backup as needed:

   ```sh
   createdb -U postgres -T template0 dbs_ca1
   pg_restore -U postgres --dbname=dbs_ca1 --no-owner --no-privileges --exit-on-error --single-transaction "path/to/dbs_ca1.sql"
   ```

   If using an existing database, restore into a **new, empty** database instead and change `DB_NAME` accordingly. The full backup already contains the base tables, seed data, added tables, indexes and routines; do not execute the implementation SQL scripts again on the restored database.

3. Open the `ecommerce` directory in a terminal and install dependencies:

   ```sh
   npm ci
   ```

4. In the same directory, copy `.env.example` to `.env`. Set the configuration to match your local PostgreSQL server:

   ```dotenv
   PORT=3000
   DB_HOST=localhost
   DB_PORT=5432
   DB_USER=postgres
   DB_PASSWORD=<your local PostgreSQL password>
   DB_NAME=dbs_ca1
   JWT_SECRET=<a new random local secret>
   JWT_EXPIRES_IN=24h
   ```

   Replace the placeholders with actual local values. Never commit `.env`.

5. Start the application:

   ```sh
   npm start
   ```

   Alternatively, use `npm run dev` for development with automatic restarts. Open <http://localhost:3000/> and sign in.

## Demo accounts

These are disposable accounts from the supplied academic seed dataset, not PostgreSQL login credentials.

| Username | Password | Role |
| --- | --- | --- |
| `admin` | `Password1!` | Administrator |
| `johnsmith` | `Password1!` | Member |
| `janetaylor` | `Password1!` | Member |

## Evaluation walkthrough

1. Sign in as `johnsmith`. Open HydroMax Classic 500ml (product ID 1), create a review and check My Reviews. Update its rating and text. Try writing a review for HydroMax Insulated 750ml (product ID 2) to demonstrate that review eligibility requires a qualifying completed purchase.
2. Sign in as `janetaylor` and open the Classic 500ml product. Add a comment to John's review. Sign in as John and reply to that comment. Sign back in as Jane and delete her parent comment; its content is masked and John's reply is preserved. Delete John's remaining reply as John to see the empty tombstone pruned, or delete John's review to see its associated discussion removed.
3. Sign in as `admin` and open Sales Order Summary. Try the following combined filters: 1 Jan–31 Mar 2025 (inclusive), Completed, Insulated Bottle, Male, age 25–34, group by Product, sort Quantity descending. The original seed dataset returns four product groups, four distinct orders, four distinct members, five matching items, quantity eight, estimated selected and completed value S$279.20, and average selected value per order S$69.80. Switch to Individual items to see the five matching items; the overall measures remain unchanged. CSV export is available. The values use current product prices, not historical transaction prices.
4. As a normal member, navigate to `/admin/dashboard/salesOrderSummary/`; the application denies access to the analytics data.

## SQL implementation and testing

| Path | Purpose |
| --- | --- |
| `ecommerce/db/01_schema.sql` | Review/comment schema, constraints and indexes |
| `ecommerce/db/02_reviews.sql` | Review procedures and retrieval function |
| `ecommerce/db/03_comments.sql` | Comment procedures and recursive retrieval function |
| `ecommerce/db/04_analytics.sql` | Administrator sales-order summary function |
| `ecommerce/db/tests/01_schema.sql` | Schema integrity tests |
| `ecommerce/db/tests/02_reviews.sql` | Review routine tests |
| `ecommerce/db/tests/03_comments.sql` | Comment routine tests |
| `ecommerce/db/tests/04_analytics.sql` | Analytics routine tests |
| `functions_&_stored_procedures.sql` | Readable schema-only export from the final database, including all eight application routines (assignment appendix) |

The test scripts expect a clean, restored copy of the original seed dataset with the implemented schema and routines, without demonstration reviews or comments. Run them in a disposable database, not the submission database. From the repository root:

```sh
psql -X -U postgres -d dbs_ca1_test -v ON_ERROR_STOP=1 -f ecommerce/db/tests/01_schema.sql
psql -X -U postgres -d dbs_ca1_test -v ON_ERROR_STOP=1 -f ecommerce/db/tests/02_reviews.sql
psql -X -U postgres -d dbs_ca1_test -v ON_ERROR_STOP=1 -f ecommerce/db/tests/03_comments.sql
psql -X -U postgres -d dbs_ca1_test -v ON_ERROR_STOP=1 -f ecommerce/db/tests/04_analytics.sql
```

The suites finish with PASS notices and roll back their test data; sequence allocations can still advance. The four suites contain 12, 24, 25 and 45 named checks respectively.

## Optional privilege hardening

The default submission uses SECURITY INVOKER routines and the local PostgreSQL credentials configured above. The optional `ecommerce/db/optional/privileges.sql` is a separately tested least-privilege pilot, not required for evaluation. To experiment with it, first restore the completed database as `dbs_ca1_privilege` in a dedicated PostgreSQL cluster where neither `dbs_ca1_app` nor `dbs_ca1_routine_owner` exists; roles are cluster-wide. Run the script as postgres with `psql -v ON_ERROR_STOP=1`. Set the application role's password interactively using `\password dbs_ca1_app`, then update `.env` to use that role and database. Preserve owners and ACLs if backing up the hardened instance. Do not run the script against the default submission database.
