#import "EBCodexViewController.h"
#import "EBLabTheme.h"
#import "EBLabStickyNoteView.h"
#import <QuartzCore/QuartzCore.h>

@interface EBSpecimenPlateView : UIView
- (instancetype)initWithEntry:(EBCodexEntry *)entry;
@end

@implementation EBSpecimenPlateView {
    EBCodexEntry *_entry;
    UIImageView *_artworkView;
}

- (instancetype)initWithEntry:(EBCodexEntry *)entry {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _entry = entry;
        self.backgroundColor = [EBLabTheme surfaceRaised];
        self.layer.cornerRadius = [EBLabTheme radiusLarge];
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
        self.clipsToBounds = YES;

        UIColor *ink = _entry.unlocked ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted];
        _artworkView = [[UIImageView alloc] initWithImage:[EBLabTheme botanicalIconForSpeciesCode:_entry.code
                                                                                          isAnimal:_entry.isAnimal
                                                                                              size:CGSizeMake(112, 112)
                                                                                         tintColor:ink]];
        _artworkView.contentMode = UIViewContentModeScaleAspectFit;
        _artworkView.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_artworkView];
        [NSLayoutConstraint activateConstraints:@[
            [_artworkView.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_artworkView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor constant:8],
            [_artworkView.widthAnchor constraintEqualToConstant:112.0],
            [_artworkView.heightAnchor constraintEqualToConstant:112.0],
        ]];
    }
    return self;
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) { return; }

    // Concentric archival herbarium frame (outer 20pt radius - 10pt inset = 10pt inner radius) + label & stamp
    [[EBLabTheme hairlineColor] setStroke];
    CGRect frame = CGRectInset(rect, 10, 10);
    UIBezierPath *archivalBorder = [UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:10.0];
    archivalBorder.lineWidth = 0.75;
    [archivalBorder stroke];

    NSString *codeStr = [NSString stringWithFormat:@"NO. %02ld", (long)_entry.code + 1];
    [codeStr drawAtPoint:CGPointMake(CGRectGetMinX(frame) + 10, CGRectGetMinY(frame) + 7) withAttributes:@{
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
    [stampStr drawAtPoint:CGPointMake(CGRectGetMaxX(frame) - stampSz.width - 10, CGRectGetMinY(frame) + 7)
           withAttributes:stampAttrs];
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
    self.edgesForExtendedLayout = UIRectEdgeNone;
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

    UILabel *metaLine = [[UILabel alloc] init];
    NSMutableAttributedString *metaAttr = [[NSMutableAttributedString alloc] initWithString:(_entry.categoryLabel ?: @"") attributes:@{
        NSFontAttributeName: [EBLabTheme bodyMediumFontOfSize:12.5],
        NSForegroundColorAttributeName: (_entry.unlocked ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted]),
    }];
    if (_entry.cuttingCount > 0) {
        [metaAttr appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@" · 插穗 %ld 份", (long)_entry.cuttingCount] attributes:@{
            NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:12.0 weight:UIFontWeightMedium],
            NSForegroundColorAttributeName: [EBLabTheme amberWarn],
        }]];
    }
    metaLine.attributedText = metaAttr;

    UIStackView *headerStack = [[UIStackView alloc] initWithArrangedSubviews:@[zhLbl, latinLbl, metaLine]];
    headerStack.axis = UILayoutConstraintAxisVertical;
    headerStack.spacing = 4.0;
    [headerStack setCustomSpacing:6.0 afterView:latinLbl];

    UIView *paramsCard = [[UIView alloc] init];
    paramsCard.backgroundColor = [EBLabTheme surfaceSunken];
    paramsCard.layer.cornerRadius = [EBLabTheme radiusMedium];
    paramsCard.layer.cornerCurve = kCACornerCurveContinuous;
    paramsCard.layer.borderWidth = 0.0;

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

    NSMutableArray *arranged = [NSMutableArray arrayWithObjects:plate, headerStack, paramsCard, note, nil];
    if (!_entry.unlocked && _entry.unlockConditionText.length > 0) {
        EBLabStickyNoteView *unlockNote = [[EBLabStickyNoteView alloc] init];
        [unlockNote setTitle:@"解锁条件"
                        body:_entry.unlockConditionText
                 accentColor:[EBLabTheme amberWarn]
                    animated:NO];
        [arranged addObject:unlockNote];
    } else if (_entry.cuttingCount > 0) {
        EBLabStickyNoteView *cutNote = [[EBLabStickyNoteView alloc] init];
        [cutNote setTitle:@"驯化插穗库存"
                     body:[NSString stringWithFormat:@"当前持有 %ld 份母瓶驯化插穗，造瓶栽种此物种将获得初始储糖 NSC +75%% 与根叶 +30%% 加成，并延续 F1 世代谱系。",
                           (long)_entry.cuttingCount]
              accentColor:[EBLabTheme mossAccent]
                 animated:NO];
        [arranged addObject:cutNote];
    }

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:arranged];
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
    _cardView.layer.cornerRadius = [EBLabTheme radiusLarge];
    _cardView.layer.cornerCurve = kCACornerCurveContinuous;
    _cardView.layer.borderWidth = 0.5;
    _cardView.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    _cardView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:_cardView];

    _iconBox = [[UIView alloc] init];
    _iconBox.layer.cornerRadius = [EBLabTheme radiusSmall]; // Concentric: 20pt card - 12pt inset = 8pt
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
    _cuttingBadge.layer.cornerRadius = [EBLabTheme radiusSmall];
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
        ? [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.96]
        : [EBLabTheme surfaceSunken];
    _cardView.layer.borderWidth = entry.unlocked ? 0.5 : 0.0;

    UIColor *accent = entry.unlocked ? [EBLabTheme mossAccent] : [EBLabTheme inkMuted];
    _iconView.image = [EBLabTheme botanicalIconForSpeciesCode:entry.code
                                                     isAnimal:entry.isAnimal
                                                         size:CGSizeMake(34.0, 34.0)
                                                    tintColor:accent];
    _iconView.alpha = entry.unlocked ? 1.0 : 0.72;
    _iconBox.backgroundColor = [accent colorWithAlphaComponent:0.10];

    _titleLabel.text = entry.nameZH;
    _titleLabel.textColor = entry.unlocked ? [EBLabTheme inkPrimary] : [EBLabTheme inkMuted];
    _subLabel.text = entry.unlocked
        ? [NSString stringWithFormat:@"%@ · %@", entry.nameEN, entry.categoryLabel]
        : [NSString stringWithFormat:@"未解锁 · %@", entry.unlockConditionText];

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
    self.title = @"物种图鉴";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    [EBLabTheme applyPaperBackgroundToView:self.tableView];
    [EBLabTheme configureNavigationBarAppearance:self.navigationController.navigationBar];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.contentInset = UIEdgeInsetsMake(8, 0, 20, 0);
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 84.0;
    [self setupProgressHeader];
    [self syncDataFromViewModel];
}

- (void)setupProgressHeader {
    _headerContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 375, 118)];
    _headerContainer.backgroundColor = [UIColor clearColor];

    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [[EBLabTheme surfaceRaised] colorWithAlphaComponent:0.94];
    card.layer.cornerRadius = [EBLabTheme radiusLarge];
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
    [self syncDataFromViewModel];
}

- (void)syncDataFromViewModel {
    [_vm reload];
    self.title = @"物种图鉴";
    NSInteger total = MAX(1, _vm.entries.count);
    NSInteger plantCnt = 0, animalCnt = 0;
    for (EBCodexEntry *e in _vm.entries) {
        if (e.isAnimal) { animalCnt++; } else { plantCnt++; }
    }
    [_filterSeg setTitle:[NSString stringWithFormat:@"全部 (%lu)", (unsigned long)_vm.entries.count] forSegmentAtIndex:0];
    [_filterSeg setTitle:[NSString stringWithFormat:@"植物 (%ld)", (long)plantCnt] forSegmentAtIndex:1];
    [_filterSeg setTitle:[NSString stringWithFormat:@"微小动物 (%ld)", (long)animalCnt] forSegmentAtIndex:2];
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
