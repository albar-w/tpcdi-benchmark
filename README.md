
## Prerequisites

- Docker Desktop
- Git Bash or a compatible Bash environment
- Official TPC-DI DIGen toolkit

Place the complete DIGen toolkit in `tools/digen/`.

## Getting Started

Clone the repository:

```bash
git clone https://github.com/albar-w/tpcdi-benchmark.git
cd tpcdi-benchmark
```

Initialize the benchmark environment using the default scale factor of 3:

```bash
bash run.sh
```

Alternatively, specify a custom scale factor:

```bash
bash run.sh 10
```

The initialization script starts SQL Server, verifies database connectivity, generates or reuses source data, and creates the target database.

## Stop the Environment

```bash
docker compose down
```

Generated source data and database storage are preserved between executions.

## Implementation Status

The initialization pipeline is available. Warehouse transformations, incremental loading, auditing, and performance evaluation are under development.
