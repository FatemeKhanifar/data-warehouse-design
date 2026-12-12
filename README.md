# Retail Data Warehouse Design

A SQL Server star schema for retail performance. The source grain is one row per order line. The fictional fixture consists of 4,800 original lines, 25 updated lines, and one new line. It spans January 2024 through January 2026 and contains no customer names or external source material.

## Model and incremental ETL

`stage.Sales` preserves incoming versions per batch. `etl.LoadSales` validates values and version conflicts, resolves surrogate dimension keys, then inserts or updates facts within one transaction. Business keys are unique and the application lock serializes loaders. A completed batch can be replayed safely. Older source versions are ignored and equal versions with changed values are rejected.

The order-line fact references date, customer, product and store dimensions. Customer segment, product details and store region are Type 1 attributes, so corrections can restate historical breakdowns. Order line amount is quantity × unit price − discount. Gross profit subtracts unit cost × quantity. Gross margin divides total gross profit by total net sales.

The unique business-key index supports fact lookups during incremental loads. The date/store index includes additive report values for date and store queries. `dw.vMonthlySales` uses LAG for month-over-month change and returns a blank change across gaps. The separate [query example](sql/06_query_example.sql) enables SQL Server I/O and timing statistics for a bounded date range. Execution plans depend on data size and selectivity.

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

SQL Server 2025 Express was available. A SQL Server Agent service entry was present and stopped. Express does not support Agent, so the reproducible run uses SQLCMD. No SSIS, standalone SSAS or SSRS service was found. The Power BI Desktop local tabular engine is separate from standalone SSAS, and the Report Server edition of Desktop is separate from a running report server.

## Development history

This is a new portfolio implementation begun on 12 December 2026 with AI assistance. It uses a deterministic synthetic fixture and carries no imported revision history from the earlier project.

[Persian interview guide](docs/INTERVIEW_GUIDE_FA.md)

## Power BI report

Open [RetailWarehouse.pbip](powerbi/RetailWarehouse.pbip) in standard Power BI Desktop and refresh. The model embeds an extract of the verified synthetic order-line fact view for portable review. The report includes orders, net sales, gross profit and gross margin cards, monthly trends and category and region slicers. Repeat the SQL build to generate a fresh fixture independently.

A temporary Power BI tabular model refreshed and ran [verify.dax](powerbi/verify.dax). All measures matched SQL Server: 2,401 orders, 14,427 units, 853,277.00 net sales, 658,523.00 gross profit and 77.1758% gross margin. The visual definitions passed Microsoft schema validation. Standard Desktop canvas rendering remains pending.
