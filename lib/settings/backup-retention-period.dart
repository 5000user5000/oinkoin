// ALWAYS -> keep all the backups, do not delete
enum BackupRetentionPeriod { ALWAYS, WEEK, MONTH }

/// How often the app saves by itself, checked when it is opened.
enum BackupFrequency { daily, weekly, monthly }
