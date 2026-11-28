#import "EBLabRadarChartView.h"
#import "EBLabTheme.h"
#include <math.h>

@implementation EBLabRadarChartView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}

- (void)updateRetention:(double)retention porosity:(double)porosity organic:(double)organic drainage:(double)drainage {
    _waterRetention = fmin(1.0, fmax(0.05, retention));
    _porosity = fmin(1.0, fmax(0.05, porosity));
    _organicMatter = fmin(1.0, fmax(0.05, organic));
    _drainage = fmin(1.0, fmax(0.05, drainage));
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) { return; }

    CGPoint center = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
    CGFloat radius = MAX(24.0, MIN(rect.size.width, rect.size.height) * 0.34);

    // 4 axis directions: top, right, bottom, left
    CGPoint dirs[4] = {
        CGPointMake(0, -1),
        CGPointMake(1, 0),
        CGPointMake(0, 1),
        CGPointMake(-1, 0),
    };
    NSArray<NSString *> *labels = @[@"保水性", @"孔隙透气", @"有机质", @"排水力"];

    // Concentric diamond web rings
    CGContextSetLineWidth(ctx, 1.0);
    [[EBLabTheme hairlineColor] setStroke];
    for (int ring = 1; ring <= 4; ++ring) {
        CGFloat r = radius * (ring / 4.0);
        CGContextBeginPath(ctx);
        for (int a = 0; a < 4; ++a) {
            CGPoint pt = CGPointMake(center.x + dirs[a].x * r, center.y + dirs[a].y * r);
            if (a == 0) { CGContextMoveToPoint(ctx, pt.x, pt.y); }
            else { CGContextAddLineToPoint(ctx, pt.x, pt.y); }
        }
        CGContextClosePath(ctx);
        CGContextStrokePath(ctx);
    }

    // Axis cross lines
    for (int a = 0; a < 4; ++a) {
        CGContextMoveToPoint(ctx, center.x, center.y);
        CGContextAddLineToPoint(ctx, center.x + dirs[a].x * radius, center.y + dirs[a].y * radius);
    }
    CGContextStrokePath(ctx);

    // Data polygon
    double vals[4] = { _waterRetention, _porosity, _organicMatter, _drainage };
    CGContextBeginPath(ctx);
    for (int a = 0; a < 4; ++a) {
        CGFloat r = radius * (CGFloat)vals[a];
        CGPoint pt = CGPointMake(center.x + dirs[a].x * r, center.y + dirs[a].y * r);
        if (a == 0) { CGContextMoveToPoint(ctx, pt.x, pt.y); }
        else { CGContextAddLineToPoint(ctx, pt.x, pt.y); }
    }
    CGContextClosePath(ctx);
    [[[EBLabTheme mossAccent] colorWithAlphaComponent:0.24] setFill];
    [[EBLabTheme mossAccent] setStroke];
    CGContextSetLineWidth(ctx, 1.8);
    CGContextDrawPath(ctx, kCGPathFillStroke);

    // Ink vertices
    [[EBLabTheme mossAccent] setFill];
    for (int a = 0; a < 4; ++a) {
        CGFloat r = radius * (CGFloat)vals[a];
        CGPoint pt = CGPointMake(center.x + dirs[a].x * r, center.y + dirs[a].y * r);
        CGContextFillEllipseInRect(ctx, CGRectMake(pt.x - 3.0, pt.y - 3.0, 6.0, 6.0));
    }

    // Labels
    NSDictionary *attrs = @{
        NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:11.0 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: [EBLabTheme inkSecondary],
    };
    for (int a = 0; a < 4; ++a) {
        NSString *text = [NSString stringWithFormat:@"%@ %.0f", labels[a], vals[a] * 100.0];
        CGSize sz = [text sizeWithAttributes:attrs];
        CGFloat pad = 12.0;
        CGPoint anchor = CGPointMake(center.x + dirs[a].x * (radius + pad), center.y + dirs[a].y * (radius + pad));
        if (a == 0) { anchor.y -= sz.height * 0.5; }
        else if (a == 2) { anchor.y += sz.height * 0.3; }
        else if (a == 1) { anchor.x += sz.width * 0.35; }
        else if (a == 3) { anchor.x -= sz.width * 0.35; }
        [text drawAtPoint:CGPointMake(anchor.x - sz.width * 0.5, anchor.y - sz.height * 0.5) withAttributes:attrs];
    }
}

@end
