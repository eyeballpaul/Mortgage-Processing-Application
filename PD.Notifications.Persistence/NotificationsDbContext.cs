using Microsoft.EntityFrameworkCore;

namespace PD.Notifications.Persistence;

public sealed class NotificationsDbContext(DbContextOptions<NotificationsDbContext> options) : DbContext(options)
{
    public DbSet<SimulatedNotificationRecord> SimulatedNotifications => Set<SimulatedNotificationRecord>();
    public DbSet<EmailDeliveryRecord> EmailDeliveries => Set<EmailDeliveryRecord>();
    public DbSet<EmailDailyUsage> EmailDailyUsage => Set<EmailDailyUsage>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.Entity<SimulatedNotificationRecord>(entity =>
        {
            entity.ToTable("SimulatedNotifications");
            entity.HasKey(entry => entry.EventId);
        });
        modelBuilder.Entity<EmailDeliveryRecord>(entity =>
        {
            entity.HasKey(entry => entry.EventId);
            entity.Property(entry => entry.PayloadHash).HasMaxLength(64).IsRequired();
            entity.Property(entry => entry.ProviderMessageId).HasMaxLength(128);
        });
        modelBuilder.Entity<EmailDailyUsage>(entity => entity.HasKey(entry => entry.DayUtc));
    }

}

public sealed class EmailDeliveryRecord
{
    public Guid EventId { get; set; }
    public Guid ApplicationId { get; set; }
    public string PayloadHash { get; set; } = "";
    public DateTime FirstAttemptAtUtc { get; set; }
    public Guid? LeaseId { get; set; }
    public DateTime? LeaseUntilUtc { get; set; }
    public string? ProviderMessageId { get; set; }
}

public sealed class EmailDailyUsage
{
    public DateOnly DayUtc { get; set; }
    public int Attempts { get; set; }
}

public sealed class SimulatedNotificationRecord
{
    public Guid EventId { get; set; }
    public Guid ApplicationId { get; set; }
    public DateTime RecordedAtUtc { get; set; }
}
