using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace PD.Notifications.Persistence.Migrations;

/// <inheritdoc />
public partial class _20261220221715_InitialCreate : Migration
{
    /// <inheritdoc />
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.CreateTable(
            name: "EmailDailyUsage",
            columns: table => new
            {
                DayUtc = table.Column<DateOnly>(type: "date", nullable: false),
                Attempts = table.Column<int>(type: "int", nullable: false)
            },
            constraints: table =>
            {
                table.PrimaryKey("PK_EmailDailyUsage", x => x.DayUtc);
            });

        migrationBuilder.CreateTable(
            name: "EmailDeliveries",
            columns: table => new
            {
                EventId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                ApplicationId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                PayloadHash = table.Column<string>(type: "nvarchar(64)", maxLength: 64, nullable: false),
                FirstAttemptAtUtc = table.Column<DateTime>(type: "datetime2", nullable: false),
                LeaseId = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                LeaseUntilUtc = table.Column<DateTime>(type: "datetime2", nullable: true),
                ProviderMessageId = table.Column<string>(type: "nvarchar(128)", maxLength: 128, nullable: true)
            },
            constraints: table =>
            {
                table.PrimaryKey("PK_EmailDeliveries", x => x.EventId);
            });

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

    /// <inheritdoc />
    protected override void Down(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropTable(
            name: "EmailDailyUsage");

        migrationBuilder.DropTable(
            name: "EmailDeliveries");

        migrationBuilder.DropTable(
            name: "SimulatedNotifications");
    }
}
