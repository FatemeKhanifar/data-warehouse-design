CREATE OR ALTER PROCEDURE etl.LoadSales @SourceBatch varchar(80) AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRAN;
        DECLARE @lock int;
        EXEC @lock = sys.sp_getapplock @Resource='retail.load.sales', @LockMode='Exclusive',
            @LockOwner='Transaction', @LockTimeout=10000;
        IF @lock < 0 THROW 51000, 'Could not acquire the sales load lock.', 1;
        DECLARE @batch bigint, @status varchar(12), @inserted int, @updated int;
        SELECT @batch=BatchId, @status=Status FROM etl.Batch WITH (UPDLOCK,HOLDLOCK)
        WHERE SourceBatch=@SourceBatch;
        IF @batch IS NULL THROW 51001, 'Unknown source batch.', 1;
        IF @status='Complete'
        BEGIN
            COMMIT;
            RETURN;
        END;

        SELECT * INTO #input FROM stage.Sales WITH (HOLDLOCK) WHERE BatchId=@batch;
        IF NOT EXISTS (SELECT 1 FROM #input)
            THROW 51002, 'The source batch is empty.', 1;
        IF EXISTS (
            SELECT 1 FROM #input WHERE Quantity <= 0 OR LineNumber <= 0 OR SourceVersion <= 0
            OR UnitCost < 0 OR UnitPrice < 0 OR Discount < 0 OR Discount > UnitPrice * Quantity
            OR '' IN (OrderNumber,CustomerCode,CustomerSegment,ProductCode,ProductName,Category,StoreCode,Region)
        ) THROW 51003, 'The source batch failed sales validation.', 1;
        IF EXISTS (SELECT 1 FROM #input GROUP BY CustomerCode, SourceVersion HAVING MIN(CustomerSegment)<>MAX(CustomerSegment))
        OR EXISTS (SELECT 1 FROM #input GROUP BY ProductCode, SourceVersion HAVING MIN(ProductName)<>MAX(ProductName) OR MIN(Category)<>MAX(Category))
        OR EXISTS (SELECT 1 FROM #input GROUP BY StoreCode, SourceVersion HAVING MIN(Region)<>MAX(Region))
            THROW 51004, 'Conflicting dimension attributes at the same source version.', 1;

        SELECT CustomerCode,CustomerSegment,SourceVersion INTO #customer
        FROM (SELECT *, ROW_NUMBER() OVER (PARTITION BY CustomerCode ORDER BY SourceVersion DESC,OrderNumber,LineNumber) AS rn FROM #input) s
        WHERE rn=1;
        SELECT ProductCode,ProductName,Category,SourceVersion INTO #product
        FROM (SELECT *, ROW_NUMBER() OVER (PARTITION BY ProductCode ORDER BY SourceVersion DESC,OrderNumber,LineNumber) AS rn FROM #input) s
        WHERE rn=1;
        SELECT StoreCode,Region,SourceVersion INTO #store
        FROM (SELECT *, ROW_NUMBER() OVER (PARTITION BY StoreCode ORDER BY SourceVersion DESC,OrderNumber,LineNumber) AS rn FROM #input) s
        WHERE rn=1;
        IF EXISTS (SELECT 1 FROM #customer s JOIN dw.Customer t ON t.CustomerCode=s.CustomerCode AND t.SourceVersion=s.SourceVersion WHERE t.Segment<>s.CustomerSegment)
        OR EXISTS (SELECT 1 FROM #product s JOIN dw.Product t ON t.ProductCode=s.ProductCode AND t.SourceVersion=s.SourceVersion WHERE t.ProductName<>s.ProductName OR t.Category<>s.Category)
        OR EXISTS (SELECT 1 FROM #store s JOIN dw.Store t ON t.StoreCode=s.StoreCode AND t.SourceVersion=s.SourceVersion WHERE t.Region<>s.Region)
            THROW 51005, 'A dimension version conflicts with the warehouse.', 1;

        UPDATE t SET Segment=s.CustomerSegment, SourceVersion=s.SourceVersion
        FROM dw.Customer t JOIN #customer s ON s.CustomerCode=t.CustomerCode WHERE s.SourceVersion>t.SourceVersion;
        INSERT dw.Customer (CustomerCode,Segment,SourceVersion)
        SELECT CustomerCode,CustomerSegment,SourceVersion FROM #customer s WHERE NOT EXISTS (SELECT 1 FROM dw.Customer t WHERE t.CustomerCode=s.CustomerCode);
        UPDATE t SET ProductName=s.ProductName,Category=s.Category,SourceVersion=s.SourceVersion
        FROM dw.Product t JOIN #product s ON s.ProductCode=t.ProductCode WHERE s.SourceVersion>t.SourceVersion;
        INSERT dw.Product (ProductCode,ProductName,Category,SourceVersion)
        SELECT ProductCode,ProductName,Category,SourceVersion FROM #product s WHERE NOT EXISTS (SELECT 1 FROM dw.Product t WHERE t.ProductCode=s.ProductCode);
        UPDATE t SET Region=s.Region,SourceVersion=s.SourceVersion
        FROM dw.Store t JOIN #store s ON s.StoreCode=t.StoreCode WHERE s.SourceVersion>t.SourceVersion;
        INSERT dw.Store (StoreCode,Region,SourceVersion)
        SELECT StoreCode,Region,SourceVersion FROM #store s WHERE NOT EXISTS (SELECT 1 FROM dw.Store t WHERE t.StoreCode=s.StoreCode);

        INSERT dw.Date (DateKey,MonthStart,CalendarYear)
        SELECT DISTINCT SaleDate,DATEFROMPARTS(YEAR(SaleDate),MONTH(SaleDate),1),YEAR(SaleDate)
        FROM #input s WHERE NOT EXISTS (SELECT 1 FROM dw.Date t WHERE t.DateKey=s.SaleDate);

        SELECT s.OrderNumber,s.LineNumber,s.SourceVersion,s.SaleDate,c.CustomerKey,p.ProductKey,k.StoreKey,
            s.Quantity,s.UnitPrice,s.UnitCost,s.Discount INTO #facts
        FROM #input s JOIN dw.Customer c ON c.CustomerCode=s.CustomerCode
        JOIN dw.Product p ON p.ProductCode=s.ProductCode JOIN dw.Store k ON k.StoreCode=s.StoreCode;

        IF EXISTS (
            SELECT 1 FROM #facts s JOIN dw.Sale t ON t.OrderNumber=s.OrderNumber AND t.LineNumber=s.LineNumber AND t.SourceVersion=s.SourceVersion
            WHERE EXISTS (
                SELECT s.SaleDate,s.CustomerKey,s.ProductKey,s.StoreKey,s.Quantity,s.UnitPrice,s.UnitCost,s.Discount
                EXCEPT SELECT t.DateKey,t.CustomerKey,t.ProductKey,t.StoreKey,t.Quantity,t.UnitPrice,t.UnitCost,t.Discount
            )
        ) THROW 51006, 'An order-line version conflicts with the warehouse.', 1;
        UPDATE t SET SourceVersion=s.SourceVersion,DateKey=s.SaleDate,CustomerKey=s.CustomerKey,ProductKey=s.ProductKey,
            StoreKey=s.StoreKey,Quantity=s.Quantity,UnitPrice=s.UnitPrice,UnitCost=s.UnitCost,Discount=s.Discount
        FROM dw.Sale t JOIN #facts s ON s.OrderNumber=t.OrderNumber AND s.LineNumber=t.LineNumber
        WHERE s.SourceVersion>t.SourceVersion;
        SET @updated=@@ROWCOUNT;
        INSERT dw.Sale (OrderNumber,LineNumber,SourceVersion,DateKey,CustomerKey,ProductKey,StoreKey,Quantity,UnitPrice,UnitCost,Discount)
        SELECT OrderNumber,LineNumber,SourceVersion,SaleDate,CustomerKey,ProductKey,StoreKey,Quantity,UnitPrice,UnitCost,Discount
        FROM #facts s WHERE NOT EXISTS (SELECT 1 FROM dw.Sale t WHERE t.OrderNumber=s.OrderNumber AND t.LineNumber=s.LineNumber);
        SET @inserted=@@ROWCOUNT;

        UPDATE etl.Batch SET Status='Complete',InsertedCount=@inserted,UpdatedCount=@updated,CompletedAt=SYSUTCDATETIME()
        WHERE BatchId=@batch;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
