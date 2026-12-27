#import "EBReplicationGuideRenderer.h"
#import "EBRecipeCodeService.h"
#import "EBLabTheme.h"

@implementation EBReplicationGuideRenderer

+ (UIImage *)renderGuideImageForBottleName:(NSString *)name
                                    config:(EBBottleConfig *)config
                                   species:(EBSpeciesRepository *)species
                                recipeCode:(NSString *)recipeCode {
    CGSize size = CGSizeMake(750.0, 1080.0);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef g = ctx.CGContext;
        [[EBLabTheme paperColor] setFill];
        CGContextFillRect(g, CGRectMake(0, 0, size.width, size.height));

        // Frame border
        [[EBLabTheme hairlineColor] setStroke];
        CGContextSetLineWidth(g, 2.0);
        CGContextStrokeRect(g, CGRectMake(28, 28, size.width - 56, size.height - 56));

        NSDictionary *titleAttrs = @{
            NSFontAttributeName: [EBLabTheme serifTitleFontOfSize:34.0],
            NSForegroundColorAttributeName: [EBLabTheme inkPrimary],
        };
        NSDictionary *subAttrs = @{
            NSFontAttributeName: [EBLabTheme handwrittenFontOfSize:22.0],
            NSForegroundColorAttributeName: [EBLabTheme mossAccent],
        };
        NSDictionary *bodyAttrs = @{
            NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:19.0 weight:UIFontWeightRegular],
            NSForegroundColorAttributeName: [EBLabTheme inkPrimary],
        };

        [[NSString stringWithFormat:@"生态瓶 · 现实复刻清单"] drawAtPoint:CGPointMake(56, 56) withAttributes:titleAttrs];
        [[NSString stringWithFormat:@"%@（容积 %.1f L）", name.length > 0 ? name : @"实验微生态瓶", config.volumeL]
         drawAtPoint:CGPointMake(56, 104) withAttributes:subAttrs];

        NSArray *shapeNames = @[@"球形玻璃生态缸", @"透明卡扣玻璃罐", @"窄口滴露玻璃瓶", @"药房钟罩玻璃瓶", @"实验室锥形瓶", @"六棱几何玻璃瓶"];
        NSArray *drainNames = @[@"无排水层", @"轻质陶粒（推荐冲洗粉尘）", @"溪流洗净碎石"];
        NSArray *lightNames = @[@"植物补光灯 12h/日", @"北/东向窗边散射光", @"南向窗台直晒（注意降温）", @"室内散射暗处"];

        NSMutableString *body = [NSMutableString string];
        [body appendFormat:@"1. 玻璃容器：%@（%.1f L）\n", shapeNames[MIN(5, MAX(0, config.bottleShape))], config.volumeL];
        [body appendFormat:@"2. 排水与过滤：%@ %.1f cm  +  颗粒活性炭 %.1f cm\n",
         drainNames[MIN(2, MAX(0, config.drainageType))], config.drainageThicknessCM, config.charcoalThicknessCM];

        [body appendString:@"3. 混合基质配比（按体积比）：\n"];
        NSArray<EBSubstrateSpec *> *subs = species.substrates;
        for (NSUInteger i = 0; i < subs.count && i < config.substrateFracs.count; ++i) {
            double frac = config.substrateFracs[i].doubleValue;
            if (frac >= 0.01) {
                [body appendFormat:@"   - %@：%.0f%%\n", subs[i].nameZH, frac * 100.0];
            }
        }

        [body appendString:@"4. 栽种植物清单：\n"];
        for (EBPlantPlacement *p in config.plants) {
            EBPlantSpecies *sp = [species plantSpeciesWithCode:p.speciesCode];
            [body appendFormat:@"   - %@（坐标 %.1f, %.1f cm）\n", sp.nameZH ?: @"植物", p.xCM, p.yCM];
        }

        [body appendFormat:@"5. 动物群落：跳虫 %ld · 鼠妇 %ld · 蜗牛 %ld · 拟蝎 %ld\n",
         (long)config.initSpringtails, (long)config.initIsopods, (long)config.initSnails, (long)config.initPredators];
        [body appendFormat:@"6. 初次定水：纯净水 %.0f mL（沿瓶壁缓注，勿积涝）\n", config.initialWaterML];
        [body appendFormat:@"7. 放置光温：室温约 %.0f °C  ·  %@\n",
         config.ambientTempC, lightNames[MIN(3, MAX(0, (NSInteger)config.lightPos))]];

        [body drawInRect:CGRectMake(56, 156, size.width - 112, 620) withAttributes:bodyAttrs];

        if (recipeCode.length > 0) {
            UIImage *qr = [EBRecipeCodeService qrCodeImageForRecipeCode:recipeCode size:190.0];
            if (qr) {
                [qr drawInRect:CGRectMake(56, 816, 190, 190)];
                [@"扫码复现完全相同的模拟初始瓶" drawAtPoint:CGPointMake(270, 860) withAttributes:subAttrs];
                [[NSString stringWithFormat:@"配方码前段：%@…", [recipeCode substringToIndex:MIN((NSUInteger)22, recipeCode.length)]]
                 drawAtPoint:CGPointMake(270, 900) withAttributes:bodyAttrs];
            }
        }
    }];
}

@end
