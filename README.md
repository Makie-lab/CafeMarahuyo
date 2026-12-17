# Cafe Marahuyo – Inventory and Point-of-Sale Management System

ASP.NET Core (.NET 10) web app with a Microsoft SQL Server 2022 database, hosted locally on your own computer.
Every insert, update and delete runs through a stored procedure, and every list and report reads a view.
The database code is in `src/CafeMarahuyo.Shared/Database/`.

## Run it on a Mac

SQL Server has no macOS version, so it runs in Docker. The app itself runs directly on the Mac.

### 1. Install the tools (once)

| Tool | Where to get it | Notes |
|---|---|---|
| Docker Desktop | https://www.docker.com/products/docker-desktop/ | Pick the Apple Silicon or Intel download that matches your Mac. |
| .NET 10 SDK | https://dotnet.microsoft.com/download/dotnet/10.0 | Pick the macOS Arm64 installer for Apple Silicon, x64 for Intel. |
| VS Code + the **SQL Server (mssql)** extension | https://code.visualstudio.com/ | Optional. Use it to look at the tables and run SQL. |

**Apple Silicon (M1–M4) only:** SQL Server is an Intel program, so Docker runs it through Rosetta.

1. In Terminal, run `softwareupdate --install-rosetta --agree-to-license`.
2. In Docker Desktop, open **Settings > General** and turn on **Use Rosetta for x86_64/amd64 emulation on Apple Silicon**.
3. In **Settings > Resources**, give Docker at least **4 GB** of memory.

### 2. Start SQL Server

Open Terminal in the project folder (the one with `docker-compose.yml`) and run:

```bash
docker compose up -d --wait
```

The first time, Docker downloads the SQL Server image (about 1.5 GB). The command returns once SQL Server accepts logins.

### 3. Start the app

```bash
dotnet run --project src/CafeMarahuyo.Api
```

On the first start, the app creates the `CafeMarahuyo` database by itself: the 14 tables, the constraints, the 13 views,
the 25 stored procedures, and the sample data. It prints a lot of SQL while it does this, which is normal.

Open **http://localhost:8080** and log in:

| Username | Password | Role |
|---|---|---|
| admin | marahuyo2024 | admin |
| staff | staff2024 | staff |

Other devices on the same Wi-Fi can open `http://<your Mac's IP address>:8080`.
To use another port, start the app with `PORT=5050 dotnet run --project src/CafeMarahuyo.Api`.

### 4. Stop and start again

* Stop the app with **Ctrl+C**.
* Stop SQL Server with `docker compose stop`. Your data is kept.
* Next time, run `docker compose up -d --wait`, then `dotnet run --project src/CafeMarahuyo.Api`.
* To start over with a fresh database, run `docker compose down -v`. **This deletes all the data.**

## Look at the database in VS Code

In the SQL Server extension, add a connection:

| Setting | Value |
|---|---|
| Server | `localhost,1433` |
| Authentication | SQL Login |
| User name | `sa` |
| Password | `CafeMarahuyo@2026` |
| Database | `CafeMarahuyo` |
| Trust server certificate | Yes |

Then try:

```sql
SELECT * FROM vw_low_stock_items;
EXEC dbo.usp_stock_in @p_item_id = 1, @p_quantity = 5, @p_expiration_date = '2027-01-31',
                      @p_notes = 'Delivery', @p_user_id = 1;
```

## Where things are

| Path | What it is |
|---|---|
| `src/CafeMarahuyo.Shared/Database/01_constraints.sql` | DEFAULT, CHECK, UNIQUE and FOREIGN KEY rules |
| `src/CafeMarahuyo.Shared/Database/02_views.sql` | The 13 views (`vw_...`) |
| `src/CafeMarahuyo.Shared/Database/03_stored_procedures.sql` | The 25 stored procedures (`usp_...`) |
| `src/CafeMarahuyo.Shared/Database/99_drop_objects.sql` | Undo script for the migration |
| `src/CafeMarahuyo.Shared/Migrations/` | EF Core migrations that create the tables and run the SQL files |
| `src/CafeMarahuyo.Api/` | Web API (controllers) and the web pages (`wwwroot`) |
| `docs/` | LMR-DDR report and the rubric walkthrough |

## Settings

* **SQL Server edition:** `docker-compose.yml` uses the free **Express** Edition, which may also be used for real work
  in the cafe (up to 10 GB per database). The Developer Edition is free only for development and testing.
* **Database password:** `CafeMarahuyo@2026` is set in two places, `docker-compose.yml` (`MSSQL_SA_PASSWORD`) and
  `src/CafeMarahuyo.Api/appsettings.json` (`ConnectionStrings:DefaultConnection`). If you change it, change both,
  then run `docker compose down -v` and `docker compose up -d --wait`, because SQL Server keeps the first password it was given.
* **Admin registration** needs a secret key. Start the app with `AdminSecretKey=your-key dotnet run --project src/CafeMarahuyo.Api`.
* **E-Wallet through Xendit** needs a public webhook URL, so it cannot confirm payments on a local computer.
  Locally, use **Cash** or E-Wallet with a **manual reference number**.

## Troubleshooting

| Problem | Fix |
|---|---|
| `docker compose up` stops with "container is unhealthy" or the container keeps restarting | Check that Rosetta is on (Apple Silicon) and Docker has at least 4 GB of memory, then run `docker compose logs sqlserver`. |
| "port is already allocated" for 1433 | Another SQL Server is running. Stop it, or change the left side of `127.0.0.1:1433:1433` and the port in the connection string. |
| The app says "Login failed for user 'sa'" | The passwords in `docker-compose.yml` and `appsettings.json` do not match, or the volume was created with an older password (see Settings). |
| The app cannot connect right after starting Docker | SQL Server needs about 30 seconds to start. Wait for `docker compose up -d --wait` to finish, then start the app again. |
