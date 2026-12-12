SET XACT_ABORT ON;
IF SCHEMA_ID('stage') IS NULL EXEC('CREATE SCHEMA stage');
IF SCHEMA_ID('dw') IS NULL EXEC('CREATE SCHEMA dw');
IF SCHEMA_ID('etl') IS NULL EXEC('CREATE SCHEMA etl');
GO
CREATE TABLE etl.Batch (
    BatchId bigint IDENTITY CONSTRAINT PK_Batch PRIMARY KEY,
    SourceBatch varchar(80) NOT NULL CONSTRAINT UQ_Batch_Source UNIQUE,
    Status varchar(12) NOT NULL DEFAULT 'Ready' CHECK (Status IN ('Ready','Complete')),
    InsertedCount int NULL,
    UpdatedCount int NULL,
    CompletedAt datetime2(0) NULL
);
CREATE TABLE stage.Sales (
    BatchId bigint NOT NULL REFERENCES etl.Batch(BatchId),
    OrderNumber varchar(30) NOT NULL,
    LineNumber smallint NOT NULL,
    SourceVersion bigint NOT NULL,
    SaleDate date NOT NULL,
    CustomerCode varchar(12) NOT NULL,
    CustomerSegment varchar(40) NOT NULL,
    ProductCode varchar(12) NOT NULL,
    ProductName varchar(80) NOT NULL,
    Category varchar(40) NOT NULL,
    StoreCode varchar(12) NOT NULL,
    Region varchar(40) NOT NULL,
    Quantity smallint NOT NULL,
    UnitPrice decimal(12,2) NOT NULL,
    UnitCost decimal(12,2) NOT NULL,
    Discount decimal(12,2) NOT NULL,
    CONSTRAINT PK_Stage_Sales PRIMARY KEY (BatchId,OrderNumber,LineNumber)
);
CREATE TABLE dw.Date (
    DateKey date CONSTRAINT PK_Date PRIMARY KEY,
    MonthStart date NOT NULL,
    CalendarYear smallint NOT NULL
);
CREATE TABLE dw.Customer (
    CustomerKey int IDENTITY CONSTRAINT PK_Customer PRIMARY KEY,
    CustomerCode varchar(12) NOT NULL CONSTRAINT UQ_Customer_Code UNIQUE,
    Segment varchar(40) NOT NULL,
    SourceVersion bigint NOT NULL
);
CREATE TABLE dw.Product (
    ProductKey int IDENTITY CONSTRAINT PK_Product PRIMARY KEY,
    ProductCode varchar(12) NOT NULL CONSTRAINT UQ_Product_Code UNIQUE,
    ProductName varchar(80) NOT NULL,
    Category varchar(40) NOT NULL,
    SourceVersion bigint NOT NULL
);
CREATE TABLE dw.Store (
    StoreKey int IDENTITY CONSTRAINT PK_Store PRIMARY KEY,
    StoreCode varchar(12) NOT NULL CONSTRAINT UQ_Store_Code UNIQUE,
    Region varchar(40) NOT NULL,
    SourceVersion bigint NOT NULL
);
CREATE TABLE dw.Sale (
    SaleKey bigint IDENTITY CONSTRAINT PK_Sale PRIMARY KEY,
    OrderNumber varchar(30) NOT NULL,
    LineNumber smallint NOT NULL,
    SourceVersion bigint NOT NULL,
    DateKey date NOT NULL REFERENCES dw.Date(DateKey),
    CustomerKey int NOT NULL REFERENCES dw.Customer(CustomerKey),
    ProductKey int NOT NULL REFERENCES dw.Product(ProductKey),
    StoreKey int NOT NULL REFERENCES dw.Store(StoreKey),
    Quantity smallint NOT NULL CHECK (Quantity > 0),
    UnitPrice decimal(12,2) NOT NULL CHECK (UnitPrice >= 0),
    UnitCost decimal(12,2) NOT NULL CHECK (UnitCost >= 0),
    Discount decimal(12,2) NOT NULL,
    NetSales AS CONVERT(decimal(18,2), Quantity * UnitPrice - Discount) PERSISTED,
    GrossProfit AS CONVERT(decimal(18,2), Quantity * (UnitPrice - UnitCost) - Discount) PERSISTED,
    CONSTRAINT CK_Sale_Discount CHECK (Discount >= 0 AND Discount <= Quantity * UnitPrice),
    CONSTRAINT UQ_Sale_OrderLine UNIQUE (OrderNumber,LineNumber)
);
CREATE INDEX IX_Sale_DateStore ON dw.Sale(DateKey,StoreKey) INCLUDE (NetSales,GrossProfit,Quantity);
GO
