using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace PD.Mortgages.Infrastructure.Persistence.Migrations;

/// <summary>
/// Generalises the submission-only outbox into a per-event outbox. Existing rows are kept: the table is
/// renamed, the unique application index is relaxed, and each row receives the event type and the exact
/// JSON payload the publisher previously built at send time.
/// </summary>
public partial class _20261220213527_GenericMortgageOutbox : Migration
{
    /// <inheritdoc />
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropIndex(
            name: "IX_SubmissionOutbox_ApplicationId",
            table: "SubmissionOutbox");

        migrationBuilder.DropIndex(
            name: "IX_SubmissionOutbox_PublishedAtUtc_LeaseUntilUtc_OccurredAtUtc",
            table: "SubmissionOutbox");

        migrationBuilder.DropPrimaryKey(
            name: "PK_SubmissionOutbox",
            table: "SubmissionOutbox");

        migrationBuilder.RenameTable(
            name: "SubmissionOutbox",
            newName: "MortgageOutbox");

        migrationBuilder.AddPrimaryKey(
            name: "PK_MortgageOutbox",
            table: "MortgageOutbox",
            column: "Id");

        migrationBuilder.AddColumn<string>(
            name: "EventType",
            table: "MortgageOutbox",
            type: "nvarchar(128)",
            maxLength: 128,
            nullable: false,
            defaultValue: "ApplicationSubmitted");

        migrationBuilder.AddColumn<string>(
            name: "Payload",
            table: "MortgageOutbox",
            type: "nvarchar(max)",
            nullable: true);

        // Rebuild the SubmissionMessage JSON (camelCase, version 1, UTC "Z" suffix) for rows written before
        // payloads were stored, so the publisher can send them unchanged.
        migrationBuilder.Sql("""
            UPDATE dbo.MortgageOutbox
            SET Payload = N'{"eventId":"' + LOWER(CONVERT(nvarchar(36), Id))
                + N'","applicationId":"' + LOWER(CONVERT(nvarchar(36), ApplicationId))
                + N'","eventType":"ApplicationSubmitted","version":1,"occurredAtUtc":"'
                + CONVERT(nvarchar(27), OccurredAtUtc, 127) + N'Z"}'
            WHERE Payload IS NULL;
            """);

        migrationBuilder.AlterColumn<string>(
            name: "Payload",
            table: "MortgageOutbox",
            type: "nvarchar(max)",
            nullable: false,
            oldClrType: typeof(string),
            oldType: "nvarchar(max)",
            oldNullable: true);

        migrationBuilder.CreateIndex(
            name: "IX_MortgageOutbox_ApplicationId",
            table: "MortgageOutbox",
            column: "ApplicationId");

        migrationBuilder.CreateIndex(
            name: "IX_MortgageOutbox_PublishedAtUtc_LeaseUntilUtc_OccurredAtUtc",
            table: "MortgageOutbox",
            columns: new[] { "PublishedAtUtc", "LeaseUntilUtc", "OccurredAtUtc" });
    }

    /// <inheritdoc />
    protected override void Down(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropIndex(
            name: "IX_MortgageOutbox_ApplicationId",
            table: "MortgageOutbox");

        migrationBuilder.DropIndex(
            name: "IX_MortgageOutbox_PublishedAtUtc_LeaseUntilUtc_OccurredAtUtc",
            table: "MortgageOutbox");

        migrationBuilder.DropColumn(
            name: "Payload",
            table: "MortgageOutbox");

        migrationBuilder.DropColumn(
            name: "EventType",
            table: "MortgageOutbox");

        migrationBuilder.DropPrimaryKey(
            name: "PK_MortgageOutbox",
            table: "MortgageOutbox");

        migrationBuilder.RenameTable(
            name: "MortgageOutbox",
            newName: "SubmissionOutbox");

        migrationBuilder.AddPrimaryKey(
            name: "PK_SubmissionOutbox",
            table: "SubmissionOutbox",
            column: "Id");

        migrationBuilder.CreateIndex(
            name: "IX_SubmissionOutbox_ApplicationId",
            table: "SubmissionOutbox",
            column: "ApplicationId",
            unique: true);

        migrationBuilder.CreateIndex(
            name: "IX_SubmissionOutbox_PublishedAtUtc_LeaseUntilUtc_OccurredAtUtc",
            table: "SubmissionOutbox",
            columns: new[] { "PublishedAtUtc", "LeaseUntilUtc", "OccurredAtUtc" });
    }
}
