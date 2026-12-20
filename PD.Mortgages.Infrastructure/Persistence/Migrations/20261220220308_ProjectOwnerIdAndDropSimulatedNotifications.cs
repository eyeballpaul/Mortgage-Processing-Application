using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace PD.Mortgages.Infrastructure.Persistence.Migrations;

/// <summary>
/// Projects the owner from the application snapshot into an indexed, binary-collated column so customer
/// account listings no longer scan JSON, and removes the legacy SimulatedNotifications table: simulated
/// notifications have lived in the notifications database since 2026-11-27 and the bootstrap job no
/// longer copies historical rows.
/// </summary>
public partial class _20261220220308_ProjectOwnerIdAndDropSimulatedNotifications : Migration
{
    /// <inheritdoc />
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropTable(
            name: "SimulatedNotifications");

        migrationBuilder.AddColumn<string>(
            name: "OwnerId",
            table: "MortgageApplications",
            type: "nvarchar(256)",
            maxLength: 256,
            nullable: true,
            collation: "Latin1_General_100_BIN2");

        // Tombstones store an empty snapshot and keep no owner, matching the tombstone write path.
        migrationBuilder.Sql("""
            UPDATE dbo.MortgageApplications
            SET OwnerId = JSON_VALUE(SnapshotJson, '$.ownerId')
            WHERE DeletedAtUtc IS NULL AND ISJSON(SnapshotJson) = 1;
            """);

        migrationBuilder.CreateIndex(
            name: "IX_MortgageApplications_OwnerId_DeletedAtUtc",
            table: "MortgageApplications",
            columns: new[] { "OwnerId", "DeletedAtUtc" });
    }

    /// <inheritdoc />
    protected override void Down(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropIndex(
            name: "IX_MortgageApplications_OwnerId_DeletedAtUtc",
            table: "MortgageApplications");

        migrationBuilder.DropColumn(
            name: "OwnerId",
            table: "MortgageApplications");

        migrationBuilder.CreateTable(
            name: "SimulatedNotifications",
            columns: table => new
            {
                EventId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                ApplicationId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                RecordedAtUtc = table.Column<DateTime>(type: "datetime2", nullable: false)
            },
            constraints: table =>
            {
                table.PrimaryKey("PK_SimulatedNotifications", x => x.EventId);
            });
    }
}
