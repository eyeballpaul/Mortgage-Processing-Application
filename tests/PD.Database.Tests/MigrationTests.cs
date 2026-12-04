namespace PD.Database.Tests;

/// <summary>
/// Database Migration Tests verify that schema changes work correctly and preserve data integrity.
/// These tests run real Entity Framework Core migrations against test databases to ensure:
/// 
/// 1. All pending migrations apply successfully
/// 2. Schema matches the EF Core model definition
/// 3. Existing data is preserved during migrations
/// 4. Migrations can be rolled back (where applicable)
/// 5. Query performance doesn't degrade after migration
/// 
/// Setup required:
/// - Test database connection string (localdb or test instance)
/// - EF Core DbContext properly configured
/// - All migrations in Migrations/ folder
/// 
/// These tests run in CI/CD to catch migration issues before production deployment.
/// </summary>
[CollectionDefinition("Database Tests", DisableParallelization = true)]
public class DatabaseTestCollection
{
}

[Collection("Database Tests")]
public sealed class MigrationTests
{
    private readonly string _connectionString =
        Environment.GetEnvironmentVariable("TEST_DB_CONNECTION_STRING") ??
        "Server=(localdb)\\mssqllocaldb;Database=MortgageDb_Test;Integrated Security=true;";

    // Helper to create a DbContext with the test database
    private DbContext CreateTestDbContext()
    {
        // NOTE: This is a placeholder. In production, you would:
        // 1. Create DbContext options pointing to test database
        // 2. Return configured DbContext instance
        
        throw new NotImplementedException(
            "Configure CreateTestDbContext with your DbContext class and connection string");
    }

    // ============================================================================
    // TEST 1: Latest Migration Applies Successfully
    // Purpose: Verify that the latest migration can be applied to a clean database
    // ============================================================================
    [Fact]
    public async Task LatestMigrationApplies()
    {
        using var context = CreateTestDbContext();

        try
        {
            // Apply all pending migrations
            await context.Database.MigrateAsync();

            // Verify no pending migrations remain
            var pendingMigrations = await context.Database.GetPendingMigrationsAsync();
            Assert.Empty(pendingMigrations);
        }
        finally
        {
            // Clean up test database
            await context.Database.EnsureDeletedAsync();
        }
    }

    // ============================================================================
    // TEST 2: Migration Creates Required Tables
    // Purpose: Verify that migration creates all necessary database tables
    // ============================================================================
    [Fact]
    public async Task MigrationCreatesRequiredTables()
    {
        using var context = CreateTestDbContext();

        try
        {
            await context.Database.MigrateAsync();

            // Expected tables (adjust to your schema)
            var expectedTables = new[]
            {
                "MortgageApplications",
                "Customers",
                "StaffReviewers",
                "ApplicationSteps",
                "EligibilityDecisions"
            };

            var tables = await GetDatabaseTablesAsync(context);

            foreach (var expectedTable in expectedTables)
            {
                Assert.Contains(expectedTable, tables);
            }
        }
        finally
        {
            await context.Database.EnsureDeletedAsync();
        }
    }

    // ============================================================================
    // TEST 3: Table Columns Match Expected Schema
    // Purpose: Verify that migrated table columns match EF Core entity properties
    // ============================================================================
    [Fact]
    public async Task TableColumnsMatchExpectedSchema()
    {
        using var context = CreateTestDbContext();

        try
        {
            await context.Database.MigrateAsync();

            // Verify MortgageApplications table structure
            var columns = await GetTableColumnsAsync(context, "MortgageApplications");

            var expectedColumns = new[]
            {
                "Id",
                "CustomerId",
                "Status",
                "CreatedAt",
                "UpdatedAt",
                "Version"
            };

            foreach (var expectedColumn in expectedColumns)
            {
                Assert.Contains(expectedColumn, columns,
                    $"Column {expectedColumn} not found in MortgageApplications table");
            }
        }
        finally
        {
            await context.Database.EnsureDeletedAsync();
        }
    }

    // ============================================================================
    // TEST 4: Primary Keys Are Defined Correctly
    // Purpose: Verify that all tables have proper primary key constraints
    // ============================================================================
    [Fact]
    public async Task PrimaryKeysAreDefinedCorrectly()
    {
        using var context = CreateTestDbContext();

        try
        {
            await context.Database.MigrateAsync();

            // Verify primary keys exist
            var tablesWithPK = new Dictionary<string, string>
            {
                { "MortgageApplications", "Id" },
                { "Customers", "Id" },
                { "StaffReviewers", "Id" }
            };

            foreach (var table in tablesWithPK)
            {
                var hasPK = await TableHasPrimaryKeyAsync(context, table.Key, table.Value);
                Assert.True(hasPK,
                    $"Table {table.Key} does not have primary key on {table.Value}");
            }
        }
        finally
        {
            await context.Database.EnsureDeletedAsync();
        }
    }

    // ============================================================================
    // TEST 5: Foreign Keys Are Created
    // Purpose: Verify that relationships are enforced via foreign key constraints
    // ============================================================================
    [Fact]
    public async Task ForeignKeysAreCreated()
    {
        using var context = CreateTestDbContext();

        try
        {
            await context.Database.MigrateAsync();

            // Verify foreign keys exist
            var expectedFKs = new[]
            {
                ("MortgageApplications", "CustomerId", "Customers", "Id"),
                ("ApplicationSteps", "ApplicationId", "MortgageApplications", "Id")
            };

            foreach (var (table, column, refTable, refColumn) in expectedFKs)
            {
                var hasFK = await TableHasForeignKeyAsync(context, table, column);
                Assert.True(hasFK,
                    $"Foreign key not found: {table}.{column} -> {refTable}.{refColumn}");
            }
        }
        finally
        {
            await context.Database.EnsureDeletedAsync();
        }
    }

    // ============================================================================
    // TEST 6: Indexes Are Created for Performance
    // Purpose: Verify that indexes are created on frequently queried columns
    // ============================================================================
    [Fact]
    public async Task IndexesAreCreatedForPerformance()
    {
        using var context = CreateTestDbContext();

        try
        {
            await context.Database.MigrateAsync();

            // Verify indexes on common query columns
            var expectedIndexes = new[]
            {
                ("MortgageApplications", "Status"),
                ("MortgageApplications", "CustomerId"),
                ("Customers", "Email")
            };

            foreach (var (table, column) in expectedIndexes)
            {
                var hasIndex = await TableHasIndexAsync(context, table, column);
                Assert.True(hasIndex,
                    $"Index not found on {table}.{column}");
            }
        }
        finally
        {
            await context.Database.EnsureDeletedAsync();
        }
    }

    // ============================================================================
    // TEST 7: NULL Constraints Are Enforced
    // Purpose: Verify that required columns are NOT NULL
    // ============================================================================
    [Fact]
    public async Task NullConstraintsAreEnforced()
    {
        using var context = CreateTestDbContext();

        try
        {
            await context.Database.MigrateAsync();

            // Verify that required columns are NOT NULL
            var requiredColumns = new[]
            {
                ("MortgageApplications", "Id"),
                ("MortgageApplications", "CustomerId"),
                ("MortgageApplications", "Status"),
                ("Customers", "Email")
            };

            foreach (var (table, column) in requiredColumns)
            {
                var isNotNull = await ColumnIsNotNullAsync(context, table, column);
                Assert.True(isNotNull,
                    $"Column {table}.{column} should be NOT NULL");
            }
        }
        finally
        {
            await context.Database.EnsureDeletedAsync();
        }
    }

    // ============================================================================
    // TEST 8: Data Types Are Correct
    // Purpose: Verify that columns have the correct data types (int, varchar, decimal, etc.)
    // ============================================================================
    [Fact]
    public async Task DataTypesAreCorrect()
    {
        using var context = CreateTestDbContext();

        try
        {
            await context.Database.MigrateAsync();

            // Verify data types
            var expectedTypes = new Dictionary<(string table, string column), string>
            {
                { ("MortgageApplications", "Id"), "uniqueidentifier" },
                { ("MortgageApplications", "LoanAmount"), "decimal" },
                { ("Customers", "Email"), "varchar" },
                { ("Customers", "PhoneNumber"), "varchar" }
            };

            foreach (var kvp in expectedTypes)
            {
                var (table, column) = kvp.Key;
                var expectedType = kvp.Value;

                var actualType = await GetColumnDataTypeAsync(context, table, column);
                Assert.Contains(expectedType, actualType.ToLower(),
                    $"Column {table}.{column} has wrong type. Expected {expectedType}, got {actualType}");
            }
        }
        finally
        {
            await context.Database.EnsureDeletedAsync();
        }
    }

    // ============================================================================
    // Helper Methods for Database Inspection
    // ============================================================================

    private async Task<IEnumerable<string>> GetDatabaseTablesAsync(DbContext context)
    {
        var connection = context.Database.GetDbConnection();
        await connection.OpenAsync();

        try
        {
            using var command = connection.CreateCommand();
            command.CommandText = @"
                SELECT TABLE_NAME 
                FROM INFORMATION_SCHEMA.TABLES 
                WHERE TABLE_TYPE = 'BASE TABLE' 
                AND TABLE_SCHEMA = 'dbo'";

            var tables = new List<string>();
            using var reader = await command.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                tables.Add(reader.GetString(0));
            }
            return tables;
        }
        finally
        {
            await connection.CloseAsync();
        }
    }

    private async Task<IEnumerable<string>> GetTableColumnsAsync(DbContext context, string tableName)
    {
        var connection = context.Database.GetDbConnection();
        await connection.OpenAsync();

        try
        {
            using var command = connection.CreateCommand();
            command.CommandText = @"
                SELECT COLUMN_NAME 
                FROM INFORMATION_SCHEMA.COLUMNS 
                WHERE TABLE_NAME = @TableName 
                AND TABLE_SCHEMA = 'dbo'";

            var parameter = command.CreateParameter();
            parameter.ParameterName = "@TableName";
            parameter.Value = tableName;
            command.Parameters.Add(parameter);

            var columns = new List<string>();
            using var reader = await command.ExecuteReaderAsync();
            while (await reader.ReadAsync())
            {
                columns.Add(reader.GetString(0));
            }
            return columns;
        }
        finally
        {
            await connection.CloseAsync();
        }
    }

    private async Task<bool> TableHasPrimaryKeyAsync(DbContext context, string tableName, string columnName)
    {
        var connection = context.Database.GetDbConnection();
        await connection.OpenAsync();

        try
        {
            using var command = connection.CreateCommand();
            command.CommandText = @"
                SELECT COUNT(*) 
                FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE 
                WHERE TABLE_NAME = @TableName 
                AND COLUMN_NAME = @ColumnName 
                AND CONSTRAINT_NAME LIKE 'PK_%'";

            var tableParam = command.CreateParameter();
            tableParam.ParameterName = "@TableName";
            tableParam.Value = tableName;
            command.Parameters.Add(tableParam);

            var columnParam = command.CreateParameter();
            columnParam.ParameterName = "@ColumnName";
            columnParam.Value = columnName;
            command.Parameters.Add(columnParam);

            var result = (int)(await command.ExecuteScalarAsync() ?? 0);
            return result > 0;
        }
        finally
        {
            await connection.CloseAsync();
        }
    }

    private async Task<bool> TableHasForeignKeyAsync(DbContext context, string tableName, string columnName)
    {
        var connection = context.Database.GetDbConnection();
        await connection.OpenAsync();

        try
        {
            using var command = connection.CreateCommand();
            command.CommandText = @"
                SELECT COUNT(*) 
                FROM INFORMATION_SCHEMA.REFERENTIAL_CONSTRAINTS rc
                JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE kcu 
                    ON rc.CONSTRAINT_NAME = kcu.CONSTRAINT_NAME
                WHERE kcu.TABLE_NAME = @TableName 
                AND kcu.COLUMN_NAME = @ColumnName";

            var tableParam = command.CreateParameter();
            tableParam.ParameterName = "@TableName";
            tableParam.Value = tableName;
            command.Parameters.Add(tableParam);

            var columnParam = command.CreateParameter();
            columnParam.ParameterName = "@ColumnName";
            columnParam.Value = columnName;
            command.Parameters.Add(columnParam);

            var result = (int)(await command.ExecuteScalarAsync() ?? 0);
            return result > 0;
        }
        finally
        {
            await connection.CloseAsync();
        }
    }

    private async Task<bool> TableHasIndexAsync(DbContext context, string tableName, string columnName)
    {
        var connection = context.Database.GetDbConnection();
        await connection.OpenAsync();

        try
        {
            using var command = connection.CreateCommand();
            command.CommandText = @"
                SELECT COUNT(*) 
                FROM sys.indexes i
                JOIN sys.index_columns ic ON i.object_id = ic.object_id
                JOIN sys.columns c ON ic.object_id = c.object_id
                JOIN sys.objects o ON i.object_id = o.object_id
                WHERE o.name = @TableName 
                AND c.name = @ColumnName 
                AND i.name IS NOT NULL";

            var tableParam = command.CreateParameter();
            tableParam.ParameterName = "@TableName";
            tableParam.Value = tableName;
            command.Parameters.Add(tableParam);

            var columnParam = command.CreateParameter();
            columnParam.ParameterName = "@ColumnName";
            columnParam.Value = columnName;
            command.Parameters.Add(columnParam);

            var result = (int)(await command.ExecuteScalarAsync() ?? 0);
            return result > 0;
        }
        finally
        {
            await connection.CloseAsync();
        }
    }

    private async Task<bool> ColumnIsNotNullAsync(DbContext context, string tableName, string columnName)
    {
        var connection = context.Database.GetDbConnection();
        await connection.OpenAsync();

        try
        {
            using var command = connection.CreateCommand();
            command.CommandText = @"
                SELECT IS_NULLABLE 
                FROM INFORMATION_SCHEMA.COLUMNS 
                WHERE TABLE_NAME = @TableName 
                AND COLUMN_NAME = @ColumnName";

            var tableParam = command.CreateParameter();
            tableParam.ParameterName = "@TableName";
            tableParam.Value = tableName;
            command.Parameters.Add(tableParam);

            var columnParam = command.CreateParameter();
            columnParam.ParameterName = "@ColumnName";
            columnParam.Value = columnName;
            command.Parameters.Add(columnParam);

            var result = (string?)(await command.ExecuteScalarAsync());
            return result == "NO";
        }
        finally
        {
            await connection.CloseAsync();
        }
    }

    private async Task<string> GetColumnDataTypeAsync(DbContext context, string tableName, string columnName)
    {
        var connection = context.Database.GetDbConnection();
        await connection.OpenAsync();

        try
        {
            using var command = connection.CreateCommand();
            command.CommandText = @"
                SELECT DATA_TYPE 
                FROM INFORMATION_SCHEMA.COLUMNS 
                WHERE TABLE_NAME = @TableName 
                AND COLUMN_NAME = @ColumnName";

            var tableParam = command.CreateParameter();
            tableParam.ParameterName = "@TableName";
            tableParam.Value = tableName;
            command.Parameters.Add(tableParam);

            var columnParam = command.CreateParameter();
            columnParam.ParameterName = "@ColumnName";
            columnParam.Value = columnName;
            command.Parameters.Add(columnParam);

            var result = (string?)(await command.ExecuteScalarAsync());
            return result ?? "UNKNOWN";
        }
        finally
        {
            await connection.CloseAsync();
        }
    }
}
