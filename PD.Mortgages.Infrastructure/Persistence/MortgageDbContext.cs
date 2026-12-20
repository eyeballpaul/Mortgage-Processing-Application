using Microsoft.EntityFrameworkCore;

namespace PD.Mortgages.Infrastructure.Persistence;

public sealed class MortgageDbContext(DbContextOptions<MortgageDbContext> options) : DbContext(options)
{
    public DbSet<MortgageApplicationRecord> Applications => Set<MortgageApplicationRecord>();
    public DbSet<MortgageApplicationAuditRecord> AuditEntries => Set<MortgageApplicationAuditRecord>();
    public DbSet<MortgageOutboxRecord> Outbox => Set<MortgageOutboxRecord>();
    public DbSet<SimulatedNotificationRecord> SimulatedNotifications => Set<SimulatedNotificationRecord>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.Entity<MortgageApplicationRecord>(entity =>
        {
            entity.ToTable("MortgageApplications");
            entity.HasKey(application => application.Id);
            entity.Property(application => application.IdSearchText).HasMaxLength(36).IsRequired();
            entity.Property(application => application.Status).HasConversion<string>().HasMaxLength(32);
            entity.Property(application => application.CreatedByEmployeeId).HasMaxLength(256);
            entity.Property(application => application.FirstName).HasMaxLength(200);
            entity.Property(application => application.LastName).HasMaxLength(200);
            entity.Property(application => application.Email).HasMaxLength(320);
            entity.Property(application => application.SnapshotJson).HasColumnType("nvarchar(max)").IsRequired();
            entity.Property(application => application.Version).IsConcurrencyToken();
            entity.HasIndex(application => new { application.Status, application.UpdatedAtUtc });
            entity.HasIndex(application => application.CreatedByEmployeeId);
            entity.HasIndex(application => new { application.DeletedAtUtc, application.Status, application.LastActivityAtUtc });
            entity.HasIndex(application => new { application.DeletedAtUtc, application.DocumentsCleanedAtUtc });
        });

        modelBuilder.Entity<MortgageApplicationAuditRecord>(entity =>
        {
            entity.ToTable("MortgageApplicationAuditEntries");
            entity.HasKey(entry => entry.Id);
            entity.Property(entry => entry.ActorId).HasMaxLength(256).IsRequired();
            entity.Property(entry => entry.ActorDisplayName).HasMaxLength(200);
            entity.Property(entry => entry.Action).HasMaxLength(512).IsRequired();
            entity.HasIndex(entry => new { entry.ApplicationId, entry.RecordedAtUtc, entry.Id });
            entity.HasOne<MortgageApplicationRecord>()
                .WithMany()
                .HasForeignKey(entry => entry.ApplicationId)
                .OnDelete(DeleteBehavior.Restrict);
        });

        modelBuilder.Entity<MortgageOutboxRecord>(entity =>
        {
            entity.ToTable("MortgageOutbox");
            entity.HasKey(entry => entry.Id);
            entity.Property(entry => entry.EventType).HasMaxLength(128).IsRequired();
            entity.Property(entry => entry.Payload).HasColumnType("nvarchar(max)").IsRequired();
            entity.HasIndex(entry => entry.ApplicationId);
            entity.HasIndex(entry => new { entry.PublishedAtUtc, entry.LeaseUntilUtc, entry.OccurredAtUtc });
        });

        modelBuilder.Entity<SimulatedNotificationRecord>(entity =>
        {
            entity.ToTable("SimulatedNotifications");
            entity.HasKey(entry => entry.EventId);
        });
    }
}
