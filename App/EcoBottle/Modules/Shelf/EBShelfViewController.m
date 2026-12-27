#import "EBShelfViewController.h"
#import "EBLabTheme.h"
#import "EBBottleSceneBuilder.h"
#import "EBVisualMapper.h"
#import "EBMoldTextureGenerator.h"
#import <SceneKit/SceneKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

@interface EBShelfPortraitCache : NSObject
+ (instancetype)sharedCache;
+ (NSString *)cacheKeyForItem:(EBShelfBottleItem *)item;
- (nullable UIImage *)cachedPortraitForKey:(NSString *)key;
- (void)requestPortraitForItem:(EBShelfBottleItem *)item
                           key:(NSString *)key
                    completion:(void (^)(UIImage * _Nullable image))completion;
@end

@implementation EBShelfPortraitCache {
    NSCache<NSString *, UIImage *> *_memoryCache;
    NSMutableDictionary<NSString *, NSMutableArray<void (^)(UIImage * _Nullable)> *> *_pendingCallbacks;
    NSMutableArray<NSDictionary *> *_queue;
    BOOL _draining;
}

+ (instancetype)sharedCache {
    static EBShelfPortraitCache *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [[EBShelfPortraitCache alloc] init]; });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _memoryCache = [[NSCache alloc] init];
        _memoryCache.countLimit = 40;
        _pendingCallbacks = [NSMutableDictionary dictionary];
        _queue = [NSMutableArray array];
    }
    return self;
}

+ (NSString *)cacheKeyForItem:(EBShelfBottleItem *)item {
    EBBottleConfig *cfg = item.config;
    EBBottleSnapshot *snap = item.snapshot;
    NSInteger dayBucket = (NSInteger)llround(item.survivalDays);
    NSInteger healthBucket = snap ? (NSInteger)llround((snap.plants.firstObject ? snap.plants.firstObject.health : 0.8) * 10.0) : 8;
    NSInteger condBucket = snap ? (NSInteger)llround(snap.airRH * 10.0) : 5;
    return [NSString stringWithFormat:@"%@|s%ld|v%.1f|p%lu|d%ld|h%ld|c%ld|st%ld",
            item.bottleID ?: @"id",
            (long)cfg.bottleShape,
            cfg.volumeL,
            (unsigned long)(snap ? snap.livingPlantCount : cfg.plants.count),
            (long)dayBucket,
            (long)healthBucket,
            (long)condBucket,
            (long)item.status];
}

- (nullable UIImage *)cachedPortraitForKey:(NSString *)key {
    if (key.length == 0) { return nil; }
    return [_memoryCache objectForKey:key];
}

- (void)requestPortraitForItem:(EBShelfBottleItem *)item
                           key:(NSString *)key
                    completion:(void (^)(UIImage * _Nullable image))completion {
    if (!item || key.length == 0) {
        if (completion) { completion(nil); }
        return;
    }
    UIImage *hit = [_memoryCache objectForKey:key];
    if (hit) {
        if (completion) { completion(hit); }
        return;
    }
    NSMutableArray *list = _pendingCallbacks[key];
    BOOL alreadyQueued = (list != nil);
    if (!list) {
        list = [NSMutableArray array];
        _pendingCallbacks[key] = list;
    }
    if (completion) {
        [list addObject:[completion copy]];
    }
    if (!alreadyQueued) {
        [_queue addObject:@{@"item": item, @"key": key}];
        [self scheduleDrain];
    }
}

- (void)scheduleDrain {
    if (_draining || _queue.count == 0) { return; }
    _draining = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [weakSelf drainOne];
    });
}

- (void)drainOne {
    if (_queue.count == 0) {
        _draining = NO;
        return;
    }
    NSDictionary *job = _queue.firstObject;
    [_queue removeObjectAtIndex:0];
    EBShelfBottleItem *item = job[@"item"];
    NSString *key = job[@"key"];

    UIImage *img = [_memoryCache objectForKey:key] ?: [self renderStudioPortraitForItem:item];
    if (img) {
        [_memoryCache setObject:img forKey:key];
    }
    NSArray<void (^)(UIImage * _Nullable)> *callbacks = _pendingCallbacks[key];
    [_pendingCallbacks removeObjectForKey:key];
    for (void (^cb)(UIImage * _Nullable) in callbacks) {
        cb(img);
    }

    _draining = NO;
    if (_queue.count > 0) {
        [self scheduleDrain];
    }
}

- (nullable UIImage *)renderStudioPortraitForItem:(EBShelfBottleItem *)item {
    EBBottleConfig *cfg = item.config ?: [EBBottleConfig presetNamed:@"A"];
    uint32_t seed = [EBBottleSceneBuilder visualSeedForIdentifier:item.bottleID config:cfg];
    EBBottleSceneBuilder *builder = [[EBBottleSceneBuilder alloc] initWithConfig:cfg visualSeed:seed];
    [builder setEnvironmentStyle:EBSceneEnvironmentPortraitCutout];

    if (item.snapshot) {
        EBVisualMapper *mapper = [[EBVisualMapper alloc] init];
        EBVisualState *vs = [mapper visualStateFromPrevious:nil
                                                   current:item.snapshot
                                                     alpha:1.0
                                                  lightPos:EBLightWindowIndirect
                                              wallPhaseSec:0.0];
        UIImage *moldImg = nil;
        if (vs.maxMoldCoverage > 0.02) {
            EBMoldTextureGenerator *moldGen = [[EBMoldTextureGenerator alloc] initWithSize:128];
            moldImg = [moldGen stepWithMoldGridData:vs.moldGrid steps:18];
        }
        [SCNTransaction begin];
        [SCNTransaction setDisableActions:YES];
        [builder applyVisualState:vs moldTexture:moldImg deltaTime:0.016];
        [SCNTransaction commit];
    }

    float bottleH = builder.bottleHeightM;
    float bottleR = builder.bottleInnerRadiusM;
    float closurePad = (cfg.bottleShape == 2) ? 0.026f : 0.020f;
    float visualTop = bottleH + closurePad;
    float centerY = visualTop * 0.46f;
    float dist = fmaxf(visualTop * 2.15f, bottleR * 4.85f);

    SCNNode *camNode = [SCNNode node];
    camNode.camera = [SCNCamera camera];
    camNode.camera.zNear = 0.01;
    camNode.camera.zFar = 5.0;
    camNode.camera.fieldOfView = 34.0;
    camNode.camera.wantsHDR = YES;
    camNode.camera.wantsExposureAdaptation = NO;
    camNode.camera.exposureOffset = -0.04;
    camNode.camera.contrast = 0.05;
    camNode.camera.saturation = 1.05;
    float yaw = 0.24f;
    float pitch = 0.16f;
    camNode.position = SCNVector3Make(dist * cosf(pitch) * sinf(yaw),
                                      centerY + dist * sinf(pitch),
                                      dist * cosf(pitch) * cosf(yaw));
    [camNode lookAt:SCNVector3Make(0.0f, centerY, 0.0f)];
    [builder.scene.rootNode addChildNode:camNode];

    SCNRenderer *renderer = [SCNRenderer rendererWithDevice:nil options:nil];
    renderer.scene = builder.scene;
    renderer.pointOfView = camNode;
    return [renderer snapshotAtTime:0.0
                           withSize:CGSizeMake(360, 440)
                   antialiasingMode:SCNAntialiasingModeMultisampling4X];
}

@end

@interface EBShelfCardStageView : UIView
- (void)configureWithItem:(EBShelfBottleItem *)item;
@end

@implementation EBShelfCardStageView {
    CAGradientLayer *_bgGradient;
    UIView *_groundShadowView;
    UIImageView *_portraitView;
    UIActivityIndicatorView *_spinner;
    NSString *_activeKey;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.clipsToBounds = YES;

        _bgGradient = [CAGradientLayer layer];
        _bgGradient.colors = @[
            (id)[UIColor colorWithRed:0.922 green:0.902 blue:0.858 alpha:1.0].CGColor,
            (id)[UIColor colorWithRed:0.855 green:0.824 blue:0.768 alpha:1.0].CGColor,
        ];
        _bgGradient.startPoint = CGPointMake(0.5, 0.0);
        _bgGradient.endPoint = CGPointMake(0.5, 1.0);
        [self.layer addSublayer:_bgGradient];

        // Subtle grounded elliptical contact shadow underneath the 3D bottle portrait
        _groundShadowView = [[UIView alloc] init];
        _groundShadowView.backgroundColor = [UIColor colorWithRed:0.20 green:0.16 blue:0.12 alpha:0.12];
        _groundShadowView.layer.shadowColor = [UIColor colorWithRed:0.20 green:0.16 blue:0.12 alpha:1.0].CGColor;
        _groundShadowView.layer.shadowOpacity = 0.25f;
        _groundShadowView.layer.shadowRadius = 6.0;
        _groundShadowView.layer.shadowOffset = CGSizeZero;
        _groundShadowView.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_groundShadowView];

        _portraitView = [[UIImageView alloc] init];
        _portraitView.contentMode = UIViewContentModeScaleAspectFill;
        _portraitView.backgroundColor = [UIColor clearColor];
        _portraitView.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_portraitView];

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color = [EBLabTheme inkMuted];
        _spinner.hidesWhenStopped = YES;
        _spinner.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_spinner];

        [NSLayoutConstraint activateConstraints:@[
            [_groundShadowView.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_groundShadowView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10],
            [_groundShadowView.widthAnchor constraintEqualToAnchor:self.widthAnchor multiplier:0.48],
            [_groundShadowView.heightAnchor constraintEqualToConstant:10.0],

            [_portraitView.topAnchor constraintEqualToAnchor:self.topAnchor],
            [_portraitView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
            [_portraitView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_portraitView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],

            [_spinner.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_spinner.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        ]];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _bgGradient.frame = self.bounds;
    _groundShadowView.layer.cornerRadius = _groundShadowView.bounds.size.height * 0.5;
}

- (void)configureWithItem:(EBShelfBottleItem *)item {
    NSString *key = [EBShelfPortraitCache cacheKeyForItem:item];
    _activeKey = key;

    UIImage *cached = [[EBShelfPortraitCache sharedCache] cachedPortraitForKey:key];
    if (cached) {
        [_spinner stopAnimating];
        _portraitView.image = cached;
        _portraitView.alpha = 1.0;
        _groundShadowView.hidden = YES;
        return;
    }

    _portraitView.image = nil;
    _portraitView.alpha = 0.0;
    _groundShadowView.hidden = YES;
    [_spinner startAnimating];

    __weak typeof(self) weakSelf = self;
    [[EBShelfPortraitCache sharedCache] requestPortraitForItem:item key:key completion:^(UIImage *image) {
        EBShelfCardStageView *strongSelf = weakSelf;
        if (!strongSelf || ![strongSelf->_activeKey isEqualToString:key]) { return; }
        [strongSelf->_spinner stopAnimating];
        if (image) {
            strongSelf->_portraitView.image = image;
            strongSelf->_groundShadowView.hidden = YES;
            [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
                strongSelf->_portraitView.alpha = 1.0;
            } completion:nil];
        }
    }];
}

@end

@interface EBShelfGalleryCell : UICollectionViewCell
- (void)configureWithItem:(EBShelfBottleItem *)item;
@end

@implementation EBShelfGalleryCell {
    UIView *_shadowHost;
    UIView *_cardView;
    EBShelfCardStageView *_stageView;
    UIView *_statusPill;
    UIView *_statusDot;
    UILabel *_statusTextLabel;
    UILabel *_badgeLabel;
    UILabel *_nameLabel;
    UILabel *_metaLabel;
    UILabel *_speciesLabel;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        [self setupCard];
    }
    return self;
}

- (void)setupCard {
    _shadowHost = [[UIView alloc] init];
    _shadowHost.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _shadowHost.layer.shadowOpacity = 0.07f;
    _shadowHost.layer.shadowRadius = 12.0;
    _shadowHost.layer.shadowOffset = CGSizeMake(0, 5);
    _shadowHost.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_shadowHost];

    _cardView = [[UIView alloc] init];
    _cardView.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.98];
    _cardView.layer.cornerRadius = 18.0;
    _cardView.layer.cornerCurve = kCACornerCurveContinuous;
    _cardView.layer.borderWidth = 0.5;
    _cardView.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _cardView.clipsToBounds = YES;
    _cardView.translatesAutoresizingMaskIntoConstraints = NO;
    [_shadowHost addSubview:_cardView];

    _stageView = [[EBShelfCardStageView alloc] init];
    _stageView.translatesAutoresizingMaskIntoConstraints = NO;
    [_cardView addSubview:_stageView];

    _statusPill = [[UIView alloc] init];
    _statusPill.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.88];
    _statusPill.layer.cornerRadius = 10.0; // Concentric with card 18pt radius - 8pt inset
    _statusPill.layer.cornerCurve = kCACornerCurveContinuous;
    _statusPill.layer.borderWidth = 0.5;
    _statusPill.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _statusPill.translatesAutoresizingMaskIntoConstraints = NO;
    [_stageView addSubview:_statusPill];

    _statusDot = [[UIView alloc] init];
    _statusDot.layer.cornerRadius = 3.0;
    _statusDot.translatesAutoresizingMaskIntoConstraints = NO;
    [_statusDot.widthAnchor constraintEqualToConstant:6.0].active = YES;
    [_statusDot.heightAnchor constraintEqualToConstant:6.0].active = YES;

    _statusTextLabel = [[UILabel alloc] init];
    _statusTextLabel.font = [EBLabTheme bodyMediumFontOfSize:10.0];
    _statusTextLabel.textColor = [EBLabTheme inkPrimary];

    UIStackView *pillRow = [[UIStackView alloc] initWithArrangedSubviews:@[_statusDot, _statusTextLabel]];
    pillRow.axis = UILayoutConstraintAxisHorizontal;
    pillRow.spacing = 4.0;
    pillRow.alignment = UIStackViewAlignmentCenter;
    pillRow.translatesAutoresizingMaskIntoConstraints = NO;
    [_statusPill addSubview:pillRow];

    _badgeLabel = [[UILabel alloc] init];
    _badgeLabel.font = [EBLabTheme monoMetricFontOfSize:10.0 weight:UIFontWeightSemibold];
    _badgeLabel.textColor = [EBLabTheme mossAccent];
    _badgeLabel.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.90];
    _badgeLabel.textAlignment = NSTextAlignmentCenter;
    _badgeLabel.layer.cornerRadius = 10.0; // Concentric with card 18pt radius - 8pt inset
    _badgeLabel.layer.cornerCurve = kCACornerCurveContinuous;
    _badgeLabel.layer.borderWidth = 0.5;
    _badgeLabel.layer.borderColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.25].CGColor;
    _badgeLabel.layer.masksToBounds = YES;
    _badgeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [_stageView addSubview:_badgeLabel];

    UIView *divider = [[UIView alloc] init];
    divider.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.08]; // Neutral pure-black 8% portrait outline
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    [_cardView addSubview:divider];

    UIView *captionBox = [[UIView alloc] init];
    captionBox.backgroundColor = [UIColor clearColor];
    captionBox.translatesAutoresizingMaskIntoConstraints = NO;
    [_cardView addSubview:captionBox];

    _nameLabel = [[UILabel alloc] init];
    _nameLabel.font = [EBLabTheme serifTitleFontOfSize:15.0];
    _nameLabel.textColor = [EBLabTheme inkPrimary];
    _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    _metaLabel = [[UILabel alloc] init];
    _metaLabel.font = [EBLabTheme monoMetricFontOfSize:11.0 weight:UIFontWeightRegular];
    _metaLabel.textColor = [EBLabTheme inkMuted];
    _metaLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    _speciesLabel = [[UILabel alloc] init];
    _speciesLabel.font = [EBLabTheme bodyFontOfSize:10.5];
    _speciesLabel.textColor = [EBLabTheme mossAccent];
    _speciesLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[_nameLabel, _metaLabel, _speciesLabel]];
    textStack.axis = UILayoutConstraintAxisVertical;
    textStack.spacing = 2.0;
    textStack.translatesAutoresizingMaskIntoConstraints = NO;
    [captionBox addSubview:textStack];

    [NSLayoutConstraint activateConstraints:@[
        [_shadowHost.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
        [_shadowHost.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor],
        [_shadowHost.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
        [_shadowHost.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],

        [_cardView.topAnchor constraintEqualToAnchor:_shadowHost.topAnchor],
        [_cardView.bottomAnchor constraintEqualToAnchor:_shadowHost.bottomAnchor],
        [_cardView.leadingAnchor constraintEqualToAnchor:_shadowHost.leadingAnchor],
        [_cardView.trailingAnchor constraintEqualToAnchor:_shadowHost.trailingAnchor],

        [_stageView.topAnchor constraintEqualToAnchor:_cardView.topAnchor],
        [_stageView.leadingAnchor constraintEqualToAnchor:_cardView.leadingAnchor],
        [_stageView.trailingAnchor constraintEqualToAnchor:_cardView.trailingAnchor],
        [_stageView.heightAnchor constraintEqualToAnchor:_cardView.heightAnchor multiplier:0.68],

        [_statusPill.topAnchor constraintEqualToAnchor:_stageView.topAnchor constant:8],
        [_statusPill.leadingAnchor constraintEqualToAnchor:_stageView.leadingAnchor constant:8],
        [_statusPill.heightAnchor constraintEqualToConstant:18.0],
        [pillRow.topAnchor constraintEqualToAnchor:_statusPill.topAnchor constant:2],
        [pillRow.bottomAnchor constraintEqualToAnchor:_statusPill.bottomAnchor constant:-2],
        [pillRow.leadingAnchor constraintEqualToAnchor:_statusPill.leadingAnchor constant:6],
        [pillRow.trailingAnchor constraintEqualToAnchor:_statusPill.trailingAnchor constant:-7],

        [_badgeLabel.topAnchor constraintEqualToAnchor:_stageView.topAnchor constant:8],
        [_badgeLabel.trailingAnchor constraintEqualToAnchor:_stageView.trailingAnchor constant:-8],
        [_badgeLabel.heightAnchor constraintEqualToConstant:18.0],

        [divider.topAnchor constraintEqualToAnchor:_stageView.bottomAnchor],
        [divider.leadingAnchor constraintEqualToAnchor:_cardView.leadingAnchor],
        [divider.trailingAnchor constraintEqualToAnchor:_cardView.trailingAnchor],
        [divider.heightAnchor constraintEqualToConstant:0.5],

        [captionBox.topAnchor constraintEqualToAnchor:divider.bottomAnchor],
        [captionBox.bottomAnchor constraintEqualToAnchor:_cardView.bottomAnchor],
        [captionBox.leadingAnchor constraintEqualToAnchor:_cardView.leadingAnchor],
        [captionBox.trailingAnchor constraintEqualToAnchor:_cardView.trailingAnchor],

        [textStack.centerYAnchor constraintEqualToAnchor:captionBox.centerYAnchor],
        [textStack.leadingAnchor constraintEqualToAnchor:captionBox.leadingAnchor constant:11],
        [textStack.trailingAnchor constraintEqualToAnchor:captionBox.trailingAnchor constant:-11],
    ]];
}

- (void)configureWithItem:(EBShelfBottleItem *)item {
    _nameLabel.text = item.name ?: @"标本瓶";
    _metaLabel.text = [NSString stringWithFormat:@"第 %.1f 天 · %.1fL · 1:1", item.survivalDays, item.volumeL];

    UIColor *dotColor = [EBLabTheme mossAccent];
    NSString *statusTitle = @"稳态";
    if (item.status == EBBottleStatusWarning) {
        dotColor = [EBLabTheme amberWarn];
        statusTitle = @"预警";
    } else if (item.status == EBBottleStatusEndangered) {
        dotColor = [EBLabTheme rustDanger];
        statusTitle = @"濒危";
    } else if (item.status == EBBottleStatusCollapsed) {
        dotColor = [EBLabTheme rustDanger];
        statusTitle = @"崩溃";
    }
    _statusDot.backgroundColor = dotColor;
    _statusTextLabel.text = statusTitle;

    if (item.generation > 0) {
        _badgeLabel.hidden = NO;
        _badgeLabel.text = [NSString stringWithFormat:@" F%ld ", (long)item.generation];
    } else if (item.isPureSealed && item.survivalDays >= 7.0) {
        _badgeLabel.hidden = NO;
        _badgeLabel.text = @" 纯密闭 ";
    } else {
        _badgeLabel.hidden = YES;
    }

    NSMutableArray<NSString *> *speciesNames = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (EBShelfPlantOption *opt in item.plantOptions) {
        if (opt.plantName.length > 0 && ![seen containsObject:opt.plantName]) {
            [seen addObject:opt.plantName];
            [speciesNames addObject:opt.plantName];
        }
    }
    if (speciesNames.count == 0) {
        _speciesLabel.text = @"空白玻璃微生态";
        _speciesLabel.textColor = [EBLabTheme inkMuted];
    } else {
        NSArray<NSString *> *shown = (speciesNames.count > 3)
            ? [speciesNames subarrayWithRange:NSMakeRange(0, 3)]
            : speciesNames;
        NSString *joined = [shown componentsJoinedByString:@" · "];
        _speciesLabel.text = (speciesNames.count > 3) ? [joined stringByAppendingString:@" …"] : joined;
        _speciesLabel.textColor = [EBLabTheme mossAccent];
    }

    [_stageView configureWithItem:item];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGRectIsEmpty(_shadowHost.bounds)) {
        _shadowHost.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_shadowHost.bounds cornerRadius:18.0].CGPath;
    }
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:0.15
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
        if (reduceMotion) {
            self->_cardView.alpha = highlighted ? 0.85 : 1.0;
        } else {
            self->_shadowHost.transform = highlighted ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity;
        }
    } completion:nil];
}

@end

@interface EBShelfViewController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@end

@implementation EBShelfViewController {
    EBShelfViewModel *_vm;
    __weak id<EBNavigationCoordinating> _coordinator;

    UIView *_inventoryCard;
    UILabel *_inventoryBanner;
    UICollectionView *_collectionView;
    UIView *_emptyStateView;
}

- (instancetype)initWithViewModel:(EBShelfViewModel *)viewModel
                      coordinator:(id<EBNavigationCoordinating>)coordinator {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _vm = viewModel;
        _coordinator = coordinator;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"标本架";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    [EBLabTheme applyPaperBackgroundToView:self.view];

    [self setupViews];

    __weak typeof(self) weakSelf = self;
    _vm.onUpdate = ^{ [weakSelf reloadUI]; };
    [self reloadUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_vm reload];
}

- (void)setupViews {
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;

    _inventoryCard = [[UIView alloc] init];
    _inventoryCard.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.86];
    _inventoryCard.layer.cornerRadius = [EBLabTheme radiusMedium];
    _inventoryCard.layer.cornerCurve = kCACornerCurveContinuous;
    _inventoryCard.layer.borderWidth = 0.5;
    _inventoryCard.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _inventoryCard.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_inventoryCard];

    UIImageSymbolConfiguration *leafCfg = [UIImageSymbolConfiguration configurationWithPointSize:14.0 weight:UIImageSymbolWeightMedium];
    UIImageView *leafIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"leaf" withConfiguration:leafCfg]];
    leafIcon.tintColor = [EBLabTheme mossAccent];
    leafIcon.contentMode = UIViewContentModeScaleAspectFit;
    leafIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [leafIcon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [leafIcon setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [leafIcon.widthAnchor constraintEqualToConstant:18.0].active = YES;
    [leafIcon.heightAnchor constraintEqualToConstant:18.0].active = YES;

    _inventoryBanner = [[UILabel alloc] init];
    _inventoryBanner.font = [EBLabTheme bodyFontOfSize:12.0];
    _inventoryBanner.textColor = [EBLabTheme inkSecondary];
    _inventoryBanner.numberOfLines = 2;
    [_inventoryBanner setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *bannerRow = [[UIStackView alloc] initWithArrangedSubviews:@[leafIcon, _inventoryBanner]];
    bannerRow.axis = UILayoutConstraintAxisHorizontal;
    bannerRow.spacing = 8.0;
    bannerRow.alignment = UIStackViewAlignmentCenter;
    bannerRow.translatesAutoresizingMaskIntoConstraints = NO;
    [_inventoryCard addSubview:bannerRow];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 12.0;
    layout.minimumLineSpacing = 14.0;
    layout.sectionInset = UIEdgeInsetsMake(10.0, 16.0, 24.0, 16.0);

    _collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    _collectionView.backgroundColor = [UIColor clearColor];
    _collectionView.alwaysBounceVertical = YES;
    _collectionView.dataSource = self;
    _collectionView.delegate = self;
    [_collectionView registerClass:[EBShelfGalleryCell class] forCellWithReuseIdentifier:@"shelfGalleryCell"];
    _collectionView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_collectionView];

    _emptyStateView = [[UIView alloc] init];
    _emptyStateView.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.90];
    _emptyStateView.layer.cornerRadius = [EBLabTheme radiusLarge];
    _emptyStateView.layer.cornerCurve = kCACornerCurveContinuous;
    _emptyStateView.layer.borderWidth = 0.5;
    _emptyStateView.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _emptyStateView.hidden = YES;
    _emptyStateView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_emptyStateView];

    UIImageSymbolConfiguration *iconCfg = [UIImageSymbolConfiguration configurationWithPointSize:32.0 weight:UIImageSymbolWeightLight];
    UIImageView *emptyIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"archivebox" withConfiguration:iconCfg]];
    emptyIcon.tintColor = [[EBLabTheme inkMuted] colorWithAlphaComponent:0.55];
    emptyIcon.contentMode = UIViewContentModeScaleAspectFit;

    UILabel *emptyTitle = [[UILabel alloc] init];
    emptyTitle.font = [EBLabTheme serifTitleFontOfSize:18.0];
    emptyTitle.textColor = [EBLabTheme inkPrimary];
    emptyTitle.textAlignment = NSTextAlignmentCenter;
    emptyTitle.text = @"标本架尚空";

    NSString *desc = @"瓶子在实验桌上稳定存活满 7 天后，即可移上标本架长期 1:1 陈列；点开标本卡片可进入观察并采集插穗。";
    NSMutableAttributedString *attr = [[EBLabTheme attributedBodyText:desc
                                                             fontSize:13.0
                                                                color:[EBLabTheme inkSecondary]
                                                          lineSpacing:4.5] mutableCopy];
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = 4.5;
    ps.alignment = NSTextAlignmentCenter;
    [attr addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, attr.length)];

    UILabel *emptyBody = [[UILabel alloc] init];
    emptyBody.numberOfLines = 0;
    emptyBody.attributedText = attr;

    UIStackView *emptyStack = [[UIStackView alloc] initWithArrangedSubviews:@[emptyIcon, emptyTitle, emptyBody]];
    emptyStack.axis = UILayoutConstraintAxisVertical;
    emptyStack.alignment = UIStackViewAlignmentCenter;
    emptyStack.spacing = 10.0;
    emptyStack.translatesAutoresizingMaskIntoConstraints = NO;
    [_emptyStateView addSubview:emptyStack];

    [NSLayoutConstraint activateConstraints:@[
        [_inventoryCard.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [_inventoryCard.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [_inventoryCard.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],

        [bannerRow.topAnchor constraintEqualToAnchor:_inventoryCard.topAnchor constant:9],
        [bannerRow.bottomAnchor constraintEqualToAnchor:_inventoryCard.bottomAnchor constant:-9],
        [bannerRow.leadingAnchor constraintEqualToAnchor:_inventoryCard.leadingAnchor constant:12],
        [bannerRow.trailingAnchor constraintEqualToAnchor:_inventoryCard.trailingAnchor constant:-12],

        [_collectionView.topAnchor constraintEqualToAnchor:_inventoryCard.bottomAnchor constant:4],
        [_collectionView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_collectionView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_collectionView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],

        [_emptyStateView.centerYAnchor constraintEqualToAnchor:_collectionView.centerYAnchor constant:-20],
        [_emptyStateView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
        [_emptyStateView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24],

        [emptyStack.topAnchor constraintEqualToAnchor:_emptyStateView.topAnchor constant:26],
        [emptyStack.bottomAnchor constraintEqualToAnchor:_emptyStateView.bottomAnchor constant:-26],
        [emptyStack.leadingAnchor constraintEqualToAnchor:_emptyStateView.leadingAnchor constant:20],
        [emptyStack.trailingAnchor constraintEqualToAnchor:_emptyStateView.trailingAnchor constant:-20],
    ]];
}

- (void)reloadUI {
    _inventoryBanner.text = _vm.cuttingInventorySummary;
    BOOL empty = (_vm.items.count == 0);
    _emptyStateView.hidden = !empty;
    _collectionView.hidden = empty;
    [_collectionView reloadData];
}

#pragma mark - UICollectionViewDataSource & Delegate

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return (NSInteger)_vm.items.count;
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    EBShelfGalleryCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"shelfGalleryCell" forIndexPath:indexPath];
    [cell configureWithItem:_vm.items[indexPath.item]];
    return cell;
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                  layout:(UICollectionViewLayout *)collectionViewLayout
  sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat w = collectionView.bounds.size.width;
    if (w < 1.0) { w = 375.0; }
    CGFloat cardW = floor((w - 16.0 * 2.0 - 12.0) * 0.5);
    CGFloat cardH = round(cardW * 1.40);
    return CGSizeMake(cardW, cardH);
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.item >= (NSInteger)_vm.items.count) { return; }
    [_coordinator openDetailForBottleID:_vm.items[indexPath.item].bottleID];
}

@end
