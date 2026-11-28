#import "EBJournalViewController.h"
#import "EBLabTheme.h"
#import <QuartzCore/QuartzCore.h>

@interface EBJournalEntryCell : UITableViewCell
- (void)configureWithText:(NSString *)text;
@end

@implementation EBJournalEntryCell {
    UILabel *_entryLabel;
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
    UIView *line = [[UIView alloc] init];
    line.backgroundColor = [EBLabTheme hairlineColor];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:line];

    UIView *dot = [[UIView alloc] init];
    dot.backgroundColor = [EBLabTheme mossAccent];
    dot.layer.cornerRadius = 3.5;
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:dot];

    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.92];
    card.layer.cornerRadius = 14.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [EBLabTheme hairlineColor].CGColor;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:card];

    _entryLabel = [[UILabel alloc] init];
    _entryLabel.numberOfLines = 0;
    _entryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:_entryLabel];

    [NSLayoutConstraint activateConstraints:@[
        [line.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
        [line.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor],
        [line.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:24],
        [line.widthAnchor constraintEqualToConstant:1.5],

        [dot.centerXAnchor constraintEqualToAnchor:line.centerXAnchor],
        [dot.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],
        [dot.widthAnchor constraintEqualToConstant:7.0],
        [dot.heightAnchor constraintEqualToConstant:7.0],

        [card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
        [card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-6],
        [card.leadingAnchor constraintEqualToAnchor:line.trailingAnchor constant:14],
        [card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],

        [_entryLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [_entryLabel.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [_entryLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [_entryLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
    ]];
}

- (void)configureWithText:(NSString *)text {
    _entryLabel.attributedText = [EBLabTheme attributedBodyText:(text ?: @"")
                                                        fontSize:13.5
                                                           color:[EBLabTheme inkPrimary]
                                                     lineSpacing:4.5];
}

@end

@implementation EBJournalViewController {
    EBJournalViewModel *_vm;
}

- (instancetype)initWithViewModel:(EBJournalViewModel *)viewModel {
    self = [super initWithStyle:UITableViewStylePlain];
    if (self) { _vm = viewModel; }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"观察笔记";
    [EBLabTheme applyPaperBackgroundToView:self.tableView];
    [EBLabTheme configureNavigationBarAppearance:self.navigationController.navigationBar];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.sectionHeaderTopPadding = 8.0;
    self.tableView.contentInset = UIEdgeInsetsMake(6, 0, 24, 0);
    self.tableView.estimatedRowHeight = 84.0;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_vm reload];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return MAX(1, _vm.sections.count);
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (_vm.sections.count == 0) { return 1; }
    return _vm.sections[section].narratedEntries.count;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (_vm.sections.count == 0) { return nil; }
    EBJournalDaySection *sec = _vm.sections[section];

    UIView *hdr = [[UIView alloc] init];
    hdr.backgroundColor = [[EBLabTheme paperColor] colorWithAlphaComponent:0.94];

    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.font = [EBLabTheme serifTitleFontOfSize:16.5];
    titleLbl.textColor = [EBLabTheme inkPrimary];
    titleLbl.text = sec.dayHeaderTitle;
    [titleLbl setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    UIView *pill = [[UIView alloc] init];
    pill.backgroundColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.10];
    pill.layer.cornerRadius = 8.0;
    pill.layer.cornerCurve = kCACornerCurveContinuous;

    UILabel *badgeLbl = [[UILabel alloc] init];
    badgeLbl.font = [EBLabTheme monoMetricFontOfSize:11.0 weight:UIFontWeightMedium];
    badgeLbl.textColor = [EBLabTheme mossAccent];
    badgeLbl.text = sec.dailyTelemetryBadge;
    badgeLbl.translatesAutoresizingMaskIntoConstraints = NO;
    [badgeLbl setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [badgeLbl setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [pill addSubview:badgeLbl];

    UIView *spacer = [[UIView alloc] init];
    [spacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[titleLbl, spacer, pill]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 8.0;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [hdr addSubview:row];

    [NSLayoutConstraint activateConstraints:@[
        [badgeLbl.topAnchor constraintEqualToAnchor:pill.topAnchor constant:3],
        [badgeLbl.bottomAnchor constraintEqualToAnchor:pill.bottomAnchor constant:-3],
        [badgeLbl.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor constant:7],
        [badgeLbl.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:-7],

        [row.topAnchor constraintEqualToAnchor:hdr.topAnchor constant:10],
        [row.bottomAnchor constraintEqualToAnchor:hdr.bottomAnchor constant:-6],
        [row.leadingAnchor constraintEqualToAnchor:hdr.leadingAnchor constant:18],
        [row.trailingAnchor constraintEqualToAnchor:hdr.trailingAnchor constant:-18],
    ]];
    return hdr;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_vm.sections.count == 0) {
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
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"book.pages" withConfiguration:iconCfg]];
        icon.tintColor = [[EBLabTheme inkMuted] colorWithAlphaComponent:0.55];
        icon.contentMode = UIViewContentModeScaleAspectFit;

        UILabel *titleLbl = [[UILabel alloc] init];
        titleLbl.font = [EBLabTheme serifTitleFontOfSize:18.0];
        titleLbl.textColor = [EBLabTheme inkPrimary];
        titleLbl.textAlignment = NSTextAlignmentCenter;
        titleLbl.text = @"尚无观察记录";

        NSString *desc = @"回到观察详情页提高倍速推演，实验日记本会自动按天记录关键生态变化。";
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
            [card.topAnchor constraintEqualToAnchor:empty.contentView.topAnchor constant:24],
            [card.bottomAnchor constraintEqualToAnchor:empty.contentView.bottomAnchor constant:-24],
            [card.leadingAnchor constraintEqualToAnchor:empty.contentView.leadingAnchor constant:16],
            [card.trailingAnchor constraintEqualToAnchor:empty.contentView.trailingAnchor constant:-16],

            [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:28],
            [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-28],
            [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:22],
            [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-22],
        ]];
        return empty;
    }

    static NSString *reuse = @"journalCardCell";
    EBJournalEntryCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) {
        cell = [[EBJournalEntryCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuse];
    }
    [cell configureWithText:_vm.sections[indexPath.section].narratedEntries[indexPath.row]];
    return cell;
}

@end
