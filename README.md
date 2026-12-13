# Retail Data Warehouse Design

A SQL Server star schema for retail performance. The source grain is one row per order line. The fictional fixture consists of 4,800 original lines, 25 updated lines, and one new line. It spans January 2024 through January 2026 and contains no customer names or external source material.

## Model and incremental ETL

`stage.Sales` preserves incoming versions per batch. `etl.LoadSales` validates values and version conflicts, resolves surrogate dimension keys, then inserts or updates facts within one transaction. Business keys are unique and the application lock serializes loaders. A completed batch can be replayed safely. Older source versions are ignored and equal versions with changed values are rejected.

The order-line fact references date, customer, product and store dimensions. Customer segment, product details and store region are Type 1 attributes, so corrections can restate historical breakdowns. Order line amount is quantity × unit price − discount. Gross profit subtracts unit cost × quantity. Gross margin divides total gross profit by total net sales.

The unique business-key index supports fact lookups during incremental loads. The date/store index includes additive report values for date and store queries. `dw.vMonthlySales` uses LAG for month-over-month change and returns a blank change across gaps. The [query example](sql/06_query_example.sql) enables SQL Server I/O and timing statistics for a bounded date range. On the 4,801-line fixture, it returned five store rows with six logical reads on `dw.Sale` and 10 ms elapsed in one measured execution. Plans and timings vary with data size, selectivity and cache state.

## Run and verify

Use a fresh SQL Server database for a full rebuild. Run these files in order with Windows authentication and quoted identifiers enabled.

~~~powershell
sqlcmd -S '.\SQLEXPRESS' -E -C -b -I -Q 'CREATE DATABASE PortfolioRetailDemo;'
Get-ChildItem sql/0[1-5]*.sql | Sort-Object Name | ForEach-Object {
    sqlcmd -S '.\SQLEXPRESS' -d PortfolioRetailDemo -E -C -b -I -i $_.FullName
    if ($LASTEXITCODE -ne 0) { throw "Failed: $($_.Name)" }
}
~~~

SQL Server 2025 verified 4,801 order lines, 2,401 orders, 14,427 units, 853,277.00 net sales, and 658,523.00 gross profit. The SQL assertions check the incremental audit, replay, stale versions, invalid-batch rollback, and source-to-fact and fact-to-monthly reconciliation.

## Microsoft BI components

SQL Server 2025 Express and the SQL Server Import and Export Wizard executable were present. No SSIS service, SSIS package execution environment, standalone SSAS service or SSRS service was verified. The SQL Server Agent service entry was stopped, and Express does not support Agent scheduling. The reproducible workflow uses SQLCMD for staging, loading and validation. The Power BI report uses the Desktop tabular engine.

## Development history

This is a new portfolio implementation begun on 12 December 2026 with AI assistance. It uses a deterministic synthetic fixture and carries no imported revision history from the earlier project.

[Persian interview guide](docs/INTERVIEW_GUIDE_FA.md)

## Power BI report

Open [RetailWarehouse.pbip](powerbi/RetailWarehouse.pbip) in standard Power BI Desktop and refresh. The model embeds an extract of the verified synthetic order-line fact view for portable review. The report includes orders, net sales, gross profit and gross margin cards, monthly trends and category and region slicers. Repeat the SQL build to generate a fresh fixture independently.

Standard Power BI Desktop refreshed the native report and ran [verify.dax](powerbi/verify.dax). The results matched SQL Server for 2,401 orders, 14,427 units, 853,277.00 net sales, 658,523.00 gross profit and 77.1758% gross margin. The four KPI cards displayed the corresponding rounded values, and the canvas rendered the monthly trend and regional chart. The visual definitions passed Microsoft schema validation.

View the [Retail performance screenshot](docs/screenshots/retail-performance.png) captured in Desktop. January 2026 contains the single incremental test order line and is a partial fixture month.
