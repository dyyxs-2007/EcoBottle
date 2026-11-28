#import "EBDebugChartView.h"

@implementation EBDebugChartView {
    NSMutableArray<EBBottleSnapshot *> *_history;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _history = [NSMutableArray array];
        self.backgroundColor = [UIColor secondarySystemBackgroundColor];
        self.layer.cornerRadius = 10.0;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [UIColor separatorColor].CGColor;
    }
    return self;
}

- (void)appendSnapshot:(EBBottleSnapshot *)snapshot {
    if (!snapshot) { return; }
    [_history addObject:snapshot];
    if (_history.count > 120) { [_history removeObjectAtIndex:0]; }
    [self setNeedsDisplay];
}

- (void)reset {
    [_history removeAllObjects];
    [self setNeedsDisplay];
}

- (void)drawSeriesValues:(NSArray<NSNumber *> *)values
                  minVal:(double)minVal
                  maxVal:(double)maxVal
                   color:(UIColor *)color
                  inRect:(CGRect)rect {
    if (values.count < 2) { return; }
    UIBezierPath *path = [UIBezierPath bezierPath];
    path.lineWidth = 1.8;
    double span = MAX(1e-6, maxVal - minVal);
    for (NSUInteger i = 0; i < values.count; ++i) {
        CGFloat x = rect.origin.x + rect.size.width * ((CGFloat)i / (CGFloat)(values.count - 1));
        double norm = MIN(1.0, MAX(0.0, (values[i].doubleValue - minVal) / span));
        CGFloat y = rect.origin.y + rect.size.height * (1.0 - (CGFloat)norm);
        if (i == 0) { [path moveToPoint:CGPointMake(x, y)]; }
        else { [path addLineToPoint:CGPointMake(x, y)]; }
    }
    [color setStroke];
    [path stroke];
}

- (void)drawRect:(CGRect)rect {
    [super drawRect:rect];
    CGRect plotRect = CGRectInset(rect, 10.0, 20.0);
    if (_history.count < 2) {
        [@"Waiting for simulation samples..." drawAtPoint:CGPointMake(12.0, 12.0)
                                           withAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:12],
                                                            NSForegroundColorAttributeName: [UIColor secondaryLabelColor]}];
        return;
    }

    NSMutableArray *o2 = [NSMutableArray array];
    NSMutableArray *co2 = [NSMutableArray array];
    NSMutableArray *rh = [NSMutableArray array];
    NSMutableArray *temp = [NSMutableArray array];
    NSMutableArray *health = [NSMutableArray array];
    for (EBBottleSnapshot *s in _history) {
        [o2 addObject:@(s.airO2Frac * 100.0)];
        [co2 addObject:@(MIN(50000.0, s.airCO2ppm))];
        [rh addObject:@(s.airRH * 100.0)];
        [temp addObject:@(s.airTempC)];
        double hSum = 0.0;
        for (EBPlantSnapshot *p in s.plants) { hSum += p.health; }
        [health addObject:@(s.plants.count > 0 ? hSum / s.plants.count : 0.0)];
    }

    [self drawSeriesValues:o2 minVal:0.0 maxVal:25.0 color:[UIColor systemBlueColor] inRect:plotRect];
    [self drawSeriesValues:co2 minVal:0.0 maxVal:50000.0 color:[UIColor systemOrangeColor] inRect:plotRect];
    [self drawSeriesValues:rh minVal:30.0 maxVal:100.0 color:[UIColor systemTealColor] inRect:plotRect];
    [self drawSeriesValues:temp minVal:10.0 maxVal:50.0 color:[UIColor systemRedColor] inRect:plotRect];
    [self drawSeriesValues:health minVal:0.0 maxVal:1.0 color:[UIColor systemGreenColor] inRect:plotRect];

    NSString *legend = @"Blue:O2  Orange:CO2  Teal:RH  Red:Temp  Green:Health";
    [legend drawAtPoint:CGPointMake(10.0, 4.0)
         withAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:10 weight:UIFontWeightMedium],
                          NSForegroundColorAttributeName: [UIColor secondaryLabelColor]}];
}

@end
