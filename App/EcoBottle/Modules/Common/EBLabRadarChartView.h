#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 4-axis ink radar chart visualizing real-time substrate mix properties: 保水 / 透气 / 有机质 / 排水.
@interface EBLabRadarChartView : UIView
@property (nonatomic) double waterRetention;   // 0...1
@property (nonatomic) double porosity;         // 0...1
@property (nonatomic) double organicMatter;    // 0...1
@property (nonatomic) double drainage;         // 0...1

- (void)updateRetention:(double)retention porosity:(double)porosity organic:(double)organic drainage:(double)drainage;
@end

NS_ASSUME_NONNULL_END
