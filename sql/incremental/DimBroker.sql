
/* Specification says:

> No changes to DimBroker will occur during Incremental Updates.

So no ETL transformation needed, 0 modified rows. 
*/

EXEC dbo.sp_ReportRowCount 0;
