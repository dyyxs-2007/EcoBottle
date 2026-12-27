#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Multi-axis ink radar chart (supports 4-axis substrate view and 6-axis bottle ecology hexagon).
@interface EBLabRadarChartView : UIView
@property (nonatomic) double waterRetention;   // 0...1
@property (nonatomic) double porosity;         // 0...1
@property (nonatomic) double organicMatter;    // 0...1
@property (nonatomic) double drainage;         // 0...1
@property (nonatomic) BOOL compactLabels;      // When YES, renders concise axis labels without inline percentages

- (void)updateRetention:(double)retention porosity:(double)porosity organic:(double)organic drainage:(double)drainage;
- (void)configureWithAxisTitles:(NSArray<NSString *> *)titles values:(NSArray<NSNumber *> *)values;
- (void)updateValues:(NSArray<NSNumber *> *)values;
@end

NS_ASSUME_NONNULL_END
