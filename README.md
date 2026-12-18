# Cafe Marahuyo — Inventory Management System

A web-based inventory system for Cafe Marahuyo. It tracks ingredients and supplies, records every delivery and usage, warns before stock runs out or expires, and shows the stock room on one dashboard.

Built with **PHP 8.4, HTML, CSS and JavaScript** on **Microsoft SQL Server 2022**. All database reads and writes go through **stored procedures**. The whole system runs on your own computer with **Docker Desktop** on a Mac or a Windows PC.

> **Branch note.** The `inventory-system` branch contains only the inventory system. The original .NET API and the POS terminal are still on `main` and are not used here.

![Dashboard](docs/screenshots/02-dashboard.png)

## Features

| Area | What you can do |
|---|---|
| Dashboard | Inventory value, 7-day usage, deliveries and waste with change vs the previous week; stock-flow chart with period comparison; stock health; reorder and expiry alerts with one-click **Restock** / **Write off**; value by category; most used items; recent activity |
| Inventory | Status tabs (all, in stock, low, out, expiring, archived) with counts; search by name or SKU; filter by category and supplier; sort by any column; stock in / stock out from each row; archive and restore |
| Item page | Stock on hand, value, average daily use, days of stock left, suggested order quantity, 30-day in/out chart, batches with expiry dates, full history |
| Stock in | Records a delivery as a new batch with its own cost, supplier, reference number and expiration date; shows the stock before and after saving |
| Stock out | Reasons: used, sold, spoiled, expired, damaged, returned to supplier, count correction. Stock is taken from the batch that expires first (FEFO) |
| Stock movements | Complete audit log with date presets, type, reason, category and text filters; totals for the filtered range; CSV export |
| Suppliers, categories | Contact details, last delivery, purchases in the last 30 days, item counts, share of inventory value |
| User accounts | Three roles (administrator, inventory manager, staff), enable/disable accounts, reset passwords |

Works on desktop, tablet and phone. The pages are listed in the navigation bar under the café logo, and the search box and the avatar menu (**Change password**, **Sign out**) are at the top right. On a phone the navigation moves to a bar at the bottom of the screen, and tables turn into cards on narrow screens.

## Requirements (Mac)

On Windows, see [Run on Windows](#run-on-windows) instead.

- A Mac with Apple silicon (M1–M4) or Intel, 8 GB RAM or more
- [Docker Desktop](https://www.docker.com/products/docker-desktop/) 4.x
- **Apple silicon only:** SQL Server is published for Intel/AMD processors, so Docker runs it through Rosetta. In Docker Desktop open **Settings → General** and turn on **Use Rosetta for x86_64/amd64 emulation on Apple Silicon**.
- In **Settings → Resources**, give Docker at least **4 GB** of memory (SQL Server needs about 2 GB).

## Quick start (Mac)

```bash
git clone https://github.com/Makie-lab/CafeMarahuyo.git
cd CafeMarahuyo
git checkout inventory-system

cp .env.example .env        # then open .env and change both passwords
docker compose up -d --build
```

The first start downloads the images and builds the PHP container, which takes a few minutes. Then open **http://localhost:8080**.

Default accounts (change these passwords after the first sign-in, from the avatar menu → **Change password**):

| Username | Password | Role |
|---|---|---|
| `admin` | `Admin@2026` | Administrator |
| `manager` | `Manager@2026` | Inventory manager |
| `staff` | `Staff@2026` | Staff |

Demo data (23 café items, 5 suppliers and 70 days of stock movements) loads on the first start so the charts are not empty. Set `SEED_DEMO_DATA=false` in `.env` before the first start to begin with an empty inventory.

Other devices on the same Wi-Fi (for example a tablet in the stock room) can open `http://<your-computer's-IP>:8080`.

## Run on Windows

The project includes two double-click files for Windows: **`start-windows.bat`** and **`stop-windows.bat`**.

**Requirements:** Windows 10 or 11 (64-bit, Intel or AMD processor), 8 GB RAM or more, and [Docker Desktop](https://www.docker.com/products/docker-desktop/). Keep **Use WSL 2** selected when you install it, restart Windows if the installer asks, then open Docker Desktop once and accept the terms.

1. Download the project ZIP: https://github.com/Makie-lab/CafeMarahuyo/archive/refs/heads/inventory-system.zip
2. Right-click the ZIP → **Extract All**, and extract it to a normal folder such as `C:\CafeMarahuyo`. Avoid OneDrive folders (Desktop and Documents are often synced to OneDrive), because Docker can't always read files there.
3. Open the folder **`CafeMarahuyo-inventory-system`** inside the extracted folder and double-click **`start-windows.bat`**. If Windows warns about the file, choose **More info → Run anyway** (or **Run**).
4. A black window opens. It starts Docker Desktop if needed, creates the settings file `.env`, and starts the system. The first start takes 5 to 15 minutes. Then your browser opens **http://localhost:8080** by itself.
5. Sign in with `admin` / `Admin@2026` and change the password from the avatar menu.

To stop the system, double-click **`stop-windows.bat`**. Your data is kept. Next time, double-click `start-windows.bat` again; later starts take less than a minute.

If you prefer a terminal, the same commands as on the Mac work in PowerShell: `copy .env.example .env`, then `docker compose up -d --build`.

## Everyday commands

| Task | Command |
|---|---|
| Start | `docker compose up -d` |
| Stop (keeps all data) | `docker compose stop` |
| See logs | `docker compose logs -f app` or `docker compose logs db-init` |
| Status | `docker compose ps` |
| Reset a forgotten password | `docker compose exec app php bin/reset-password.php admin` |
| Back up the database | see below |
| Delete everything and start over | `docker compose down -v` — **this permanently deletes the database** |

Back up the database to `backup.bak` in the project folder:

```bash
docker compose exec db bash -c "/opt/mssql-tools18/bin/sqlcmd -C -S localhost -U sa -P \"\$MSSQL_SA_PASSWORD\" -Q \"BACKUP DATABASE CafeMarahuyoInventory TO DISK = '/var/opt/mssql/backup.bak' WITH INIT\""
docker compose cp db:/var/opt/mssql/backup.bak ./backup.bak
```

To look at the tables directly, connect a SQL client such as VS Code with the MSSQL extension or DBeaver to `localhost,14333` with user `sa` and the password from `.env`. (Port 14333 is used instead of the usual 1433 so it doesn't clash with another SQL Server on your Mac; change it with `DB_HOST_PORT` in `.env`.)

## How it is built

```
app/
  public/            web root served by Apache (pages, api/, assets/)
    api/             JSON endpoints called by the page scripts
    assets/          app.css, page scripts, Chart.js, Inter and Montserrat fonts, café logo, icon sprite
  src/               PHP classes: Database, Auth, Csrf, Validator, Api, View …
  templates/         page layout, pages and dialogs
  bin/               command-line tools (password reset)
database/
  01_schema.sql      tables, constraints, indexes
  02_procedures.sql  7 views, 2 functions and the 30 stored procedures
  03_security.sql    application login with EXECUTE permission only
  04_seed_users.sql  default accounts
  05_seed_demo.sql   demo data, created by calling the stored procedures
docker/              PHP image, Apache and PHP settings, database setup script
docs/                full project documentation, diagrams and screenshots
mermaid-diagrams/    one page with all four diagrams and their Mermaid Live Editor links
```

Request flow: the browser loads a PHP page (server-side session and role check), then the page's JavaScript calls `app/public/api/*.php`. Each endpoint validates the input, checks the role and CSRF token, and runs one stored procedure through `App\Database::call()`.

### Database

| Table | Holds |
|---|---|
| `Users` | accounts, role, bcrypt password hash, lockout state |
| `Categories` | item groups and their chart colour |
| `Suppliers` | supplier contact details, active flag |
| `Items` | SKU, name, unit, latest unit cost, reorder level, quantity on hand |
| `StockBatches` | one row per delivery: quantity received and remaining, unit cost, expiration date |
| `StockMovements` | audit log of every stock in and stock out, with quantity before and after |
| `StockMovementBatches` | which batches each stock out consumed |

Stored procedures (all in `database/02_procedures.sql`):

| Group | Procedures |
|---|---|
| Sign-in and users | `usp_User_GetForLogin`, `usp_User_RecordLogin`, `usp_User_GetById`, `usp_User_GetPasswordHash`, `usp_User_List`, `usp_User_Create`, `usp_User_Update`, `usp_User_SetPassword` |
| Items | `usp_Item_List`, `usp_Item_Options`, `usp_Item_Get`, `usp_Item_Create`, `usp_Item_Update`, `usp_Item_SetArchived` |
| Stock | `usp_Stock_In`, `usp_Stock_Out`, `usp_Movement_List` |
| Categories and suppliers | `usp_Lookup_Options`, `usp_Category_List`, `usp_Category_Save`, `usp_Category_Delete`, `usp_Supplier_List`, `usp_Supplier_Save`, `usp_Supplier_Delete` |
| Dashboard and reports | `usp_Dashboard_Summary`, `usp_Dashboard_Trend`, `usp_Dashboard_Breakdown`, `usp_Dashboard_Attention`, `usp_Report_Inventory`, `usp_Report_Movements` |

Views (also in `database/02_procedures.sql`). The app login cannot read them directly; the stored procedures read them:

| View | One row per | Read by |
|---|---|---|
| `vw_ItemStock` | item, with stock value, next expiry and stock status | item list and details, dashboard, CSV inventory, `vw_CategorySummary` |
| `vw_UserAccounts` | user account, without the password hash, with the lockout state | sign-in, current user, User accounts page |
| `vw_CategorySummary` | category, with item count, stock value and items to reorder | Categories page, dashboard chart |
| `vw_SupplierSummary` | supplier, with item count, last delivery and 30-day purchases | Suppliers page |
| `vw_BatchStock` | batch that still has stock, with days to expiry | item page, expiry alerts |
| `vw_MovementDetails` | stock movement, with item, category and user | movement log, CSV export, item history |
| `vw_DailyItemMovement` | item per day: in, out, used, purchased and wasted | dashboard totals and trend, item chart |

Business rules enforced in the database:

- Quantity changes only through `usp_Stock_In` and `usp_Stock_Out`, inside a transaction with row locks, so two people recording at the same time cannot oversell stock.
- `Items.QuantityOnHand` always equals the remaining quantity of its batches.
- Stock out takes from the batch that expires first, and records which batches were used.
- Items are archived instead of deleted; an item must be at zero stock before it can be archived. Categories and suppliers in use cannot be deleted.
- At least one active administrator must remain, and users cannot change their own role.
- CHECK constraints repeat the main rules, so the data stays correct even if it is changed outside the app. For example, each movement type has its own list of reasons, and the quantity after a movement must equal the quantity before plus or minus the quantity moved.

The setup scripts are safe to run again. `docker compose up` re-applies them on every start, which also updates stored procedures after you edit `02_procedures.sql`.

### Roles

| Permission | Staff | Inventory manager | Administrator |
|---|:-:|:-:|:-:|
| View dashboard, inventory, movements, suppliers, categories | ✓ | ✓ | ✓ |
| Record stock in / stock out, export CSV | ✓ | ✓ | ✓ |
| Add, edit and archive items; manage categories and suppliers | | ✓ | ✓ |
| Manage user accounts | | | ✓ |

Permissions are checked on the server for every page and API call; hiding buttons in the browser is only for convenience.

### Security measures

- The PHP app signs in to SQL Server as `cafe_app`, which may only execute stored procedures. It cannot read or change tables directly.
- Passwords are stored as bcrypt hashes. Five wrong passwords lock the account for 15 minutes.
- Sessions use HttpOnly, SameSite cookies, a new session ID at sign-in, and expire after 120 idle minutes.
- Every change request needs a CSRF token. Pages send a Content-Security-Policy and other protective headers.
- All output is escaped; CSV exports neutralise spreadsheet formulas.
- Secrets live in `.env`, which is not committed. SQL Server's port is only reachable from the Mac itself.

## Project documentation

The complete write-up for the final submission is in `docs/`. Each document is a Word file (`.docx`) with the same document as a PDF next to it.

For the DBA rubric (constraints, relationships, functionality, stored procedures and views, explanation of the procedures, documentation):

- **`LMR-DDR-Cafe-Marahuyo-Inventory-System`** — the Logical Model Report and Detailed Design Report in the PUPQC template format: system description, requirements, ERD, system composition, screenshots of every form, restore, report and logout forms, relational database figures, the data dictionary of all 7 tables, all 61 constraints, the 7 views and 2 functions, the 30 stored procedures, input forms and screens. Fill in the group member names and logos on both cover pages.
- **`Cafe-Marahuyo-Inventory-System-Walkthrough`** — a study guide that follows the rubric row by row: what was checked and changed, constraint demos, the table relationships, a demo script, the CRUD check of every table, how PHP connects to SQL Server and runs a procedure, every stored procedure explained one by one with the code of the main ones, and the test results. Every SQL example in it was run against the real database.
- **`Cafe-Marahuyo-Inventory-Stored-Procedures-and-Views-Reference`** — a table of every stored procedure, view and function with what it does and every file and line where it appears: where it is defined, what it uses, the PHP line that runs it, the page script line that sends the request, and the procedures that read each view. The line numbers link to the code on GitHub (commit `0b9668c`).
- **`Cafe-Marahuyo-Inventory-SP-and-CRUD-Reviewer`** — a 31-page reviewer for the defense: the basic terms, one click followed from the screen down to a stored procedure, the CRUD of every table (button, page script line, PHP line and procedure), a card for each of the 30 procedures (what it does, steps, input, result, errors and where it is), the three stock procedures with their code, 32 practice questions with answers, a self-check quiz and a one-page summary. Its SQL examples were run against the real database.
- **`Cafe-Marahuyo-Inventory-Dashboard-and-Report-Procedures-Line-by-Line`** — every line of the six dashboard and CSV report procedures (`usp_Dashboard_Summary`, `usp_Dashboard_Trend`, `usp_Dashboard_Breakdown`, `usp_Dashboard_Attention`, `usp_Report_Inventory`, `usp_Report_Movements`) with what it does, how PHP runs each one (`api/dashboard.php`, `api/export.php`, `src/Filters.php`, `src/Database.php`, also line by line), where every result column appears on the dashboard or in the CSV file, the real JSON and CSV that PHP sends back, and questions the panel may ask. 40 landscape pages.

The project document and the files it was made from:

- **`Cafe-Marahuyo-Inventory-System-Documentation.docx`** — the full document covering all 13 required sections (project title, background, problem statement, objectives, scope, stakeholders, system requirements, data flow diagrams, use case diagram, ERD with data dictionary, UI design, conclusion, references) plus appendices on how to run the system, the stored procedures and the Mermaid code of every diagram. Open it in Microsoft Word or Google Docs and fill in the parts highlighted in yellow (group members, course, instructor, school and date). It was written before the six newer views were added, so it describes only `vw_ItemStock`; the LMR-DDR lists all seven.
- **`Cafe-Marahuyo-Inventory-System-Documentation.pdf`** — the same document as a PDF for quick viewing.
- `system-design.md` — the technical sections (7–11) in Markdown, with the diagrams drawn by GitHub and an **Open in Mermaid Live Editor** link under each one.
- `diagrams/` — the context diagram, Level 0 DFD, use case diagram and ERD. Each diagram has a Mermaid file (`.mmd`) and the PNG figure exported from it for the Word and PDF files.
- `screenshots/` — screenshots of every page of the running system.

### Editing a diagram

The diagrams are Mermaid code, made with the [Mermaid Live Editor](https://mermaid.live) (Mermaid 12.4.1). All four are on one page, each with its link, a preview and the code: [`mermaid-diagrams/`](mermaid-diagrams/).

1. Open [`mermaid-diagrams/`](mermaid-diagrams/) (or `docs/system-design.md`) on GitHub and click **Open in Mermaid Live Editor** next to the diagram. Or go to https://mermaid.live and choose **Actions → Open MMD file** to load the `.mmd` file.
2. Edit the code. The picture updates as you type.
3. Save the new code in the `.mmd` file and in the matching blocks in `docs/system-design.md` and `mermaid-diagrams/README.md`. The **Open in Mermaid Live Editor** links still open the old version; in mermaid.live, **Share → Copy** gives a link to the new one.
4. To update a figure, choose **Actions → PNG** in the editor and replace the PNG in `docs/diagrams/`. To put it in the Word file, right-click the figure → **Change Picture**.

The settings between the `---` lines at the top of each file (theme, layout, fonts) make mermaid.live draw the same picture as the figures in the documentation. The use case diagram uses `usecase-beta`, which needs Mermaid 12 or later.

## Troubleshooting

| Problem | Fix |
|---|---|
| `db` keeps restarting on an Apple silicon Mac | Turn on Rosetta (see Requirements), give Docker 4 GB+ memory, then `docker compose up -d`. Keep the `2022-latest` image: some SQL Server 2025 builds have crashed under Rosetta on recent macOS versions. |
| `db` stops right after starting | `MSSQL_SA_PASSWORD` is too weak. Use 8+ characters with upper and lower case, a number and a symbol. Check `docker compose logs db`. |
| The page says the database is not reachable | Wait until `docker compose ps` shows `db` as healthy and `db-init` as exited (0), then reload. `docker compose logs db-init` shows setup errors. |
| `Bind for 127.0.0.1:14333 failed: port is already allocated` (or the same for 8080) | Another program, often another SQL Server container, already uses that port. Set `DB_HOST_PORT` (or `APP_PORT`) in `.env` to a free port and run `docker compose up -d` (on Windows, run `start-windows.bat` again). To see what holds a port: `lsof -i :14333` on a Mac, `netstat -ano | findstr :14333` on Windows. |
| Windows: `start-windows.bat` says Docker Desktop did not start | Open Docker Desktop from the Start menu and wait until it shows **Engine running**. If it asks to install or update WSL, do that and restart Windows. |
| Windows: Docker Desktop says virtualization is not enabled, or WSL 2 cannot start | Turn on virtualization (Intel VT-x, or AMD-V / SVM) in the computer's BIOS or UEFI settings, then restart Windows. Task Manager → Performance → CPU shows **Virtualization: Enabled** when it is on. |
| Changed `APP_DB_PASSWORD` in `.env` | Run `docker compose up -d`; the setup job updates the login password. |

## Credits

- Look and feel (cream and espresso colours, uppercase headings, pill buttons, the masthead with a centred logo and the dark footer) inspired by [Regency Café – Vintage Restaurant & Café Website UI/UX Design](https://dribbble.com/shots/27605106-Regency-Caf-Vintage-Restaurant-Caf-Website-UI-UX-Design) (Ahaan Software, Dribbble). The dashboard and table layout (key figures, status tabs, row menus) follows [ERP – Inventory Management SaaS for ecommerce business](https://www.behance.net/gallery/227592989/ERP-Inventory-Management-SaaS-for-ecommerce-business) (Taras Voloshyn and Che IT Group, Behance). No images or assets from either project are included.
- Logo: the Cafe Marahuyo logo, the same artwork as `src/CafeMarahuyo.Api/wwwroot/assets/logo.png` on the `main` branch.
- Fonts (bundled, SIL OFL 1.1): [Montserrat](https://github.com/JulietaUla/Montserrat) for headings and numbers, [Inter](https://rsms.me/inter/) for text.
- Bundled libraries: [Chart.js](https://www.chartjs.org/) (MIT), [Lucide](https://lucide.dev/) icons (ISC). See `app/public/assets/vendor/THIRD-PARTY-LICENSES.md`.
