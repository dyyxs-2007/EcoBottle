#import "EBDatabaseMigrator.h"

NSErrorDomain const EBMigrationErrorDomain = @"com.ecobottle.migration";

/// Append new entries to extend the schema (e.g. v1 -> v2). Never edit an already-shipped step.
static NSArray<NSString *> *EBMigrationSteps(void) {
    return @[
        // v0 -> v1
        @"CREATE TABLE bottles ("
         "id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, location INTEGER NOT NULL, time_scale REAL NOT NULL,"
         "seed INTEGER NOT NULL, param_version INTEGER NOT NULL, created_at REAL NOT NULL,"
         "last_wall REAL NOT NULL, last_sim_minutes REAL NOT NULL, config_json TEXT NOT NULL);"
         "CREATE TABLE world_states ("
         "bottle_id TEXT PRIMARY KEY NOT NULL, state BLOB NOT NULL, sim_minutes REAL NOT NULL, saved_at REAL NOT NULL);"
         "CREATE TABLE hourly_snapshots ("
         "bottle_id TEXT NOT NULL, sim_hour INTEGER NOT NULL, snapshot_json TEXT NOT NULL,"
         "PRIMARY KEY (bottle_id, sim_hour));"
         "CREATE TABLE event_logs ("
         "id INTEGER PRIMARY KEY AUTOINCREMENT, bottle_id TEXT NOT NULL, sim_minutes REAL NOT NULL,"
         "type INTEGER NOT NULL, event_json TEXT NOT NULL);"
         "CREATE INDEX idx_event_logs_bottle_time ON event_logs(bottle_id, sim_minutes);",
    ];
}

@implementation EBDatabaseMigrator

+ (NSInteger)latestVersion { return (NSInteger)EBMigrationSteps().count; }

+ (NSInteger)currentVersionOfDatabase:(sqlite3 *)db {
    sqlite3_stmt *stmt = NULL;
    NSInteger version = 0;
    if (sqlite3_prepare_v2(db, "PRAGMA user_version;", -1, &stmt, NULL) == SQLITE_OK) {
        if (sqlite3_step(stmt) == SQLITE_ROW) { version = sqlite3_column_int(stmt, 0); }
    }
    sqlite3_finalize(stmt);
    return version;
}

+ (BOOL)migrateDatabase:(sqlite3 *)db error:(NSError **)error {
    NSArray<NSString *> *steps = EBMigrationSteps();
    NSInteger version = [self currentVersionOfDatabase:db];
    if (version > (NSInteger)steps.count) {
        if (error) {
            *error = [NSError errorWithDomain:EBMigrationErrorDomain code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"Database is newer than this app version"}];
        }
        return NO;
    }
    for (NSInteger v = version; v < (NSInteger)steps.count; ++v) {
        NSString *sql = [NSString stringWithFormat:@"BEGIN IMMEDIATE;%@PRAGMA user_version=%ld;COMMIT;", steps[v], (long)(v + 1)];
        char *errMsg = NULL;
        if (sqlite3_exec(db, sql.UTF8String, NULL, NULL, &errMsg) != SQLITE_OK) {
            NSString *message = errMsg ? @(errMsg) : @"migration failed";
            sqlite3_free(errMsg);
            sqlite3_exec(db, "ROLLBACK;", NULL, NULL, NULL);
            if (error) {
                *error = [NSError errorWithDomain:EBMigrationErrorDomain code:2
                                         userInfo:@{NSLocalizedDescriptionKey: message}];
            }
            return NO;
        }
    }
    return YES;
}

@end
