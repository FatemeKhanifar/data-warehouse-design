SET NOCOUNT ON;
DECLARE @batch bigint;
INSERT etl.Batch (SourceBatch) VALUES ('synthetic-initial');
SET @batch=SCOPE_IDENTITY();
WITH n AS (
    SELECT TOP (4800) ROW_NUMBER() OVER (ORDER BY a.object_id,b.object_id)-1 AS i
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT stage.Sales
SELECT @batch,CONCAT('R',FORMAT(i/2+1,'00000')),1+i%2,1,
    DATEADD(day,i%730,CONVERT(date,'20240101')),
    CONCAT('C',i%48),CHOOSE(1+i%3,'Consumer','Member','Business'),
    CONCAT('P',i%12),CONCAT('Retail item ',i%12),CHOOSE(1+i%4,'Home','Sport','Office','Kitchen'),
    CONCAT('S',i%5),CHOOSE(1+i%5,'North','South','West','Central','East'),
    1+i%5,20+i%81,8+i%12,i%5
FROM n;
EXEC etl.LoadSales 'synthetic-initial';

INSERT etl.Batch (SourceBatch) VALUES ('synthetic-delta');
SET @batch=SCOPE_IDENTITY();
INSERT stage.Sales
SELECT TOP (25) @batch,OrderNumber,LineNumber,2,SaleDate,CustomerCode,CustomerSegment,ProductCode,
       ProductName,Category,StoreCode,Region,Quantity+1,UnitPrice,UnitCost,Discount
FROM stage.Sales WHERE BatchId=(SELECT BatchId FROM etl.Batch WHERE SourceBatch='synthetic-initial')
ORDER BY OrderNumber,LineNumber;
INSERT stage.Sales VALUES
(@batch,'R02401',1,2,'20260101','C0','Consumer','P0','Retail item 0','Home','S0','North',2,45,11,3);
EXEC etl.LoadSales 'synthetic-delta';
GO
