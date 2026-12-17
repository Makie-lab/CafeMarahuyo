# Cafe Marahuyo Inventory System — System Design

This document covers sections 7–11 of the final documentation: system requirements, data flow diagrams, use case diagram, entity-relationship diagram and user interface design. Everything here matches the code on the `inventory-system` branch. Sections 1–6, 12 and 13 (title and group members, background, problem statement, objectives, scope, stakeholders, conclusion, references) still need the group's own write-up.

The diagrams are written in Mermaid, so GitHub draws them when you open this file. Each diagram is also a separate file in [`docs/diagrams/`](diagrams/): `context-diagram.mmd`, `level-0-dfd.mmd`, `use-case-diagram.mmd` and `erd.mmd`. The PNG with the same name is the figure used in the Word and PDF documentation, exported from that file with Mermaid 12.4.1, the version the [Mermaid Live Editor](https://mermaid.live) runs.

Under each diagram, **Open in Mermaid Live Editor** opens its code at mermaid.live, where you can edit it and save a PNG or SVG (Actions → PNG or SVG). You can also go to mermaid.live and load a `.mmd` file with Actions → Open MMD file. The theme, layout and font settings are in the front matter at the top of each diagram (between the `---` lines), so mermaid.live draws the same picture as the figure. The use case diagram uses `usecase-beta`, which needs Mermaid 12 or later.

---

## 7. System requirements

### 7.1 Functional requirements

| ID | Requirement |
|---|---|
| FR-01 | Users sign in with a username and password. Five failed attempts lock the account for 15 minutes. |
| FR-02 | The system supports three roles: administrator, inventory manager and staff, each with different permissions. |
| FR-03 | Inventory managers can add, edit, archive and restore items (SKU, name, category, main supplier, unit, unit cost, reorder level). |
| FR-04 | Inventory managers can maintain categories and suppliers. Records in use cannot be deleted. |
| FR-05 | Any signed-in user can record a stock in. Each stock in creates a batch with its own quantity, unit cost, supplier, reference number and expiration date. |
| FR-06 | Any signed-in user can record a stock out with a reason (used, sold, spoiled, expired, damaged, returned to supplier, count correction). Stock is taken from the batch that expires first. |
| FR-07 | Stock out is refused when the quantity is larger than the stock on hand. |
| FR-08 | Every stock change is logged with the date, user, quantity before and after, value and notes. |
| FR-09 | The dashboard shows inventory value, usage, deliveries and waste for the last 7 days compared with the 7 days before, a stock-flow chart with period comparison, stock health, value by category and the most used items. |
| FR-10 | The system lists items at or below their reorder level with days of stock left and a suggested order quantity, and batches that expire within 7 days. |
| FR-11 | Users can search, filter, sort and page through items and stock movements. |
| FR-12 | Users can export the inventory and the filtered movement log as CSV files. |
| FR-13 | Administrators can create users, change roles, disable accounts and reset passwords. Users can change their own password. |

### 7.2 Non-functional requirements

| Area | Requirement and how it is met |
|---|---|
| Security | Passwords stored as bcrypt hashes; CSRF tokens on every change; session cookies are HttpOnly and SameSite; sessions expire after 120 idle minutes; the web app's database login can only execute stored procedures. |
| Data integrity | Stock procedures run in transactions with row locks (`UPDLOCK, HOLDLOCK`), so simultaneous stock outs cannot push stock below zero. Check constraints keep quantities non-negative, allow only the reasons that belong to each movement type, and make the quantity after a movement equal the quantity before plus or minus the quantity moved. |
| Auditability | Items are archived, never deleted, so the movement history is always complete. |
| Usability | Works on desktop, tablet and phone; pre-filled forms (last cost, supplier, suggested quantity); stock before/after preview; plain-language error messages from the database. |
| Performance | Lists are paged in SQL (`OFFSET … FETCH`); dashboard figures are computed by stored procedures in one round trip each; indexes on movement date and item. |
| Maintainability | All business rules live in stored procedures; setup scripts are idempotent and re-applied on each start. |
| Portability | Runs in Docker on macOS (Apple silicon and Intel), Windows and Linux. No internet connection is needed after the first build (fonts, icons and charts are bundled). |

### 7.3 Hardware and software

| | Requirement |
|---|---|
| Computer | Mac with Apple silicon or Intel, 8 GB RAM or more, 10 GB free disk space |
| Operating system | A current macOS version supported by Docker Desktop |
| Container platform | Docker Desktop 4.x with at least 4 GB memory; on Apple silicon, Rosetta emulation turned on |
| Database | Microsoft SQL Server 2022 Developer edition (container image `mcr.microsoft.com/mssql/server:2022-latest`) |
| Web server | PHP 8.4 with Apache, Microsoft ODBC Driver 18 for SQL Server, `pdo_sqlsrv` 5.13.3 |
| Front end | HTML5, CSS3 and JavaScript without a framework; Chart.js 4.6 for charts |
| Client devices | Any current browser (Chrome, Safari, Edge, Firefox) on a computer, tablet or phone on the same network |

---

## 8. Data flow diagrams

### 8.1 Context diagram

```mermaid
---
config:
  theme: neutral
  look: classic
  layout: elk
  fontFamily: Arial, Helvetica, sans-serif
  flowchart:
    wrappingWidth: 200
---
flowchart LR
    %% Figure 8.1 - Context diagram of the Cafe Marahuyo Inventory System
    %% The circle is the whole system (process 0). The rectangles are the people and
    %% organisations outside the system. Each arrow is a data flow.
    accTitle: Context diagram of the Cafe Marahuyo Inventory System
    staff["Staff"]
    supplier["Supplier"]
    sys(("0<br/>Cafe Marahuyo<br/>Inventory System"))
    manager["Inventory manager"]
    admin["Administrator"]

    staff -- "sign-in details,<br/>stock-in and<br/>stock-out entries" --> sys
    sys -- "stock levels,<br/>item details, alerts" --> staff
    supplier -- "delivery receipt:<br/>items, quantity, cost, expiry" --> sys
    sys -- "dashboard, reorder and<br/>expiry alerts, CSV reports" --> manager
    manager -- "item, category and<br/>supplier details,<br/>stock entries" --> sys
    sys -- "user list, sign-in<br/>status, audit trail" --> admin
    admin -- "user accounts, roles,<br/>password resets" --> sys
```

Source: [`diagrams/context-diagram.mmd`](diagrams/context-diagram.mmd) · [Open in Mermaid Live Editor](https://mermaid.live/edit#pako:eNqlVMFq3DAQ_ZXBEEjA3m57KqYEQmhoob00oYXWOUzksT1EllxJ3o0J-feOZK-zIZQeepI1evPmzRtZj5myNWUlZEVRVEZZ03BbVgYgdNRTCYbG4FDHiLb2vgSl0XtWKYCTHUMJpO_jtrEmXGHPeirhwjHqHD6R3lFghTl4NL7w5LhJWG33qkMXUi2AvcNhYNP-4Dp0JbzbbiuTFK1A-PJthp6cwBW3oyN4v3kLBVxKWXoIUDO2DnuwTdQOl9gQfEWH3ThZ-Gx2ZIJ1E1xPPlC_Ut0IVLFTmoB9Stx3VjY-weB0cFaR97A92ySsIxXQtJo8oEiICQPZQTLQ1CurdS0a9hjYGg9ikud6Bs-8G_iIqhMGZ_exLkKNAZMrm5kElbrhoGUC_9GfD9g0v6rsOq5VdrtEx2HQTC4eLJ_PZ5M_Pa2y7Yc79-b8RYkUeVUmOzubE3s02CbOZ8wSW8mx7tkI4iKu7OVeCSydHsmFooAq89yagg3UFJC1z1N1H6y6j1Gx-igg9oJUdEy-yiT9PHaxtrPwRSRo2tGBjON4D_SAmlxY05NdL7yaWWrSvCPpTG4B8RDKlUkofo9oAocpB2V9yIEeBnbTXxXV6Ls7i67Ohc26Wmoc2pozF005XF5_F8hgnwUejD12fmaNWkQABmrjBFajDm289vOf1o3y04Lm2NIylSUZwxidG2sOILNkvVCkMR9N_IhGbrUdTWzKyU-2yBjkQdmLA9Kkp_BCSJZD1pPrkev4Rj1G1ipLT1MlgSo7PE9ZZZ4i2Nmx7eSkQe1J9gOan9b2EglupKc_O_KpOA)

### 8.2 Level 0 DFD

Inputs come in at the top and outputs leave at the bottom. Staff and Inventory manager appear twice to keep the lines from crossing.

```mermaid
---
config:
  theme: neutral
  look: classic
  layout: elk
  fontFamily: Arial, Helvetica, sans-serif
  flowchart:
    wrappingWidth: 200
---
flowchart TB
    %% Figure 8.2 - Level 0 data flow diagram of the Cafe Marahuyo Inventory System
    %% External entities are rectangles, processes are circles and
    %% data stores are cylinders. Staff and Inventory manager appear twice
    %% so that the arrows do not loop back up.
    accTitle: Level 0 data flow diagram of the Cafe Marahuyo Inventory System
    admin["Administrator"]
    manager["Inventory manager"]
    staff["Staff"]
    supplier["Supplier"]

    p1(("1.0<br/>Sign in and<br/>manage users"))
    p2(("2.0<br/>Maintain items,<br/>categories,<br/>suppliers"))
    p4(("4.0<br/>Record<br/>stock out"))
    p3(("3.0<br/>Record<br/>stock in"))

    d1[("D1 Users")]
    d2[("D2 Categories")]
    d3[("D3 Suppliers")]
    d4[("D4 Items")]
    d5[("D5 Stock batches")]
    d6[("D6 Stock movements")]

    p5(("5.0<br/>Monitor dashboard<br/>and alerts"))
    p6(("6.0<br/>Generate<br/>reports"))

    manager2["Inventory manager"]
    staff2["Staff"]

    admin -- "sign-in details,<br/>user accounts, roles,<br/>password resets" --> p1
    manager -- "sign-in details" --> p1
    staff -- "sign-in details" --> p1
    manager -- "item, category and<br/>supplier details" --> p2
    staff -- "quantity and reason" --> p4
    staff -- "stock-in entry" --> p3
    supplier -- "delivery receipt" --> p3

    p1 <-- "account and lockout status" --> d1
    p2 -- "categories" --> d2
    p2 -- "suppliers" --> d3
    p2 -- "item details" --> d4
    p4 -- "new quantity on hand" --> d4
    p4 <-- "batches, first expired<br/>first out" --> d5
    p4 -- "stock-out record" --> d6
    p3 -- "new quantity on hand" --> d4
    p3 -- "new batch" --> d5
    p3 -- "stock-in record" --> d6

    d4 -- "stock and reorder levels" --> p5
    d5 -- "expiry dates" --> p5
    d6 -- "usage, deliveries, waste" --> p5
    d4 -- "inventory snapshot" --> p6
    d6 -- "movement history" --> p6

    p5 -- "KPIs, charts,<br/>reorder and expiry alerts" --> manager2
    p5 -- "reorder and expiry alerts" --> staff2
    p6 -- "CSV reports" --> manager2
```

Source: [`diagrams/level-0-dfd.mmd`](diagrams/level-0-dfd.mmd) · [Open in Mermaid Live Editor](https://mermaid.live/edit#pako:eNqtVm2L20YQ_iuDIJCAfb2TXygmBNK0aY82UOokhUb9MCeNreXWu-ruyo4J-e-dfVMluyX50A_HWTvPzD4z88xIn4paN1RsoJjP55WqtdqJ_aZSAK6lA21AUe8MSn8itX7cQC3RWlGHAzzr3m2A5KN_3GnlXuNByPMGXhqBcgY_kTySEzXOwKKyc0tG7AJW6lPdonHhLoCTwa4Tav-7aFy7gfL2tlKB0QCEt99F6JMn8Frse0Pw7U0Jc_iFjiThFhp0GOJCI3Bv8AB657OAV7gjeIMG2_6s4V4dSTltzrA9W0eHIegPHx0ZhRLYLJwgC8h3GKodqr0kO4PO6JqsTZZamFr636oZYgQOlqNnzFkK1ZCxN7B1uNt58IjBARXuyQDnTmjAnURNQyyrmT26kAIao08WGg1KO9-IDh6wfoS-u4l4rOu3wklu2P9SDmwOQn2oipf-v7CsAIZUxZ_Rmmiz_SqVAWN9uowIaf9z2nedFMF1m34GW7R2d0-fVsXdze3zB_PNi63YKxDKlyw8xxugZw3Zqnj2LPmU3qdMPm9QKMd_IDgVOwtnNTraa8MNjc-ZwzjI0gdZpiC_Ua1NvJNbyVVmkY-wC49d_BdWqAiN4ObuA4O_v4N3iXWqQ1OG85KbkcmNjItgXMB2xDTblsG2hHuf4Oh8Fc5XLDPP4gFd3U5iroN9newHfeTpVi4hUmYrn9kql1IrwZ1lHdn2QWNK0usXJRk3rt7a-62T34-kiOVC4cFQpwfsRDzll9VTTuQzEibM51AVlvUx54eGuOMyNderww-D7jm5GRgtc9s7Xlsn7hVPtCVPiaO8YMlNWP1r5Ato4PY1wElML8gZJC2eB1FnMV6GKK_u-qtHv5eCK-eAVqsMXl4T8132zLi-5pxxi-kQRmhDUhyJKfGmI9G5EThPJTwPyFTWQEByfB4Lf6frM-vmLs9kDF2PxB0B5RQwGsVoX0ztvmgXlWmWeWQjRNEJhtJoBa1fx1fQmECaihnshLEO6GMnDMU-xJMw6NF3Nb0mFtRnbMLEZ9g6L4WvZzOCBkKXNy4uWnh1Yd4EI1wSBeO4rdK_AQYlrfKCiPCQ9Nm_HegKso6Q3rJsZ5CE4fcmnJDfDZfwREAMU2wVdrbVg4TW07h56UAr_CvyPILlBRSBP_96z3eGt34a3pyaTzNlkLdQiJGXyjTOl7zilslLLPq82r6HYWtdxC5mUBzIHFA0_ovpk_esivChVPGB72n8WCoq9dmDje73LVt2KC1XtOhQ_aH1gU-c6enz37T4_Cw)

| Process | Stored procedures |
|---|---|
| 1.0 Authenticate and manage users | `usp_User_GetForLogin`, `usp_User_RecordLogin`, `usp_User_GetById`, `usp_User_GetPasswordHash`, `usp_User_List`, `usp_User_Create`, `usp_User_Update`, `usp_User_SetPassword` |
| 2.0 Maintain items, categories, suppliers | `usp_Item_Create`, `usp_Item_Update`, `usp_Item_SetArchived`, `usp_Item_List`, `usp_Item_Get`, `usp_Item_Options`, `usp_Category_*`, `usp_Supplier_*`, `usp_Lookup_Options` |
| 3.0 Record stock in (staff and inventory managers) | `usp_Stock_In` |
| 4.0 Record stock out (staff and inventory managers) | `usp_Stock_Out` |
| 5.0 Monitor dashboard and alerts | `usp_Dashboard_Summary`, `usp_Dashboard_Trend`, `usp_Dashboard_Breakdown`, `usp_Dashboard_Attention`, `usp_Movement_List` |
| 6.0 Generate reports | `usp_Report_Inventory`, `usp_Report_Movements` |

---

## 9. Use case diagram

The actors (stick figures) are on the left. A line from an actor to a use case means that actor can perform it. The arrows with a hollow triangle are generalizations: an inventory manager can do everything staff can do, and an administrator can do everything an inventory manager can do. The dashed «include» arrows point to steps that always run as part of recording stock in or stock out.

```mermaid
---
config:
  theme: neutral
  look: classic
  layout: elk
  fontFamily: Arial, Helvetica, sans-serif
  themeCSS: >-
    .edgeLabel, .relationship-label { font-size: 14px; }
    .system-boundary-title { font-size: 18px; }
  themeVariables:
    actorBkg: "#ffffff"
    actorBorder: "#333333"
  usecase:
    wrappingWidth: 220
    actorFontSize: 18
    usecaseFontSize: 18
    actorFontFamily: Arial, Helvetica, sans-serif
    usecaseFontFamily: Arial, Helvetica, sans-serif
---
usecase-beta
%% Figure 9.1 - Use case diagram of the Cafe Marahuyo Inventory System
%% A line joins an actor to a use case it can perform.
%% A hollow triangle is generalization: the inventory manager can do
%% everything staff can do, and the administrator can do everything the
%% inventory manager can do.
%% A dashed «include» arrow points to a step that always runs as part of
%% the use case.
accTitle: Use case diagram of the Cafe Marahuyo Inventory System
direction LR
actor Staff
actor Manager("Inventory manager")
actor Admin("Administrator")
systemBoundary system["Cafe Marahuyo Inventory System"]
  SignIn("Sign in / sign out")
  ChangePassword("Change own password")
  ViewDashboard("View dashboard and alerts")
  SearchInventory("Search and filter inventory")
  ViewItem("View item details, batches and history")
  ViewMovements("View stock movement log")
  ExportCsv("Export CSV reports")
  StockIn("Record stock in")
  StockOut("Record stock out")
  UpdateStock("Update stock on hand and audit log")
  PickBatches("Pick batches, first expired first out")
  ManageItems("Add, edit and archive items")
  ManageCategories("Manage categories")
  ManageSuppliers("Manage suppliers")
  ManageUsers("Manage user accounts")
  ResetPasswords("Reset user passwords")
end
Staff -- SignIn
Staff -- ChangePassword
Staff -- ViewDashboard
Staff -- SearchInventory
Staff -- ViewItem
Staff -- ViewMovements
Staff -- ExportCsv
Staff -- StockIn
Staff -- StockOut
Manager -- ManageItems
Manager -- ManageCategories
Manager -- ManageSuppliers
Admin -- ManageUsers
Admin -- ResetPasswords
Manager --|> Staff
Admin --|> Manager
StockIn ..> : include UpdateStock
StockOut ..> : include UpdateStock
StockOut ..> : include PickBatches
```

Source: [`diagrams/use-case-diagram.mmd`](diagrams/use-case-diagram.mmd) · [Open in Mermaid Live Editor](https://mermaid.live/edit#pako:eNqdVm1v2zYQ_isHDQU2wPLWbh9aDQiQeAtmoMGKuM2ATftwFk8SZ4oUSMqOm-UX7SfsW3_ZjtRLZK_DihoIIt499-j43ENCD0lhBCUZJGma5rowupRVlmsAX1NDGWjqvEUVIsqYXQaFQudkEQN4NJ3PgNQuLEuj_TU2Uh0zuLQS1QJ-IrUnLwtcgEPtUkdWlhP7arPJ4CINa4AliYpe45a4bGlJoZdGu1q2qQpBeIj8qZPvuavn37X338PjUOmOzlOTbk2nBdpj6qVXdFbwciqIr75DbnCryGU9Bxbe2KtdlUGefFHGX57MU8YKsjH7bfz12c5RgY4GkoPFtpW6-kUKX2fw4sU3M4ZrbmYz9NKHh-J_Jyb8p6p5wvVpRXHcQ1W6JY-5fvYMrmXVWYJXy-eQwjtHENIgJFYWGzBlEA9WWBLcoMW6OxpY6z1p7vcImziGyHMJSmqCP4zUDlD3OwJvAEOnPav0_F9DS7Y0tlkOdbVRyhzAc_O64ilKBxVpYgvK99ESWexBTm9tUGNFNnIJE1loT_boa54EOI9lOeQW3ImI1SgaqaVjY4e2-uy8ijGR6L_eMjYr0NUk4MNfUheqE_Thb0Bruf2WN-5dv2EWpWVG9IDqgEcHtguiOGjRetY0coWuRmWYHYvibTBx9tlDENJSEfSC17eBL2x0E8QYFzf9jr7Mk_X5LvPkqxF1GZRizOVcsZjvD93VcOagX_6WJ__TWPJ7MOxGVnodeMMDywxfgwtPfJ1EcoBVzfOnN3zXHPjoMbIPgDmwZYboAL2TdPiBJ7E1GJFhHUcTA3HoqMh6N-A3hLaop85CFzESkaVUnuc8TX72jjX3P9JLfgbBx0Yqt4At-qImFwlqVum07sbs-cZhP4zFDCh20AxhvlerAf3jfWusX7k9I_tnWG3uwFJ4nNoP1VG8WypYhYFO6nn-586fA560fdcK9BRxDOpXI0hDHQULf52Q8-7eyGJ31e-Uy8Jq3PiCZbPOA923bDsxrJ5e2Hst6Oeil8QCKHDHt7Dyck9RUXeCX3FblbEyvq4P8VEYYyfQTde2SpKdId0YOgHycZqD-MhZvpwKdvGk7y058qPxXFSRAz10dF6PJS1yHQ8VpOng6Vng1MKzxIlh5wynxjyrWMdzfRKanDWLTx6aE_eWOY-wSXI93AMhOBvTR-JP4_hIchpAruNV8ZSJis-ip_LOqf68GG-oEcyRIR1aj3uA5fICMhgu3LmVBwhv6jMwM2_nOllA0pBtUIrwZfQQXJEn8bshT8I3wPhRxN8AjwFsTVfVnClROeJ1i_pXYxqOeNvR4z-4CUct)

---

## 10. Entity-relationship diagram

```mermaid
---
config:
  theme: neutral
  look: classic
  layout: elk
  fontFamily: Arial, Helvetica, sans-serif
---
erDiagram
    %% Figure 10.1 - Entity-relationship diagram (crow's foot notation)
    accTitle: Entity-relationship diagram of the Cafe Marahuyo Inventory System
    direction LR
    Users ||--o{ StockMovements : "records"
    Users |o--o{ Items : "creates / last updates"
    Categories ||--o{ Items : "groups"
    Suppliers |o--o{ Items : "main supplier of"
    Suppliers |o--o{ StockBatches : "delivers"
    Items ||--o{ StockBatches : "is stocked in"
    Items ||--o{ StockMovements : "moves in"
    StockBatches |o--o{ StockMovements : "is linked to"
    StockMovements ||--o{ StockMovementBatches : "consumes"
    StockBatches ||--o{ StockMovementBatches : "is consumed by"

    Users {
        int UserId PK
        nvarchar Username UK
        nvarchar FullName
        varchar Role "admin, manager, staff"
        varchar PasswordHash "bcrypt"
        bit IsActive
        int FailedLoginCount
        datetime2 LockoutUntil
        datetime2 LastLoginAt
        datetime2 CreatedAt
    }
    Categories {
        int CategoryId PK
        nvarchar Name UK
        nvarchar Description
        char Color "hex colour for charts"
        datetime2 CreatedAt
    }
    Suppliers {
        int SupplierId PK
        nvarchar Name UK
        nvarchar ContactPerson
        nvarchar Phone
        nvarchar Email
        nvarchar Address
        bit IsActive
        datetime2 CreatedAt
    }
    Items {
        int ItemId PK
        varchar Sku UK
        nvarchar Name UK
        int CategoryId FK
        int SupplierId FK "nullable"
        nvarchar Unit
        decimal UnitCost "latest cost"
        int ReorderLevel
        int QuantityOnHand "sum of batch remaining"
        nvarchar Description
        bit IsArchived
        datetime2 CreatedAt
        int CreatedBy FK
        datetime2 UpdatedAt
        int UpdatedBy FK
    }
    StockBatches {
        int BatchId PK
        int ItemId FK
        int SupplierId FK "nullable"
        nvarchar ReferenceNo
        int QuantityReceived
        int QuantityRemaining
        decimal UnitCost
        date ExpirationDate "nullable"
        datetime2 ReceivedAt
    }
    StockMovements {
        bigint MovementId PK
        int ItemId FK
        int BatchId FK "nullable"
        varchar MovementType "IN or OUT"
        nvarchar Reason
        int Quantity
        decimal UnitCost
        decimal TotalCost
        int QuantityBefore
        int QuantityAfter
        nvarchar ReferenceNo
        nvarchar Notes
        datetime2 MovementDate
        int UserId FK
        datetime2 CreatedAt
    }
    StockMovementBatches {
        bigint MovementId PK, FK
        int BatchId PK, FK
        int Quantity
        decimal UnitCost
    }
```

Source: [`diagrams/erd.mmd`](diagrams/erd.mmd) · [Open in Mermaid Live Editor](https://mermaid.live/edit#pako:eNqlVk1v2zgQ_SsDAcW2gL3b9uib48SIkTTNOvGl8IWmRhIRihRIyq2Q5r_vULIsyaHWXqxunDefbzgjvkZcxxjNIJpOp1vFtUpEOtsqAJdhjjNQWDrDpJdIrV9mwCWzVvBawCpduhmgfPHHRCu3ZLmQ1QzmRjA5gVuUe3SCswlYpuzUohHJVtWx0FwLlhqWe1uADx9gKdLSIHz5_OcXmMKNcsJVU4OSOaGVzUQBcWMBH7nRP_-wFFI7UNrVGp8aR4zzZ-Ek5f5vHnTiK4QFSxC-McOystKwUntUTpsKnirr8JBZLAxy7wDu141kQ3VY-P17OtWv8OQ0f_mm90SXchZmsI1IX5vYbqOBuq7VV-S30eIGmUMLfxGR1kFZxP7YGi3okGoj8Bios0yNLouj5lNZFFIEQ-RMKLAHnGoeNamLuGKOZ9hYxijFnhRai8Znv-S-trBgvQxjEGrcZMhSTifb0x947ec1NKNYUigfyumBaacWitlPl665LfOO62HkM8YU_2Afw67yLvpdfm0O_hPK1cJVDI93nVjtmeEZMzWmWI6wCaHLUsoHQjuoRdZaIuXB4lyoCeRMsRQNDZhjybHBff1HGtifdB9vmc3IbsdNVbi-4k44WNk53fE9DtNfMiExvtepUAtdKteh_q46keNXuCeeaA1saNhkEKfLXXuYB80X9RTELfj27vafMHpAqjFWH0YZvUbLjSj8JHdojSy01IaoyfAX9Vbq0tBmMTXmbJ-pc2l3c3WSdQv896wXtFUZd4_ktJ_3EX_MtMKA_IZmXwbk8zg2aO257p-rtBnukyq98KTCNuzTSxmu713lJ01e3o0yubyjnimaE7aT2G9TN2JK9C8dcpEzWUsXmlbuNpJ-5Tpquh1MhA-0RpoZNPe4RzlE_i5Z_Wf5rm6ZiskLLQP_Q9n5LQEG_dYVKg1mFLyEhxaQBvUgvqAJR54a8VU1oKkz29T_lHdmB3HP7C2wCE-aW4tPuttr-v_q0xoTNKg4Pugw1WvkOORmiLaUj_Z6yA7c_CqEqV8F1_4YTq_jsQ1_Ou7D385rv6OpT7DFLqetZXmUs5ay1vVzVfj8Vw9AG-v75nmEXzbYHn3yLuLsgDzTU0sOob6rK6S1iWFsnjg0l7a-2w7aP4kCHWnL9-0L_nLDAzGytkP_-jPdnIy2LoRdSjYlFE0gytHQjY79u7xOYxvVz_Ft5B8g7ZOcGv3mlekxmGaEJExapHPB1A-tc5I4U-LbPxKUwMk)

The view `vw_ItemStock` adds computed values per item: stock value (remaining batches × their unit cost), next expiry date, quantity expiring within 7 days, expired quantity and stock status (`ok`, `low`, `out`). Six more views join and total the tables for the lists, the dashboard and the reports: `vw_UserAccounts` (accounts without the password hash), `vw_CategorySummary`, `vw_SupplierSummary`, `vw_BatchStock` (batches with stock left), `vw_MovementDetails` (movements with item, category and user) and `vw_DailyItemMovement` (totals per item per day). The stored procedures read these views; the app's database login cannot read them directly.

---

## 11. User interface design

The look of the interface is a vintage café, inspired by the [Regency Café](https://dribbble.com/shots/27605106-Regency-Caf-Vintage-Restaurant-Caf-Website-UI-UX-Design) website concept on Dribbble. The dashboard and table layout follows the [ERP – Inventory Management SaaS](https://www.behance.net/gallery/227592989/ERP-Inventory-Management-SaaS-for-ecommerce-business) case study on Behance, adapted for a café stock room. No images or assets from either project are used.

- a masthead with the date, the Cafe Marahuyo logo in the centre, a search box and the avatar menu (Change password, Sign out) at the top right
- a navigation bar under the masthead, with a badge showing how many items need reordering; on a phone it becomes a dark bar at the bottom of the screen
- warm cream paper, beige and butter panels, dark espresso buttons and a rust accent
- uppercase Montserrat headings and Inter body text
- a dark band at the top of the dashboard and a dark footer with the café name in large letters
- a KPI strip at the top of each page, with the change against the previous period
- segmented controls for status tabs and period switches, with live counts
- status pills with a coloured dot (in stock, low stock, out of stock, expiring)
- tables with sortable headers, row action menus and numbered pagination with a page-size selector
- dialogs that show the effect before saving (stock before and after)

| Screen | Screenshot |
|---|---|
| Sign in | ![Sign in](screenshots/01-sign-in.png) |
| Dashboard | ![Dashboard](screenshots/02-dashboard.png) |
| Inventory list | ![Inventory](screenshots/03-inventory.png) |
| Item details | ![Item details](screenshots/04-item-detail.png) |
| Stock in dialog | ![Stock in](screenshots/05-stock-in-dialog.png) |
| Stock out dialog | ![Stock out](screenshots/06-stock-out-dialog.png) |
| Stock movements | ![Stock movements](screenshots/07-stock-movements.png) |
| Suppliers | ![Suppliers](screenshots/08-suppliers.png) |
| Categories | ![Categories](screenshots/09-categories.png) |
| User accounts | ![User accounts](screenshots/10-user-accounts.png) |
| Phone: dashboard | ![Mobile dashboard](screenshots/11-mobile-dashboard.png) |
| Phone: inventory | ![Mobile inventory](screenshots/12-mobile-inventory.png) |
