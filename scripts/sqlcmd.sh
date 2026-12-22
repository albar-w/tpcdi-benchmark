#!/usr/bin/env bash
export MSYS_NO_PATHCONV=1
exec docker compose exec -T sqlserver bash -c \
    'export SQLCMDPASSWORD="$MSSQL_SA_PASSWORD"; exec /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -r1 "$@"' \
    _ "$@"
