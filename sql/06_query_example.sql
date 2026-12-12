SET STATISTICS IO, TIME ON;
DECLARE @Start date='20240101', @EndExclusive date='20240401';
SELECT StoreKey,SUM(NetSales) AS NetSales,SUM(GrossProfit) AS GrossProfit,SUM(CONVERT(bigint,Quantity)) AS Units
FROM dw.Sale
WHERE DateKey>=@Start AND DateKey<@EndExclusive
GROUP BY StoreKey;
SET STATISTICS IO, TIME OFF;
