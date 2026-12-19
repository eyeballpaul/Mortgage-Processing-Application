using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace PD.Mortgages.Infrastructure.Persistence.Migrations;

/// <inheritdoc />
public partial class _20261219210427_StaffActorDisplayNames : Migration
{
    /// <inheritdoc />
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.AddColumn<string>(
            name: "ActorDisplayName",
            table: "MortgageApplicationAuditEntries",
            type: "nvarchar(200)",
            maxLength: 200,
            nullable: true);
    }

    /// <inheritdoc />
    protected override void Down(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropColumn(
            name: "ActorDisplayName",
            table: "MortgageApplicationAuditEntries");
    }
}
