-- Shared FactMarketHistory calculations
-- Used by historical and incremental transformations

DECLARE @SourceCount BIGINT;
DECLARE @RowCount BIGINT;

SELECT @SourceCount = COUNT_BIG(*)
FROM #MarketInput;

-- Step 1: Validate dimension lookups
IF EXISTS (
    SELECT 1
    FROM #MarketResolved
    WHERE SK_SecurityID IS NULL
       OR SK_CompanyID IS NULL
       OR CompanyID IS NULL
       OR SK_DateID IS NULL
)
    THROW 50010, 'Missing FactMarketHistory dimension reference.', 1;

IF (SELECT COUNT_BIG(*) FROM #MarketResolved) <> @SourceCount
    THROW 50011, 'Ambiguous FactMarketHistory dimension reference.', 1;

-- Index price history for rolling range lookups
CREATE UNIQUE CLUSTERED INDEX IX_MarketPrices
ON #MarketPrices (Symbol, MarketDate);

