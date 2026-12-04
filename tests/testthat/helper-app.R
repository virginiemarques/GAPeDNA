# Shared by all test files (loaded first by testthat)
library(DBI)

# The app folder (tests are run from tests/testthat)
app_dir <- normalizePath(file.path("..", ".."))
data_path <- function(...) file.path(app_dir, "data", ...)

# Read a Parquet file of data/ with DuckDB, as the app does
con_test <- dbConnect(duckdb::duckdb())
withr::defer(dbDisconnect(con_test, shutdown = TRUE), teardown_env())
read_pq <- function(file, sql = "SELECT * FROM t") {
  dbGetQuery(con_test, sub("\\bt\\b", sprintf("read_parquet('%s')", data_path(file)), sql))
}
columns_of <- function(file) dbGetQuery(con_test, sprintf("DESCRIBE SELECT * FROM read_parquet('%s')", data_path(file)))$column_name

datasets <- read.csv(data_path("datasets.csv"), stringsAsFactors = FALSE, strip.white = TRUE)
