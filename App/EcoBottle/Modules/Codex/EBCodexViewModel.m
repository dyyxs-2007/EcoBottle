#import "EBCodexViewModel.h"

@implementation EBCodexEntry
- (instancetype)initWithCode:(NSInteger)code
                    isAnimal:(BOOL)isAnimal
                      isMoss:(BOOL)isMoss
                    unlocked:(BOOL)unlocked
                cuttingCount:(NSInteger)cuttings
                      nameZH:(NSString *)zh
                      nameEN:(NSString *)en
                    category:(NSString *)cat
                      params:(NSString *)params
                        note:(NSString *)note
             unlockCondition:(NSString *)unlockCondition {
    self = [super init];
    if (self) {
        _code = code;
        _isAnimal = isAnimal;
        _isMoss = isMoss;
        _unlocked = unlocked;
        _cuttingCount = cuttings;
        _nameZH = [zh copy];
        _nameEN = [en copy];
        _categoryLabel = [cat copy];
        _parameterSummary = [params copy];
        _fieldNote = [note copy];
        _unlockConditionText = [unlockCondition copy];
    }
    return self;
}
@end

@implementation EBCodexViewModel {
    id<EBBottleStoreProtocol> _store;
    EBSpeciesRepository *_species;
}

- (instancetype)initWithBottleStore:(id<EBBottleStoreProtocol>)store
                  speciesRepository:(EBSpeciesRepository *)species {
    self = [super init];
    if (self) {
        _store = store;
        _species = species;
        [self reload];
    }
    return self;
}

- (void)reload {
    [_store evaluateProgressionWithSnapshot:nil bottleID:nil];
    NSDictionary<NSNumber *, NSNumber *> *cuttings = [_store cuttingInventory];

    NSMutableArray<EBCodexEntry *> *list = [NSMutableArray array];
    NSInteger unlockedTotal = 0;

    for (EBPlantSpecies *p in _species.plantSpecies) {
        BOOL unl = [_store isPlantSpeciesUnlocked:p.code];
        if (unl) { unlockedTotal++; }
        NSString *unlockText = [_store unlockRequirementForSpeciesCode:p.code isAnimal:NO];
        NSDictionary *prm = p.params;
        NSString *summary = [NSString stringWithFormat:
                             @"• 光补偿 / 饱和点：%.0f / %.0f μmol·m⁻²·s⁻¹\n"
                             @"• 最适温度：%.1f °C（范围 %.0f–%.0f °C）\n"
                             @"• 耐涝 WFPS 上限：%.0f%%  ·  耐旱下限：%.0f%%\n"
                             @"• 比叶面积 SLA：%.0f cm²/gC  ·  Q10 呼吸系数：%.2f",
                             [prm[@"light_comp_umol_m2_s"] doubleValue],
                             [prm[@"light_sat_umol_m2_s"] doubleValue],
                             [prm[@"t_opt_c"] doubleValue],
                             [prm[@"t_min_c"] doubleValue],
                             [prm[@"t_max_c"] doubleValue],
                             [prm[@"wfps_rot_threshold"] doubleValue] * 100.0,
                             [prm[@"wfps_drought_threshold"] doubleValue] * 100.0,
                             [prm[@"sla_cm2_per_gC"] doubleValue],
                             [prm[@"q10_resp"] doubleValue]];
        NSString *note = p.isMoss
            ? @"无真实深根系，主要吸收表层水膜与凝露；覆土保水力强但忌长期暴晒积热。"
            : @"具维管根系，可通过根际泌氧减缓轻度厌氧；叶片健康度下降时会表现为萎蔫与叶缘焦褐。";
        NSString *catZH = @"观叶植物";
        if (p.isMoss || [p.category isEqualToString:@"moss"]) {
            catZH = @"匍匐苔藓";
        } else if ([p.category isEqualToString:@"trap_plant"]) {
            catZH = @"高难实验植物";
        }
        [list addObject:[[EBCodexEntry alloc] initWithCode:p.code
                                                  isAnimal:NO
                                                    isMoss:p.isMoss
                                                  unlocked:unl
                                              cuttingCount:cuttings[@(p.code)].integerValue
                                                    nameZH:p.nameZH
                                                    nameEN:p.nameEN
                                                  category:catZH
                                                    params:summary
                                                      note:note
                                           unlockCondition:unlockText]];
    }

    for (EBAnimalSpecies *a in _species.animalSpecies) {
        BOOL unl = [_store isAnimalSpeciesUnlocked:a.code];
        if (unl) { unlockedTotal++; }
        NSString *unlockText = [_store unlockRequirementForSpeciesCode:a.code isAnimal:YES];
        NSDictionary *prm = a.params;
        double livePlantFrac = [prm[@"diet_live_plant_frac"] doubleValue] * 100.0;
        double preyFrac = [prm[@"diet_prey_frac"] doubleValue] * 100.0;
        double moldFrac = [prm[@"diet_mold_frac"] doubleValue] * 100.0;
        double litterFrac = [prm[@"diet_litter_frac"] doubleValue] * 100.0;
        NSString *cat = @"分解动物";
        NSString *dietLine = [NSString stringWithFormat:@"• 食性比例：霉菌 %.0f%% / 枯落物 %.0f%%", moldFrac, litterFrac];
        NSString *note = @"";
        if (a.code == 0) {
            note = @"封闭微生态中控霉负反馈的核心成员，以表土真菌菌丝为主食，数量可作为湿度与菌群指示剂。";
        } else if (a.code == 1) {
            note = @"擅长啃食凋落枯叶并加速养分碎屑循环，但需更高空气湿度与充足空间氧气。";
        } else if (a.code == 2) {
            cat = @"植食动物";
            dietLine = [NSString stringWithFormat:@"• 食性比例：活体嫩叶 %.0f%% / 枯叶 %.0f%% / 菌丝 %.0f%%",
                        livePlantFrac, litterFrac, moldFrac];
            note = @"主要啃食湿润幼嫩叶片（如网纹草、罗勒、椒草），若缺少天敌制衡易将幼苗啃秃，同时将植物碳转化回土壤养分。";
        } else {
            cat = @"肉食天敌";
            dietLine = [NSString stringWithFormat:@"• 食性比例：捕食跳虫/幼蜗/鼠妇 %.0f%%", preyFrac];
            note = @"潜伏在落叶层与砾石缝隙间的微型捕食者，能抑制白跳虫与琥珀蜗牛过度爆发，与猎物构成洛特卡-沃尔泰拉周期平衡。";
        }
        NSString *summary = [NSString stringWithFormat:
                             @"• 最适温度：%.1f °C（极限 %.0f–%.0f °C）\n"
                             @"• 最适湿度：%.0f%%（下限 %.0f%%）\n"
                             @"%@\n"
                             @"• 最低需氧阈值：%.1f%% O₂",
                             [prm[@"t_opt_c"] doubleValue],
                             [prm[@"t_min_c"] doubleValue],
                             [prm[@"t_max_c"] doubleValue],
                             [prm[@"rh_opt"] doubleValue] * 100.0,
                             [prm[@"rh_min"] doubleValue] * 100.0,
                             dietLine,
                             [prm[@"o2_min_frac"] doubleValue] * 100.0];
        [list addObject:[[EBCodexEntry alloc] initWithCode:a.code
                                                  isAnimal:YES
                                                    isMoss:NO
                                                  unlocked:unl
                                              cuttingCount:0
                                                    nameZH:a.nameZH
                                                    nameEN:a.nameEN
                                                  category:cat
                                                    params:summary
                                                      note:note
                                           unlockCondition:unlockText]];
    }

    _entries = [list copy];
    _unlockedCount = unlockedTotal;
}

@end
