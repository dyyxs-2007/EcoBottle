#import <Foundation/Foundation.h>
#import "EBBottleRepositoryProtocol.h"

NS_ASSUME_NONNULL_BEGIN

/// Thread-safe SQLite3 repository (serial DB queue, WAL journal, prepared statements, transactions).
@interface EBSQLiteBottleRepository : NSObject <EBBottleRepositoryProtocol>
- (nullable instancetype)initWithPath:(NSString *)path error:(NSError **)error NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (void)close;
@property (nonatomic, readonly, copy) NSString *path;
@end

NS_ASSUME_NONNULL_END
