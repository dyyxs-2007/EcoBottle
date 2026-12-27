#import "EBLabRadarChartView.h"
#import "EBLabTheme.h"
#include <math.h>

@implementation EBLabRadarChartView {
    NSArray<NSString *> *_axisTitles;
    NSArray<NSNumber *> *_axisValues;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentMode = UIViewContentModeRedraw;
        _axisTitles = @[@"保水性", @"孔隙透气", @"有机质", @"排水力"];
        _axisValues = @[@0.5, @0.5, @0.5, @0.5];
    }
    return self;
}

- (void)updateRetention:(double)retention porosity:(double)porosity organic:(double)organic drainage:(double)drainage {
    _waterRetention = fmin(1.0, fmax(0.05, retention));
    _porosity = fmin(1.0, fmax(0.05, porosity));
    _organicMatter = fmin(1.0, fmax(0.05, organic));
    _drainage = fmin(1.0, fmax(0.05, drainage));
    _axisTitles = @[@"保水性", @"孔隙透气", @"有机质", @"排水力"];
    _axisValues = @[@(_waterRetention), @(_porosity), @(_organicMatter), @(_drainage)];
    [self setNeedsDisplay];
}

- (void)configureWithAxisTitles:(NSArray<NSString *> *)titles values:(NSArray<NSNumber *> *)values {
    if (titles.count >= 3) {
        _axisTitles = [titles copy];
    }
    [self updateValues:values];
}

- (void)updateValues:(NSArray<NSNumber *> *)values {
    NSMutableArray<NSNumber *> *clamped = [NSMutableArray arrayWithCapacity:_axisTitles.count];
    for (NSUInteger i = 0; i < _axisTitles.count; ++i) {
        double v = (i < values.count) ? values[i].doubleValue : 0.5;
        [clamped addObject:@(fmin(1.0, fmax(0.05, v)))];
    }
    _axisValues = [clamped copy];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx || _axisTitles.count < 3) { return; }

    NSUInteger count = _axisTitles.count;
    CGPoint center = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
    CGFloat radius = MAX(20.0, MIN(rect.size.width, rect.size.height) * ((count > 4) ? 0.30 : 0.34));

    CGPoint dirs[12];
    for (NSUInteger a = 0; a < count && a < 12; ++a) {
        double angle = -M_PI_2 + (2.0 * M_PI * (double)a) / (double)count;
        dirs[a] = CGPointMake((CGFloat)cos(angle), (CGFloat)sin(angle));
    }

    // Concentric polygon web rings (33%, 66%, 100%)
    NSUInteger rings = (count > 4) ? 3 : 4;
    CGContextSetLineWidth(ctx, 0.85);
    [[EBLabTheme hairlineColor] setStroke];
    for (NSUInteger ring = 1; ring <= rings; ++ring) {
        CGFloat r = radius * ((CGFloat)ring / (CGFloat)rings);
        CGContextBeginPath(ctx);
        for (NSUInteger a = 0; a < count; ++a) {
            CGPoint pt = CGPointMake(center.x + dirs[a].x * r, center.y + dirs[a].y * r);
            if (a == 0) { CGContextMoveToPoint(ctx, pt.x, pt.y); }
            else { CGContextAddLineToPoint(ctx, pt.x, pt.y); }
        }
        CGContextClosePath(ctx);
        CGContextStrokePath(ctx);
    }

    // Radial spokes
    for (NSUInteger a = 0; a < count; ++a) {
        CGContextMoveToPoint(ctx, center.x, center.y);
        CGContextAddLineToPoint(ctx, center.x + dirs[a].x * radius, center.y + dirs[a].y * radius);
    }
    CGContextStrokePath(ctx);

    // Data polygon
    CGContextBeginPath(ctx);
    for (NSUInteger a = 0; a < count; ++a) {
        double val = (a < _axisValues.count) ? _axisValues[a].doubleValue : 0.5;
        CGFloat r = radius * (CGFloat)val;
        CGPoint pt = CGPointMake(center.x + dirs[a].x * r, center.y + dirs[a].y * r);
        if (a == 0) { CGContextMoveToPoint(ctx, pt.x, pt.y); }
        else { CGContextAddLineToPoint(ctx, pt.x, pt.y); }
    }
    CGContextClosePath(ctx);
    [[[EBLabTheme mossAccent] colorWithAlphaComponent:0.22] setFill];
    [[EBLabTheme mossAccent] setStroke];
    CGContextSetLineWidth(ctx, 1.8);
    CGContextDrawPath(ctx, kCGPathFillStroke);

    // Crisp vertex points with raised-paper halo
    for (NSUInteger a = 0; a < count; ++a) {
        double val = (a < _axisValues.count) ? _axisValues[a].doubleValue : 0.5;
        CGFloat r = radius * (CGFloat)val;
        CGPoint pt = CGPointMake(center.x + dirs[a].x * r, center.y + dirs[a].y * r);
        [[EBLabTheme surfaceRaised] setFill];
        CGContextFillEllipseInRect(ctx, CGRectMake(pt.x - 4.0, pt.y - 4.0, 8.0, 8.0));
        [[EBLabTheme mossAccent] setFill];
        CGContextFillEllipseInRect(ctx, CGRectMake(pt.x - 2.6, pt.y - 2.6, 5.2, 5.2));
    }

    // Clamped axis labels
    NSDictionary *attrs = @{
        NSFontAttributeName: _compactLabels
            ? [EBLabTheme bodyMediumFontOfSize:10.0]
            : [EBLabTheme monoMetricFontOfSize:10.5 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: [EBLabTheme inkSecondary],
    };
    CGFloat labelPad = (count > 4) ? 11.0 : 12.0;
    for (NSUInteger a = 0; a < count; ++a) {
        double val = (a < _axisValues.count) ? _axisValues[a].doubleValue : 0.5;
        NSString *text = _compactLabels
            ? _axisTitles[a]
            : [NSString stringWithFormat:@"%@ %.0f", _axisTitles[a], val * 100.0];
        CGSize sz = [text sizeWithAttributes:attrs];
        CGPoint anchor = CGPointMake(center.x + dirs[a].x * (radius + labelPad),
                                     center.y + dirs[a].y * (radius + labelPad));
        anchor.x += dirs[a].x * (sz.width * 0.42);
        anchor.y += dirs[a].y * (sz.height * 0.42);
        CGFloat drawX = fmax(2.0, fmin(rect.size.width - sz.width - 2.0, anchor.x - sz.width * 0.5));
        CGFloat drawY = fmax(1.0, fmin(rect.size.height - sz.height - 1.0, anchor.y - sz.height * 0.5));
        [text drawAtPoint:CGPointMake(drawX, drawY) withAttributes:attrs];
    }
}

@end
