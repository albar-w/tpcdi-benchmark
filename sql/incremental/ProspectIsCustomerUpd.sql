-- Recalculate IsCustomer after DimCustomer has been updated.

UPDATE p
SET IsCustomer = CASE
        WHEN EXISTS (
            SELECT 1
            FROM dbo.DimCustomer AS d
            WHERE d.IsCurrent = 1
              AND d.Status = 'ACTIVE'
              AND UPPER(p.LastName) = UPPER(d.LastName)
              AND UPPER(p.FirstName) = UPPER(d.FirstName)
              AND UPPER(p.AddressLine1) = UPPER(d.AddressLine1)
              AND UPPER(p.AddressLine2) IS NOT DISTINCT FROM UPPER(d.AddressLine2)
              AND UPPER(p.PostalCode) = UPPER(d.PostalCode)
        )
        THEN 1
        ELSE 0
    END
FROM dbo.Prospect AS p;
