#import "EBSQLiteBottleRepository.h"
#import "EBDatabaseMigrator.h"
#import <sqlite3.h>

NSErrorDomain const EBRepositoryErrorDomain = @"com.ecobottle.repository";

@implementation EBSQLiteBottleRepository {
    sqlite3 *_db;
    dispatch_queue_t _queue;
}

- (nullable instancetype)initWithPath:(NSString *)path error:(NSError **)error {
    self = [super init];
    if (!self) { return nil; }
    _path = [path copy];
    _queue = dispatch_queue_create("com.ecobottle.db", DISPATCH_QUEUE_SERIAL);

    int rc = sqlite3_open_v2(path.fileSystemRepresentation, &_db,
                             SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, NULL);
    if (rc != SQLITE_OPEN_READWRITE && rc != SQLITE_OK) {
        if (error) { *error = [self errorWithCode:rc fallback:@"sqlite3_open_v2 failed"]; }
        return nil;
    }
    sqlite3_exec(_db, "PRAGMA journal_mode=WAL;PRAGMA synchronous=NORMAL;", NULL, NULL, NULL);
    if (![EBDatabaseMigrator migrateDatabase:_db error:error]) { return nil; }
    return self;
}

- (void)close {
    if (!_db) { return; }
    dispatch_sync(_queue, ^{
        if (self->_db) {
            sqlite3_close(self->_db);
            self->_db = NULL;
        }
    });
}

- (void)dealloc {
    if (_db) { sqlite3_close(_db); _db = NULL; }
}

#pragma mark - Helpers (queue-confined)

- (NSError *)errorWithCode:(NSInteger)code fallback:(NSString *)fallback {
    const char *msg = _db ? sqlite3_errmsg(_db) : NULL;
    return [NSError errorWithDomain:EBRepositoryErrorDomain code:code
                           userInfo:@{NSLocalizedDescriptionKey: msg ? @(msg) : fallback}];
}

- (nullable sqlite3_stmt *)prepare:(const char *)sql error:(NSError **)error {
    sqlite3_stmt *stmt = NULL;
    int rc = sqlite3_prepare_v2(_db, sql, -1, &stmt, NULL);
    if (rc != SQLITE_OK) {
        if (error) { *error = [self errorWithCode:rc fallback:@"prepare failed"]; }
        return NULL;
    }
    return stmt;
}

- (BOOL)stepDone:(sqlite3_stmt *)stmt error:(NSError **)error {
    int rc = sqlite3_step(stmt);
    if (rc != SQLITE_DONE) {
        if (error) { *error = [self errorWithCode:rc fallback:@"step failed"]; }
        return NO;
    }
    return YES;
}

static void EBBindText(sqlite3_stmt *stmt, int idx, NSString *text) {
    sqlite3_bind_text(stmt, idx, text.UTF8String, -1, SQLITE_TRANSIENT);
}

static NSString *EBJSONString(id object) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys error:NULL];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"{}";
}

static id EBJSONObject(const unsigned char *text) {
    if (!text) { return nil; }
    NSData *data = [NSData dataWithBytes:text length:strlen((const char *)text)];
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
}

- (nullable EBBottleRecord *)recordFromStatement:(sqlite3_stmt *)stmt {
    NSString *bottleID = @((const char *)sqlite3_column_text(stmt, 0));
    NSString *name = @((const char *)sqlite3_column_text(stmt, 1));
    NSDictionary *cfgDict = EBJSONObject(sqlite3_column_text(stmt, 9)) ?: @{};
    return [[EBBottleRecord alloc] initWithBottleID:bottleID
                                               name:name
                                           location:(EBBottleLocation)sqlite3_column_int(stmt, 2)
                                          timeScale:sqlite3_column_double(stmt, 3)
                                               seed:(uint64_t)sqlite3_column_int64(stmt, 4)
                                       paramVersion:sqlite3_column_int(stmt, 5)
                                          createdAt:sqlite3_column_double(stmt, 6)
                                  lastWallTimestamp:sqlite3_column_double(stmt, 7)
                                     lastSimMinutes:sqlite3_column_double(stmt, 8)
                                             config:[[EBBottleConfig alloc] initWithDictionary:cfgDict]];
}

static NSString *const kBottleColumns = @"id,name,location,time_scale,seed,param_version,created_at,last_wall,last_sim_minutes,config_json";

#pragma mark - Bottles

- (BOOL)saveBottle:(EBBottleRecord *)r error:(NSError **)error {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        sqlite3_stmt *stmt = [self prepare:"INSERT OR REPLACE INTO bottles "
                              "(id,name,location,time_scale,seed,param_version,created_at,last_wall,last_sim_minutes,config_json) "
                              "VALUES (?,?,?,?,?,?,?,?,?,?)" error:error];
        if (!stmt) { return; }
        EBBindText(stmt, 1, r.bottleID);
        EBBindText(stmt, 2, r.name);
        sqlite3_bind_int(stmt, 3, (int)r.location);
        sqlite3_bind_double(stmt, 4, r.timeScale);
        sqlite3_bind_int64(stmt, 5, (sqlite3_int64)r.seed);
        sqlite3_bind_int(stmt, 6, (int)r.paramVersion);
        sqlite3_bind_double(stmt, 7, r.createdAt);
        sqlite3_bind_double(stmt, 8, r.lastWallTimestamp);
        sqlite3_bind_double(stmt, 9, r.lastSimMinutes);
        EBBindText(stmt, 10, EBJSONString([r.config toDictionary]));
        ok = [self stepDone:stmt error:error];
        sqlite3_finalize(stmt);
    });
    return ok;
}

- (nullable EBBottleRecord *)fetchBottleWithID:(NSString *)bottleID error:(NSError **)error {
    __block EBBottleRecord *record = nil;
    dispatch_sync(_queue, ^{
        NSString *sql = [NSString stringWithFormat:@"SELECT %@ FROM bottles WHERE id=?", kBottleColumns];
        sqlite3_stmt *stmt = [self prepare:sql.UTF8String error:error];
        if (!stmt) { return; }
        EBBindText(stmt, 1, bottleID);
        if (sqlite3_step(stmt) == SQLITE_ROW) { record = [self recordFromStatement:stmt]; }
        sqlite3_finalize(stmt);
    });
    return record;
}

- (nullable NSArray<EBBottleRecord *> *)fetchAllBottles:(NSError **)error {
    __block NSMutableArray *records = nil;
    dispatch_sync(_queue, ^{
        NSString *sql = [NSString stringWithFormat:@"SELECT %@ FROM bottles ORDER BY created_at ASC", kBottleColumns];
        sqlite3_stmt *stmt = [self prepare:sql.UTF8String error:error];
        if (!stmt) { return; }
        records = [NSMutableArray array];
        while (sqlite3_step(stmt) == SQLITE_ROW) { [records addObject:[self recordFromStatement:stmt]]; }
        sqlite3_finalize(stmt);
    });
    return records;
}

- (BOOL)deleteBottleWithID:(NSString *)bottleID error:(NSError **)error {
    __block BOOL ok = YES;
    dispatch_sync(_queue, ^{
        const char *tables[] = {"bottles", "world_states", "hourly_snapshots", "event_logs"};
        const char *keys[] = {"id", "bottle_id", "bottle_id", "bottle_id"};
        sqlite3_exec(self->_db, "BEGIN IMMEDIATE;", NULL, NULL, NULL);
        for (int i = 0; i < 4 && ok; ++i) {
            NSString *sql = [NSString stringWithFormat:@"DELETE FROM %s WHERE %s=?", tables[i], keys[i]];
            sqlite3_stmt *stmt = [self prepare:sql.UTF8String error:error];
            if (!stmt) { ok = NO; break; }
            EBBindText(stmt, 1, bottleID);
            ok = [self stepDone:stmt error:error];
            sqlite3_finalize(stmt);
        }
        sqlite3_exec(self->_db, ok ? "COMMIT;" : "ROLLBACK;", NULL, NULL, NULL);
    });
    return ok;
}

#pragma mark - World state

- (BOOL)saveWorldState:(NSData *)state forBottleID:(NSString *)bottleID simMinutes:(double)simMinutes error:(NSError **)error {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        sqlite3_stmt *stmt = [self prepare:"INSERT OR REPLACE INTO world_states (bottle_id,state,sim_minutes,saved_at) VALUES (?,?,?,?)"
                                     error:error];
        if (!stmt) { return; }
        EBBindText(stmt, 1, bottleID);
        sqlite3_bind_blob(stmt, 2, state.bytes, (int)state.length, SQLITE_TRANSIENT);
        sqlite3_bind_double(stmt, 3, simMinutes);
        sqlite3_bind_double(stmt, 4, [NSDate date].timeIntervalSince1970);
        ok = [self stepDone:stmt error:error];
        sqlite3_finalize(stmt);
    });
    return ok;
}

- (nullable NSData *)loadWorldStateForBottleID:(NSString *)bottleID error:(NSError **)error {
    __block NSData *data = nil;
    dispatch_sync(_queue, ^{
        sqlite3_stmt *stmt = [self prepare:"SELECT state FROM world_states WHERE bottle_id=?" error:error];
        if (!stmt) { return; }
        EBBindText(stmt, 1, bottleID);
        if (sqlite3_step(stmt) == SQLITE_ROW) {
            const void *bytes = sqlite3_column_blob(stmt, 0);
            int length = sqlite3_column_bytes(stmt, 0);
            data = [NSData dataWithBytes:bytes length:(NSUInteger)length];
        }
        sqlite3_finalize(stmt);
    });
    return data;
}

#pragma mark - Hourly snapshots

- (BOOL)appendHourlySnapshot:(EBBottleSnapshot *)snapshot forBottleID:(NSString *)bottleID simHour:(NSInteger)simHour error:(NSError **)error {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        sqlite3_stmt *stmt = [self prepare:"INSERT OR REPLACE INTO hourly_snapshots (bottle_id,sim_hour,snapshot_json) VALUES (?,?,?)"
                                     error:error];
        if (!stmt) { return; }
        EBBindText(stmt, 1, bottleID);
        sqlite3_bind_int64(stmt, 2, (sqlite3_int64)simHour);
        EBBindText(stmt, 3, EBJSONString([snapshot toDictionary]));
        ok = [self stepDone:stmt error:error];
        sqlite3_finalize(stmt);
    });
    return ok;
}

- (nullable NSArray<EBBottleSnapshot *> *)fetchHourlySnapshotsForBottleID:(NSString *)bottleID limit:(NSInteger)limit error:(NSError **)error {
    __block NSMutableArray *rows = nil;
    dispatch_sync(_queue, ^{
        sqlite3_stmt *stmt = [self prepare:"SELECT snapshot_json FROM hourly_snapshots WHERE bottle_id=? ORDER BY sim_hour ASC LIMIT ?"
                                     error:error];
        if (!stmt) { return; }
        EBBindText(stmt, 1, bottleID);
        sqlite3_bind_int64(stmt, 2, limit > 0 ? limit : -1);
        rows = [NSMutableArray array];
        while (sqlite3_step(stmt) == SQLITE_ROW) {
            NSDictionary *d = EBJSONObject(sqlite3_column_text(stmt, 0));
            if (d) { [rows addObject:[[EBBottleSnapshot alloc] initWithDictionary:d]]; }
        }
        sqlite3_finalize(stmt);
    });
    return rows;
}

#pragma mark - Events

- (BOOL)appendEvents:(NSArray<EBEcoEvent *> *)events forBottleID:(NSString *)bottleID error:(NSError **)error {
    if (events.count == 0) { return YES; }
    __block BOOL ok = YES;
    dispatch_sync(_queue, ^{
        sqlite3_exec(self->_db, "BEGIN IMMEDIATE;", NULL, NULL, NULL);
        sqlite3_stmt *stmt = [self prepare:"INSERT INTO event_logs (bottle_id,sim_minutes,type,event_json) VALUES (?,?,?,?)" error:error];
        if (!stmt) { ok = NO; sqlite3_exec(self->_db, "ROLLBACK;", NULL, NULL, NULL); return; }
        for (EBEcoEvent *e in events) {
            sqlite3_reset(stmt);
            EBBindText(stmt, 1, bottleID);
            sqlite3_bind_double(stmt, 2, e.simTimeMinutes);
            sqlite3_bind_int(stmt, 3, (int)e.type);
            EBBindText(stmt, 4, EBJSONString([e toDictionary]));
            if (![self stepDone:stmt error:error]) { ok = NO; break; }
        }
        sqlite3_finalize(stmt);
        sqlite3_exec(self->_db, ok ? "COMMIT;" : "ROLLBACK;", NULL, NULL, NULL);
    });
    return ok;
}

- (nullable NSArray<EBEcoEvent *> *)fetchEventsForBottleID:(NSString *)bottleID limit:(NSInteger)limit error:(NSError **)error {
    __block NSMutableArray *rows = nil;
    dispatch_sync(_queue, ^{
        sqlite3_stmt *stmt = [self prepare:"SELECT event_json FROM event_logs WHERE bottle_id=? ORDER BY sim_minutes ASC, id ASC LIMIT ?"
                                     error:error];
        if (!stmt) { return; }
        EBBindText(stmt, 1, bottleID);
        sqlite3_bind_int64(stmt, 2, limit > 0 ? limit : -1);
        rows = [NSMutableArray array];
        while (sqlite3_step(stmt) == SQLITE_ROW) {
            NSDictionary *d = EBJSONObject(sqlite3_column_text(stmt, 0));
            if (d) { [rows addObject:[[EBEcoEvent alloc] initWithDictionary:d]]; }
        }
        sqlite3_finalize(stmt);
    });
    return rows;
}

@end
