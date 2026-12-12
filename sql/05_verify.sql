SET NOCOUNT ON;
IF (SELECT COUNT(*) FROM dw.Sale)<>4801 THROW 51100,'Incorrect fact grain or incremental row count.',1;
IF NOT EXISTS (SELECT 1 FROM etl.Batch WHERE SourceBatch='synthetic-delta' AND InsertedCount=1 AND UpdatedCount=25)
    THROW 51101,'Incorrect delta audit.',1;
EXEC etl.LoadSales 'synthetic-delta';
IF (SELECT COUNT(*) FROM dw.Sale)<>4801 OR NOT EXISTS (
    SELECT 1 FROM etl.Batch WHERE SourceBatch='synthetic-delta' AND InsertedCount=1 AND UpdatedCount=25
) THROW 51102,'Replay was not idempotent.',1;

DECLARE @batch bigint;
INSERT etl.Batch (SourceBatch) VALUES ('synthetic-stale');
SET @batch=SCOPE_IDENTITY();
INSERT stage.Sales
SELECT @batch,OrderNumber,LineNumber,SourceVersion,SaleDate,CustomerCode,CustomerSegment,ProductCode,ProductName,Category,StoreCode,Region,Quantity,UnitPrice,UnitCost,Discount
FROM stage.Sales WHERE OrderNumber='R00001' AND LineNumber=1 AND SourceVersion=1;
EXEC etl.LoadSales 'synthetic-stale';
IF NOT EXISTS (SELECT 1 FROM etl.Batch WHERE BatchId=@batch AND UpdatedCount=0 AND InsertedCount=0)
    THROW 51103,'Stale version updated a fact.',1;

INSERT etl.Batch (SourceBatch) VALUES ('synthetic-invalid');
SET @batch=SCOPE_IDENTITY();
INSERT stage.Sales VALUES (@batch,'BAD',1,3,'20260102','BAD','Bad','BAD','Bad','Bad','BAD','Bad',0,10,5,0);
BEGIN TRY
    EXEC etl.LoadSales 'synthetic-invalid';
    THROW 51104,'Invalid input unexpectedly loaded.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>51003 THROW;
END CATCH;
IF EXISTS(SELECT 1 FROM dw.Customer WHERE CustomerCode='BAD') OR EXISTS(SELECT 1 FROM dw.Sale WHERE OrderNumber='BAD')
OR NOT EXISTS(SELECT 1 FROM etl.Batch WHERE BatchId=@batch AND Status='Ready')
    THROW 51105,'Invalid load left warehouse changes.',1;

DECLARE @latest TABLE (Quantity smallint,NetSales decimal(18,2),GrossProfit decimal(18,2));
INSERT @latest
SELECT Quantity, Quantity*UnitPrice-Discount, Quantity*(UnitPrice-UnitCost)-Discount
FROM (SELECT s.*,ROW_NUMBER() OVER (PARTITION BY OrderNumber,LineNumber ORDER BY s.SourceVersion DESC,s.BatchId DESC) AS rn
      FROM stage.Sales s JOIN etl.Batch b ON b.BatchId=s.BatchId AND b.Status='Complete') ranked
WHERE rn=1;
IF EXISTS (
    SELECT COUNT(*),SUM(Quantity),SUM(NetSales),SUM(GrossProfit) FROM @latest
    EXCEPT SELECT COUNT(*),SUM(Quantity),SUM(NetSales),SUM(GrossProfit) FROM dw.vSales
) THROW 51106,'Warehouse totals did not reconcile to latest source records.',1;
IF EXISTS (
    SELECT SUM(NetSales),SUM(GrossProfit),SUM(Quantity) FROM dw.vSales
    EXCEPT SELECT SUM(NetSales),SUM(GrossProfit),SUM(Units) FROM dw.vMonthlySales
) THROW 51107,'Monthly reporting did not reconcile to fact totals.',1;
SELECT COUNT(*) AS OrderLines, COUNT(DISTINCT OrderNumber) AS Orders,
       SUM(Quantity) AS Units, SUM(NetSales) AS NetSales, SUM(GrossProfit) AS GrossProfit
FROM dw.vSales;
GO
