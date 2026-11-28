#import "EBShelfViewController.h"
#import "EBLabTheme.h"
#import <QuartzCore/QuartzCore.h>

@interface EBShelfSpecimenCardCell : UITableViewCell
@property (nonatomic, readonly, strong) UIButton *harvestButton;
- (void)configureWithItem:(EBShelfBottleItem *)item rowIndex:(NSInteger)rowIndex;
@end

@implementation EBShelfSpecimenCardCell {
    UIView *_shadowHost;
    UIView *_cardView;
    UILabel *_nameLabel;
    UIView *_statusPill;
    UILabel *_metricsLabel;
    UIButton *_harvestButton;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        [self setupCard];
    }
    return self;
}

- (void)setupCard {
    _shadowHost = [[UIView alloc] init];
    _shadowHost.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    _shadowHost.layer.shadowOpacity = 0.05f;
    _shadowHost.layer.shadowRadius = 10.0;
    _shadowHost.layer.shadowOffset = CGSizeMake(0, 4);
    _shadowHost.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_shadowHost];

    _cardView = [[UIView alloc] init];
    _cardView.backgroundColor = [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.95];
    _cardView.layer.cornerRadius = 18.0;
    _cardView.layer.cornerCurve = kCACornerCurveContinuous;
    _cardView.layer.borderWidth = 0.5;
    _cardView.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _cardView.clipsToBounds = YES;
    _cardView.translatesAutoresizingMaskIntoConstraints = NO;
    [_shadowHost addSubview:_cardView];

    _nameLabel = [[UILabel alloc] init];
    _nameLabel.font = [EBLabTheme serifTitleFontOfSize:18.0];
    _nameLabel.textColor = [EBLabTheme inkPrimary];
    _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_nameLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _statusPill = [EBLabTheme statusPillView];
    [EBLabTheme updateStatusPill:_statusPill text:@"1:1 实时" color:[EBLabTheme mossAccent]];
    [_statusPill setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_statusPill setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIView *spacer = [[UIView alloc] init];
    [spacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[_nameLabel, spacer, _statusPill]];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.spacing = 8.0;
    topRow.alignment = UIStackViewAlignmentCenter;

    _metricsLabel = [[UILabel alloc] init];
    _metricsLabel.font = [EBLabTheme monoMetricFontOfSize:12.5 weight:UIFontWeightRegular];
    _metricsLabel.textColor = [EBLabTheme inkSecondary];
    _metricsLabel.numberOfLines = 1;

    UIView *divider = [[UIView alloc] init];
    divider.backgroundColor = [EBLabTheme hairlineColor];
    [divider.heightAnchor constraintEqualToConstant:0.5].active = YES;

    UILabel *hintLbl = [[UILabel alloc] init];
    hintLbl.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    hintLbl.textColor = [EBLabTheme inkMuted];
    hintLbl.text = @"进入观察";

    UIImageSymbolConfiguration *chevCfg = [UIImageSymbolConfiguration configurationWithPointSize:12.0 weight:UIImageSymbolWeightSemibold];
    UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chevCfg]];
    chev.tintColor = [EBLabTheme inkMuted];

    UIStackView *enterHint = [[UIStackView alloc] initWithArrangedSubviews:@[hintLbl, chev]];
    enterHint.axis = UILayoutConstraintAxisHorizontal;
    enterHint.spacing = 4.0;
    enterHint.alignment = UIStackViewAlignmentCenter;

    _harvestButton = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *cutCfg = [UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightMedium];
    [_harvestButton setImage:[UIImage systemImageNamed:@"scissors" withConfiguration:cutCfg] forState:UIControlStateNormal];
    [_harvestButton setTitle:@"采插穗" forState:UIControlStateNormal];
    _harvestButton.titleLabel.font = [EBLabTheme bodyMediumFontOfSize:13.0];
    [_harvestButton setTitleColor:[EBLabTheme inkPrimary] forState:UIControlStateNormal];
    _harvestButton.tintColor = [EBLabTheme mossAccent];
    _harvestButton.backgroundColor = [[EBLabTheme paperColor] colorWithAlphaComponent:0.90];
    _harvestButton.layer.cornerRadius = 10.0;
    _harvestButton.layer.cornerCurve = kCACornerCurveContinuous;
    _harvestButton.layer.borderWidth = 0.5;
    _harvestButton.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _harvestButton.contentEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 12);
    _harvestButton.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
    [_harvestButton.heightAnchor constraintEqualToConstant:38.0].active = YES;
    [EBLabTheme attachPressFeedbackToButton:_harvestButton];

    UIView *bottomSpacer = [[UIView alloc] init];
    [bottomSpacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *bottomRow = [[UIStackView alloc] initWithArrangedSubviews:@[enterHint, bottomSpacer, _harvestButton]];
    bottomRow.axis = UILayoutConstraintAxisHorizontal;
    bottomRow.alignment = UIStackViewAlignmentCenter;
    bottomRow.spacing = 8.0;

    UIStackView *root = [[UIStackView alloc] initWithArrangedSubviews:@[topRow, _metricsLabel, divider, bottomRow]];
    root.axis = UILayoutConstraintAxisVertical;
    root.spacing = 10.0;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [_cardView addSubview:root];

    [NSLayoutConstraint activateConstraints:@[
        [_shadowHost.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:6],
        [_shadowHost.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-6],
        [_shadowHost.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [_shadowHost.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],

        [_cardView.topAnchor constraintEqualToAnchor:_shadowHost.topAnchor],
        [_cardView.bottomAnchor constraintEqualToAnchor:_shadowHost.bottomAnchor],
        [_cardView.leadingAnchor constraintEqualToAnchor:_shadowHost.leadingAnchor],
        [_cardView.trailingAnchor constraintEqualToAnchor:_shadowHost.trailingAnchor],

        [root.topAnchor constraintEqualToAnchor:_cardView.topAnchor constant:14],
        [root.bottomAnchor constraintEqualToAnchor:_cardView.bottomAnchor constant:-12],
        [root.leadingAnchor constraintEqualToAnchor:_cardView.leadingAnchor constant:16],
        [root.trailingAnchor constraintEqualToAnchor:_cardView.trailingAnchor constant:-16],
    ]];
}

- (void)configureWithItem:(EBShelfBottleItem *)item rowIndex:(NSInteger)rowIndex {
    _nameLabel.text = item.name;
    NSInteger eligibleCount = 0;
    for (EBShelfPlantOption *opt in item.plantOptions) {
        if (opt.eligibleForHarvest) { eligibleCount++; }
    }
    _metricsLabel.text = [NSString stringWithFormat:@"已存活 %.1f 模拟天 · 可采植株 %ld 株",
                          item.survivalDays, (long)eligibleCount];
    _harvestButton.tag = rowIndex;
    _harvestButton.enabled = (eligibleCount > 0);
    _harvestButton.alpha = (eligibleCount > 0) ? 1.0 : 0.42;
}

- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    [super setHighlighted:highlighted animated:animated];
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    void (^apply)(void) = ^{
        if (reduceMotion) {
            self->_cardView.alpha = highlighted ? 0.85 : 1.0;
        } else {
            self->_shadowHost.transform = highlighted ? CGAffineTransformMakeScale(0.985, 0.985) : CGAffineTransformIdentity;
        }
    };
    if (animated) {
        [UIView animateWithDuration:0.16 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:apply completion:nil];
    } else {
        apply();
    }
}

@end

@implementation EBShelfViewController {
    EBShelfViewModel *_vm;
    __weak id<EBNavigationCoordinating> _coordinator;
    UIView *_headerContainer;
    UILabel *_inventoryBanner;
    CGFloat _lastHeaderLayoutWidth;
}

- (instancetype)initWithViewModel:(EBShelfViewModel *)viewModel
                      coordinator:(id<EBNavigationCoordinating>)coordinator {
    self = [super initWithStyle:UITableViewStylePlain];
    if (self) {
        _vm = viewModel;
        _coordinator = coordinator;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"标本架 · 长期陈列";
    [EBLabTheme applyPaperBackgroundToView:self.tableView];
    [EBLabTheme configureNavigationBarAppearance:self.navigationController.navigationBar];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.contentInset = UIEdgeInsetsMake(10, 0, 20, 0);
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 148.0;

    [self setupInventoryHeader];

    __weak typeof(self) weakSelf = self;
    _vm.onUpdate = ^{ [weakSelf reloadUI]; };
    [self reloadUI];
}

- (void)setupInventoryHeader {
    _headerContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 375, 84)];
    _headerContainer.backgroundColor = [UIColor clearColor];

    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.08];
    card.layer.cornerRadius = 16.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.22].CGColor;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [_headerContainer addSubview:card];

    UIImageSymbolConfiguration *leafCfg = [UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightMedium];
    UIImageView *leafIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"leaf" withConfiguration:leafCfg]];
    leafIcon.tintColor = [EBLabTheme mossAccent];
    [leafIcon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.font = [EBLabTheme bodyMediumFontOfSize:12.0];
    titleLbl.textColor = [EBLabTheme inkMuted];
    titleLbl.text = @"插穗与孢子库存";

    UIStackView *titleRow = [[UIStackView alloc] initWithArrangedSubviews:@[leafIcon, titleLbl]];
    titleRow.axis = UILayoutConstraintAxisHorizontal;
    titleRow.spacing = 6.0;
    titleRow.alignment = UIStackViewAlignmentCenter;

    _inventoryBanner = [[UILabel alloc] init];
    _inventoryBanner.font = [EBLabTheme monoMetricFontOfSize:13.0 weight:UIFontWeightMedium];
    _inventoryBanner.textColor = [EBLabTheme mossAccent];
    _inventoryBanner.numberOfLines = 0;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[titleRow, _inventoryBanner]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 4.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:_headerContainer.topAnchor constant:2],
        [card.bottomAnchor constraintEqualToAnchor:_headerContainer.bottomAnchor constant:-8],
        [card.leadingAnchor constraintEqualToAnchor:_headerContainer.leadingAnchor constant:16],
        [card.trailingAnchor constraintEqualToAnchor:_headerContainer.trailingAnchor constant:-16],

        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
    ]];
    self.tableView.tableHeaderView = _headerContainer;
}

- (void)layoutTableHeaderView {
    if (!_headerContainer) { return; }
    CGFloat w = self.tableView.bounds.size.width;
    if (w < 1.0) { w = 375.0; }
    _headerContainer.frame = CGRectMake(0, 0, w, 10);
    CGSize target = CGSizeMake(w, UILayoutFittingCompressedSize.height);
    CGSize fit = [_headerContainer systemLayoutSizeFittingSize:target
                                 withHorizontalFittingPriority:UILayoutPriorityRequired
                                       verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    if (fabs(_headerContainer.frame.size.height - fit.height) > 0.5 || fabs(_headerContainer.frame.size.width - w) > 0.5) {
        _headerContainer.frame = CGRectMake(0, 0, w, fit.height);
        self.tableView.tableHeaderView = _headerContainer;
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.tableView.bounds.size.width;
    if (w > 1.0 && fabs(w - _lastHeaderLayoutWidth) > 0.5) {
        _lastHeaderLayoutWidth = w;
        [self layoutTableHeaderView];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_vm reload];
}

- (void)reloadUI {
    _inventoryBanner.text = _vm.cuttingInventorySummary;
    [self layoutTableHeaderView];
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX(1, _vm.items.count);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_vm.items.count == 0) {
        UITableViewCell *empty = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        empty.backgroundColor = [UIColor clearColor];
        empty.contentView.backgroundColor = [UIColor clearColor];
        empty.selectionStyle = UITableViewCellSelectionStyleNone;

        UIView *card = [[UIView alloc] init];
        card.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.72];
        card.layer.cornerRadius = 20.0;
        card.layer.cornerCurve = kCACornerCurveContinuous;
        card.layer.borderWidth = 0.5;
        card.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
        card.translatesAutoresizingMaskIntoConstraints = NO;
        [empty.contentView addSubview:card];

        UIImageSymbolConfiguration *iconCfg = [UIImageSymbolConfiguration configurationWithPointSize:30.0 weight:UIImageSymbolWeightLight];
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"archivebox" withConfiguration:iconCfg]];
        icon.tintColor = [[EBLabTheme inkMuted] colorWithAlphaComponent:0.55];
        icon.contentMode = UIViewContentModeScaleAspectFit;

        UILabel *titleLbl = [[UILabel alloc] init];
        titleLbl.font = [EBLabTheme serifTitleFontOfSize:18.0];
        titleLbl.textColor = [EBLabTheme inkPrimary];
        titleLbl.textAlignment = NSTextAlignmentCenter;
        titleLbl.text = @"标本架尚空";

        NSString *desc = @"瓶子在实验桌上稳定存活满 7 天后，即可移上架子以 1:1 实时速度长期演化并采集插穗。";
        NSMutableAttributedString *attr = [[EBLabTheme attributedBodyText:desc
                                                                 fontSize:13.5
                                                                    color:[EBLabTheme inkSecondary]
                                                              lineSpacing:4.5] mutableCopy];
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.lineSpacing = 4.5;
        ps.alignment = NSTextAlignmentCenter;
        ps.lineBreakStrategy = NSLineBreakStrategyStandard;
        [attr addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, attr.length)];

        UILabel *bodyLbl = [[UILabel alloc] init];
        bodyLbl.numberOfLines = 0;
        bodyLbl.attributedText = attr;

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[icon, titleLbl, bodyLbl]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 10.0;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:stack];

        [NSLayoutConstraint activateConstraints:@[
            [card.topAnchor constraintEqualToAnchor:empty.contentView.topAnchor constant:16],
            [card.bottomAnchor constraintEqualToAnchor:empty.contentView.bottomAnchor constant:-16],
            [card.leadingAnchor constraintEqualToAnchor:empty.contentView.leadingAnchor constant:16],
            [card.trailingAnchor constraintEqualToAnchor:empty.contentView.trailingAnchor constant:-16],

            [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:28],
            [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-28],
            [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:22],
            [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-22],
        ]];
        return empty;
    }

    static NSString *reuse = @"shelfCardCell";
    EBShelfSpecimenCardCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) {
        cell = [[EBShelfSpecimenCardCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuse];
        [cell.harvestButton addTarget:self action:@selector(onTapHarvestButton:) forControlEvents:UIControlEventTouchUpInside];
    }
    [cell configureWithItem:_vm.items[indexPath.row] rowIndex:indexPath.row];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)_vm.items.count) { return; }
    [_coordinator openDetailForBottleID:_vm.items[indexPath.row].bottleID];
}

- (void)onTapHarvestButton:(UIButton *)sender {
    if (sender.tag < 0 || sender.tag >= (NSInteger)_vm.items.count) { return; }
    EBShelfBottleItem *item = _vm.items[sender.tag];

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"采集插穗 / 孢子"
                                                                   message:@"采摘会带走该植株约 25% 的叶茎碳并短暂影响健康度（8%），也会扰动该瓶原本的碳氮平衡。"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (EBShelfPlantOption *opt in item.plantOptions) {
        if (!opt.eligibleForHarvest) { continue; }
        NSString *t = [NSString stringWithFormat:@"%@（%@）", opt.plantName, opt.biomassSummary];
        [sheet addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSError *err = nil;
            if ([self->_vm harvestCuttingFromBottleID:item.bottleID plantIndex:opt.plantIndex error:&err]) {
                [EBLabTheme animateStampInView:self->_inventoryBanner];
            } else if (err) {
                UIAlertController *errAc = [UIAlertController alertControllerWithTitle:@"无法采集"
                                                                              message:err.localizedDescription
                                                                       preferredStyle:UIAlertControllerStyleAlert];
                [errAc addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
                [self presentViewController:errAc animated:YES completion:nil];
            }
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [EBLabTheme configurePopoverForController:sheet sourceView:sender barButtonItem:nil];
    [self presentViewController:sheet animated:YES completion:nil];
}

@end
