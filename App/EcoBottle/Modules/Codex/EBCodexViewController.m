#import "EBCodexViewController.h"
#import "EBLabTheme.h"
#import "EBLabStickyNoteView.h"
#import <QuartzCore/QuartzCore.h>

@interface EBSpecimenPlateView : UIView
- (instancetype)initWithEntry:(EBCodexEntry *)entry;
@end

@implementation EBSpecimenPlateView {
    EBCodexEntry *_entry;
}

- (instancetype)initWithEntry:(EBCodexEntry *)entry {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _entry = entry;
        self.backgroundColor = [UIColor colorWithRed:0.973 green:0.961 blue:0.933 alpha:1.0]; // #F8F5EE archival plate
        self.layer.cornerRadius = 18.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
        self.clipsToBounds = YES;
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) { return; }

    // Fine herbarium double frame rule
    [[EBLabTheme hairlineColor] setStroke];
    CGContextSetLineWidth(ctx, 0.5);
    CGRect frame = CGRectInset(rect, 10, 10);
    CGContextStrokeRect(ctx, frame);

    NSString *codeStr = [NSString stringWithFormat:@"NO. %02ld", (long)_entry.code + 1];
    [codeStr drawAtPoint:CGPointMake(CGRectGetMinX(frame) + 8, CGRectGetMinY(frame) + 6) withAttributes:@{
        NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:10.0 weight:UIFontWeightMedium],
        NSForegroundColorAttributeName: [EBLabTheme inkMuted],
    }];

    NSString *stampStr = _entry.unlocked ? @"已收录" : @"未解锁";
    UIColor *stampCol = _entry.unlocked ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted];
    NSDictionary *stampAttrs = @{
        NSFontAttributeName: [EBLabTheme bodyMediumFontOfSize:10.5],
        NSForegroundColorAttributeName: stampCol,
    };
    CGSize stampSz = [stampStr sizeWithAttributes:stampAttrs];
    [stampStr drawAtPoint:CGPointMake(CGRectGetMaxX(frame) - stampSz.width - 8, CGRectGetMinY(frame) + 6)
           withAttributes:stampAttrs];

    CGPoint c = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect) + 6.0);
    UIColor *ink = _entry.unlocked ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted];
    [ink setStroke];
    [[ink colorWithAlphaComponent:(_entry.unlocked ? 0.14 : 0.08)] setFill];
    CGContextSetLineWidth(ctx, 1.5);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);

    if (_entry.isAnimal) {
        // Minimalist zoological springtail / isopod dorsal illustration
        for (int seg = -1; seg <= 1; ++seg) {
            UIBezierPath *body = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - 16 + seg * 18, c.y - 11, 24, 22)];
            [body fill];
            [body stroke];
        }
        for (int i = -1; i <= 1; ++i) {
            CGFloat x = c.x + i * 16.0;
            CGContextMoveToPoint(ctx, x, c.y - 11);
            CGContextAddQuadCurveToPoint(ctx, x - 4, c.y - 20, x - 10, c.y - 25);
            CGContextMoveToPoint(ctx, x, c.y + 11);
            CGContextAddQuadCurveToPoint(ctx, x - 4, c.y + 20, x - 10, c.y + 25);
        }
        // Antennae
        CGContextMoveToPoint(ctx, c.x + 24, c.y - 4);
        CGContextAddQuadCurveToPoint(ctx, c.x + 38, c.y - 12, c.x + 44, c.y - 18);
        CGContextMoveToPoint(ctx, c.x + 24, c.y + 4);
        CGContextAddQuadCurveToPoint(ctx, c.x + 38, c.y + 12, c.x + 44, c.y + 18);
        CGContextStrokePath(ctx);
    } else if (_entry.isMoss) {
        // Delicate bryophyte cushion sprigs
        UIBezierPath *mound = [UIBezierPath bezierPathWithArcCenter:CGPointMake(c.x, c.y + 30)
                                                             radius:44.0
                                                         startAngle:M_PI * 1.15
                                                           endAngle:M_PI * 1.85
                                                          clockwise:YES];
        [mound stroke];
        for (int s = -3; s <= 3; ++s) {
            CGFloat bx = c.x + s * 10.0;
            CGFloat by = c.y + 22.0 + fabs(s) * 2.0;
            CGFloat tipY = c.y - 26.0 + fabs(s) * 5.0;
            CGContextMoveToPoint(ctx, bx, by);
            CGContextAddQuadCurveToPoint(ctx, bx + s * 2.0, (by + tipY) * 0.5, bx + s * 3.5, tipY);
            for (int lv = 1; lv <= 3; ++lv) {
                CGFloat t = lv / 4.0;
                CGFloat ly = by + (tipY - by) * t;
                CGFloat lx = bx + s * 3.5 * t;
                CGContextMoveToPoint(ctx, lx, ly);
                CGContextAddLineToPoint(ctx, lx - 5.5, ly - 5.0);
                CGContextMoveToPoint(ctx, lx, ly);
                CGContextAddLineToPoint(ctx, lx + 5.5, ly - 5.0);
            }
        }
        CGContextStrokePath(ctx);
    } else {
        // Botanical leaf blade, petiole, midrib & lateral veins
        UIBezierPath *leaf = [UIBezierPath bezierPath];
        [leaf moveToPoint:CGPointMake(c.x, c.y + 42)];
        [leaf addQuadCurveToPoint:CGPointMake(c.x, c.y - 52) controlPoint:CGPointMake(c.x - 42, c.y - 8)];
        [leaf addQuadCurveToPoint:CGPointMake(c.x, c.y + 42) controlPoint:CGPointMake(c.x + 42, c.y - 8)];
        [leaf closePath];
        [leaf fill];
        [leaf stroke];

        CGContextMoveToPoint(ctx, c.x, c.y + 56);
        CGContextAddLineToPoint(ctx, c.x, c.y - 44);
        for (int v = -2; v <= 2; ++v) {
            CGFloat y = c.y + v * 13.0 - 4.0;
            CGFloat span = 18.0 - fabs(v) * 3.0;
            CGContextMoveToPoint(ctx, c.x, y + 4.0);
            CGContextAddQuadCurveToPoint(ctx, c.x - span * 0.5, y, c.x - span, y - 9.0);
            CGContextMoveToPoint(ctx, c.x, y + 4.0);
            CGContextAddQuadCurveToPoint(ctx, c.x + span * 0.5, y, c.x + span, y - 9.0);
        }
        CGContextStrokePath(ctx);
    }
}

@end

@interface EBCodexDetailViewController : UIViewController
- (instancetype)initWithEntry:(EBCodexEntry *)entry;
@end

@implementation EBCodexDetailViewController {
    EBCodexEntry *_entry;
}

- (instancetype)initWithEntry:(EBCodexEntry *)entry {
    self = [super initWithNibName:nil bundle:nil];
    if (self) { _entry = entry; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _entry.nameZH;
    [EBLabTheme applyPaperBackgroundToView:self.view];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    EBSpecimenPlateView *plate = [[EBSpecimenPlateView alloc] initWithEntry:_entry];
    plate.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *zhLbl = [[UILabel alloc] init];
    zhLbl.font = [EBLabTheme serifTitleFontOfSize:22.0];
    zhLbl.textColor = [EBLabTheme inkPrimary];
    zhLbl.text = _entry.nameZH;

    UILabel *latinLbl = [[UILabel alloc] init];
    latinLbl.font = [EBLabTheme handwrittenFontOfSize:14.5];
    latinLbl.textColor = [EBLabTheme inkSecondary];
    latinLbl.text = _entry.nameEN;

    UIView *catPill = [EBLabTheme statusPillView];
    [EBLabTheme updateStatusPill:catPill
                            text:_entry.categoryLabel
                           color:(_entry.unlocked ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted])];
    [catPill setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    NSMutableArray<UIView *> *badges = [NSMutableArray arrayWithObject:catPill];
    if (_entry.cuttingCount > 0) {
        UIView *cutPill = [EBLabTheme statusPillView];
        [EBLabTheme updateStatusPill:cutPill
                                text:[NSString stringWithFormat:@"插穗 %ld 份", (long)_entry.cuttingCount]
                               color:[EBLabTheme amberWarn]];
        [cutPill setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [badges addObject:cutPill];
    }
    UIView *badgeSpacer = [[UIView alloc] init];
    [badgeSpacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];
    [badges addObject:badgeSpacer];

    UIStackView *badgeRow = [[UIStackView alloc] initWithArrangedSubviews:badges];
    badgeRow.axis = UILayoutConstraintAxisHorizontal;
    badgeRow.spacing = 8.0;
    badgeRow.alignment = UIStackViewAlignmentCenter;

    UIStackView *headerStack = [[UIStackView alloc] initWithArrangedSubviews:@[zhLbl, latinLbl, badgeRow]];
    headerStack.axis = UILayoutConstraintAxisVertical;
    headerStack.spacing = 4.0;
    [headerStack setCustomSpacing:8.0 afterView:latinLbl];

    UIView *paramsCard = [[UIView alloc] init];
    paramsCard.backgroundColor = [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.92];
    paramsCard.layer.cornerRadius = 14.0;
    paramsCard.layer.cornerCurve = kCACornerCurveContinuous;
    paramsCard.layer.borderWidth = 0.5;
    paramsCard.layer.borderColor = [EBLabTheme hairlineColor].CGColor;

    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = 5.0;
    ps.lineBreakStrategy = NSLineBreakStrategyStandard;

    UILabel *paramsLbl = [[UILabel alloc] init];
    paramsLbl.numberOfLines = 0;
    paramsLbl.attributedText = [[NSAttributedString alloc] initWithString:(_entry.parameterSummary ?: @"") attributes:@{
        NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:13.0 weight:UIFontWeightRegular],
        NSForegroundColorAttributeName: [EBLabTheme inkPrimary],
        NSParagraphStyleAttributeName: ps,
    }];
    paramsLbl.translatesAutoresizingMaskIntoConstraints = NO;
    [paramsCard addSubview:paramsLbl];
    [NSLayoutConstraint activateConstraints:@[
        [paramsLbl.topAnchor constraintEqualToAnchor:paramsCard.topAnchor constant:14],
        [paramsLbl.bottomAnchor constraintEqualToAnchor:paramsCard.bottomAnchor constant:-14],
        [paramsLbl.leadingAnchor constraintEqualToAnchor:paramsCard.leadingAnchor constant:14],
        [paramsLbl.trailingAnchor constraintEqualToAnchor:paramsCard.trailingAnchor constant:-14],
    ]];

    EBLabStickyNoteView *note = [[EBLabStickyNoteView alloc] init];
    [note setTitle:@"生理观察手账" body:_entry.fieldNote accentColor:[EBLabTheme mossAccent] animated:NO];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[plate, headerStack, paramsCard, note]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 14.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],

        [plate.heightAnchor constraintEqualToConstant:176.0],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:18],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-18],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-36],
    ]];
}

@end

@interface EBCodexEntryCardCell : UITableViewCell
- (void)configureWithEntry:(EBCodexEntry *)entry;
@end

@implementation EBCodexEntryCardCell {
    UIView *_cardView;
    UIView *_iconBox;
    UIImageView *_iconView;
    UILabel *_titleLabel;
    UILabel *_subLabel;
    UILabel *_cuttingBadge;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        [self setupViews];
    }
    return self;
}

- (void)setupViews {
    _cardView = [[UIView alloc] init];
    _cardView.layer.cornerRadius = 16.0;
    _cardView.layer.cornerCurve = kCACornerCurveContinuous;
    _cardView.layer.borderWidth = 0.5;
    _cardView.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _cardView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_cardView];

    _iconBox = [[UIView alloc] init];
    _iconBox.layer.cornerRadius = 12.0;
    _iconBox.layer.cornerCurve = kCACornerCurveContinuous;
    _iconBox.translatesAutoresizingMaskIntoConstraints = NO;
    [_iconBox.widthAnchor constraintEqualToConstant:42.0].active = YES;
    [_iconBox.heightAnchor constraintEqualToConstant:42.0].active = YES;

    _iconView = [[UIImageView alloc] init];
    _iconView.contentMode = UIViewContentModeScaleAspectFit;
    _iconView.translatesAutoresizingMaskIntoConstraints = NO;
    [_iconBox addSubview:_iconView];

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.font = [EBLabTheme serifTitleFontOfSize:16.5];

    _subLabel = [[UILabel alloc] init];
    _subLabel.font = [EBLabTheme handwrittenFontOfSize:12.5];
    _subLabel.textColor = [EBLabTheme inkSecondary];
    _subLabel.lineBreakMode = NSLineBreakByTruncatingTail;

    UIStackView *textCol = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _subLabel]];
    textCol.axis = UILayoutConstraintAxisVertical;
    textCol.spacing = 2.0;
    [textCol setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    _cuttingBadge = [[UILabel alloc] init];
    _cuttingBadge.font = [EBLabTheme monoMetricFontOfSize:11.0 weight:UIFontWeightSemibold];
    _cuttingBadge.textColor = [EBLabTheme mossAccent];
    _cuttingBadge.backgroundColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.12];
    _cuttingBadge.layer.cornerRadius = 8.0;
    _cuttingBadge.layer.cornerCurve = kCACornerCurveContinuous;
    _cuttingBadge.clipsToBounds = YES;
    _cuttingBadge.textAlignment = NSTextAlignmentCenter;
    [_cuttingBadge setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIImageSymbolConfiguration *chevCfg = [UIImageSymbolConfiguration configurationWithPointSize:12.5 weight:UIImageSymbolWeightSemibold];
    UIImageView *chev = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:chevCfg]];
    chev.tintColor = [EBLabTheme inkMuted];
    [chev setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_iconBox, textCol, _cuttingBadge, chev]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 12.0;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [_cardView addSubview:row];

    [NSLayoutConstraint activateConstraints:@[
        [_cardView.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:5],
        [_cardView.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-5],
        [_cardView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [_cardView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],

        [_iconView.centerXAnchor constraintEqualToAnchor:_iconBox.centerXAnchor],
        [_iconView.centerYAnchor constraintEqualToAnchor:_iconBox.centerYAnchor],

        [row.topAnchor constraintEqualToAnchor:_cardView.topAnchor constant:12],
        [row.bottomAnchor constraintEqualToAnchor:_cardView.bottomAnchor constant:-12],
        [row.leadingAnchor constraintEqualToAnchor:_cardView.leadingAnchor constant:12],
        [row.trailingAnchor constraintEqualToAnchor:_cardView.trailingAnchor constant:-14],
    ]];
}

- (void)configureWithEntry:(EBCodexEntry *)entry {
    _cardView.backgroundColor = entry.unlocked
        ? [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.95]
        : [[EBLabTheme paperColor] colorWithAlphaComponent:0.70];

    NSString *sym = !entry.unlocked ? @"lock.fill" : (entry.isAnimal ? @"ant.fill" : @"leaf.fill");
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:17.0 weight:UIImageSymbolWeightMedium];
    _iconView.image = [UIImage systemImageNamed:sym withConfiguration:cfg];

    UIColor *accent = entry.unlocked ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted];
    _iconView.tintColor = accent;
    _iconBox.backgroundColor = [accent colorWithAlphaComponent:0.12];

    _titleLabel.text = entry.nameZH;
    _titleLabel.textColor = entry.unlocked ? [EBLabTheme inkPrimary] : [EBLabTheme inkMuted];
    _subLabel.text = [NSString stringWithFormat:@"%@ · %@", entry.nameEN, entry.categoryLabel];

    if (entry.cuttingCount > 0) {
        _cuttingBadge.hidden = NO;
        _cuttingBadge.text = [NSString stringWithFormat:@"  插穗 %ld  ", (long)entry.cuttingCount];
    } else {
        _cuttingBadge.hidden = YES;
    }
}

- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    [super setHighlighted:highlighted animated:animated];
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    void (^apply)(void) = ^{
        if (reduceMotion) {
            self->_cardView.alpha = highlighted ? 0.85 : 1.0;
        } else {
            self->_cardView.transform = highlighted ? CGAffineTransformMakeScale(0.985, 0.985) : CGAffineTransformIdentity;
        }
    };
    if (animated) {
        [UIView animateWithDuration:0.16 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:apply completion:nil];
    } else {
        apply();
    }
}

@end

@implementation EBCodexViewController {
    EBCodexViewModel *_vm;
    NSArray<EBCodexEntry *> *_filteredEntries;
    UIView *_headerContainer;
    UILabel *_progressLabel;
    UIProgressView *_progressBar;
    UISegmentedControl *_filterSeg;
    CGFloat _lastHeaderWidth;
}

- (instancetype)initWithViewModel:(EBCodexViewModel *)viewModel {
    self = [super initWithStyle:UITableViewStylePlain];
    if (self) {
        _vm = viewModel;
        _filteredEntries = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [EBLabTheme applyPaperBackgroundToView:self.tableView];
    [EBLabTheme configureNavigationBarAppearance:self.navigationController.navigationBar];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.contentInset = UIEdgeInsetsMake(8, 0, 20, 0);
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 84.0;
    [self setupProgressHeader];
}

- (void)setupProgressHeader {
    _headerContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 375, 118)];
    _headerContainer.backgroundColor = [UIColor clearColor];

    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.92];
    card.layer.cornerRadius = 16.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [_headerContainer addSubview:card];

    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.font = [EBLabTheme bodyMediumFontOfSize:12.5];
    titleLbl.textColor = [EBLabTheme inkSecondary];
    titleLbl.text = @"图鉴收录进度";

    _progressLabel = [[UILabel alloc] init];
    _progressLabel.font = [EBLabTheme monoMetricFontOfSize:13.0 weight:UIFontWeightSemibold];
    _progressLabel.textColor = [EBLabTheme mossAccent];
    _progressLabel.textAlignment = NSTextAlignmentRight;

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[titleLbl, _progressLabel]];
    topRow.axis = UILayoutConstraintAxisHorizontal;

    _progressBar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _progressBar.progressTintColor = [EBLabTheme mossAccent];
    _progressBar.trackTintColor = [EBLabTheme hairlineColor];
    _progressBar.layer.cornerRadius = 2.0;
    _progressBar.clipsToBounds = YES;
    [_progressBar.heightAnchor constraintEqualToConstant:4.0].active = YES;

    _filterSeg = [[UISegmentedControl alloc] initWithItems:@[@"全部", @"植物", @"微小动物"]];
    _filterSeg.selectedSegmentIndex = 0;
    [EBLabTheme configureCompactSegmentedControl:_filterSeg];
    [_filterSeg addTarget:self action:@selector(onFilterChanged:) forControlEvents:UIControlEventValueChanged];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[topRow, _progressBar, _filterSeg]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10.0;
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
    CGSize fit = [_headerContainer systemLayoutSizeFittingSize:CGSizeMake(w, UILayoutFittingCompressedSize.height)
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
    if (w > 1.0 && fabs(w - _lastHeaderWidth) > 0.5) {
        _lastHeaderWidth = w;
        [self layoutTableHeaderView];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_vm reload];
    self.title = @"物种图鉴";
    NSInteger total = MAX(1, _vm.entries.count);
    _progressLabel.text = [NSString stringWithFormat:@"%ld / %ld", (long)_vm.unlockedCount, (long)_vm.entries.count];
    _progressBar.progress = (float)_vm.unlockedCount / (float)total;
    [self reloadFilteredEntries];
    [self layoutTableHeaderView];
}

- (void)reloadFilteredEntries {
    NSInteger mode = _filterSeg ? _filterSeg.selectedSegmentIndex : 0;
    if (mode == 0) {
        _filteredEntries = _vm.entries;
    } else {
        BOOL wantAnimal = (mode == 2);
        NSMutableArray<EBCodexEntry *> *list = [NSMutableArray array];
        for (EBCodexEntry *e in _vm.entries) {
            if (e.isAnimal == wantAnimal) { [list addObject:e]; }
        }
        _filteredEntries = [list copy];
    }
    [self.tableView reloadData];
}

- (void)onFilterChanged:(UISegmentedControl *)sender {
    [self reloadFilteredEntries];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return _filteredEntries.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *reuse = @"codexCardCell";
    EBCodexEntryCardCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) {
        cell = [[EBCodexEntryCardCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuse];
    }
    [cell configureWithEntry:_filteredEntries[indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)_filteredEntries.count) { return; }
    EBCodexDetailViewController *vc = [[EBCodexDetailViewController alloc] initWithEntry:_filteredEntries[indexPath.row]];
    [self.navigationController pushViewController:vc animated:YES];
}

@end
