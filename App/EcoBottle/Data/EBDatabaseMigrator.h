#import <Foundation/Foundation.h>
#import <sqlite3.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXTERN NSErrorDomain const EBMigrationErrorDomain;

/// Linear `PRAGMA user_version` migrations. Step i upgrades schema version i to i+1.
@interface EBDatabaseMigrator : NSObject
+ (NSInteger)latestVersion;
+ (BOOL)migrateDatabase:(sqlite3 *)db error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
