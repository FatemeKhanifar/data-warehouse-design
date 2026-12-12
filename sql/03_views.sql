CREATE OR ALTER VIEW dw.vSales AS
SELECT f.OrderNumber,f.LineNumber,f.DateKey AS SaleDate,d.MonthStart,k.Region,p.Category,p.ProductName,c.Segment,
       f.Quantity,f.NetSales,f.GrossProfit
FROM dw.Sale f JOIN dw.Date d ON d.DateKey=f.DateKey
JOIN dw.Customer c ON c.CustomerKey=f.CustomerKey JOIN dw.Product p ON p.ProductKey=f.ProductKey
JOIN dw.Store k ON k.StoreKey=f.StoreKey;
GO
CREATE OR ALTER VIEW dw.vMonthlySales AS
WITH monthly AS (
    SELECT MonthStart,Region,SUM(NetSales) AS NetSales,SUM(GrossProfit) AS GrossProfit,SUM(CONVERT(bigint,Quantity)) AS Units
    FROM dw.vSales GROUP BY MonthStart,Region
), series AS (
    SELECT *,LAG(MonthStart) OVER (PARTITION BY Region ORDER BY MonthStart) AS PreviousMonth,
           LAG(NetSales) OVER (PARTITION BY Region ORDER BY MonthStart) AS PreviousNetSales
    FROM monthly
)
SELECT MonthStart,Region,NetSales,GrossProfit,Units,
       CASE WHEN PreviousMonth=DATEADD(month,-1,MonthStart)
            THEN CONVERT(decimal(18,6),(NetSales-PreviousNetSales)/NULLIF(PreviousNetSales,0)) END AS MonthOverMonth
FROM series;
GO
