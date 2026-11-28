#import "EBAutopsyViewController.h"
#import "EBLabTheme.h"
#import "EBLabStickyNoteView.h"
#import <QuartzCore/QuartzCore.h>

@implementation EBAutopsyViewController {
    EBAutopsyViewModel *_vm;
    __weak id<EBNavigationCoordinating> _coordinator;
    UIStackView *_chainStack;
}

- (instancetype)initWithViewModel:(EBAutopsyViewModel *)viewModel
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
    self.title = @"生态尸检报告";
    [EBLabTheme applyPaperBackgroundToView:self.view];
    [EBLabTheme configureNavigationBarAppearance:self.navigationController.navigationBar];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *root = [[UIStackView alloc] init];
    root.axis = UILayoutConstraintAxisVertical;
    root.spacing = 16.0;
    root.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:root];

    // Diagnosis Header Card
    UIView *headerHost = [[UIView alloc] init];
    headerHost.layer.shadowColor = [EBLabTheme inkPrimary].CGColor;
    headerHost.layer.shadowOpacity = 0.05f;
    headerHost.layer.shadowRadius = 12.0;
    headerHost.layer.shadowOffset = CGSizeMake(0, 4);

    UIView *headerCard = [[UIView alloc] init];
    headerCard.backgroundColor = [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.95];
    headerCard.layer.cornerRadius = 18.0;
    headerCard.layer.cornerCurve = kCACornerCurveContinuous;
    headerCard.layer.borderWidth = 0.5;
    headerCard.layer.borderColor = [[EBLabTheme rustDanger] colorWithAlphaComponent:0.25].CGColor;
    headerCard.translatesAutoresizingMaskIntoConstraints = NO;
    [headerHost addSubview:headerCard];

    UIView *reportBadge = [[UIView alloc] init];
    reportBadge.backgroundColor = [[EBLabTheme rustDanger] colorWithAlphaComponent:0.12];
    reportBadge.layer.cornerRadius = 10.0;
    reportBadge.layer.cornerCurve = kCACornerCurveContinuous;

    UIImageSymbolConfiguration *stCfg = [UIImageSymbolConfiguration configurationWithPointSize:11.5 weight:UIImageSymbolWeightSemibold];
    UIImageView *stIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"stethoscope" withConfiguration:stCfg]];
    stIcon.tintColor = [EBLabTheme rustDanger];

    UILabel *badgeText = [[UILabel alloc] init];
    badgeText.font = [EBLabTheme bodyMediumFontOfSize:11.5];
    badgeText.textColor = [EBLabTheme rustDanger];
    badgeText.text = @"生态归因报告";

    UIStackView *badgeStack = [[UIStackView alloc] initWithArrangedSubviews:@[stIcon, badgeText]];
    badgeStack.axis = UILayoutConstraintAxisHorizontal;
    badgeStack.spacing = 5.0;
    badgeStack.alignment = UIStackViewAlignmentCenter;
    badgeStack.translatesAutoresizingMaskIntoConstraints = NO;
    [reportBadge addSubview:badgeStack];
    [NSLayoutConstraint activateConstraints:@[
        [badgeStack.topAnchor constraintEqualToAnchor:reportBadge.topAnchor constant:4],
        [badgeStack.bottomAnchor constraintEqualToAnchor:reportBadge.bottomAnchor constant:-4],
        [badgeStack.leadingAnchor constraintEqualToAnchor:reportBadge.leadingAnchor constant:9],
        [badgeStack.trailingAnchor constraintEqualToAnchor:reportBadge.trailingAnchor constant:-9],
    ]];

    UIView *badgeSpacer = [[UIView alloc] init];
    [badgeSpacer setContentHuggingPriority:UILayoutPriorityFittingSizeLevel forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *badgeRow = [[UIStackView alloc] initWithArrangedSubviews:@[reportBadge, badgeSpacer]];
    badgeRow.axis = UILayoutConstraintAxisHorizontal;

    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.font = [EBLabTheme serifTitleFontOfSize:21.0];
    titleLbl.textColor = [EBLabTheme inkPrimary];
    titleLbl.text = _vm.bottleTitle;
    titleLbl.numberOfLines = 0;

    UIView *hdrRule = [[UIView alloc] init];
    hdrRule.backgroundColor = [EBLabTheme hairlineColor];
    [hdrRule.heightAnchor constraintEqualToConstant:0.5].active = YES;

    NSMutableParagraphStyle *mps = [[NSMutableParagraphStyle alloc] init];
    mps.lineSpacing = 4.5;
    mps.lineBreakStrategy = NSLineBreakStrategyStandard;

    UILabel *metricsLbl = [[UILabel alloc] init];
    metricsLbl.numberOfLines = 0;
    metricsLbl.attributedText = [[NSAttributedString alloc] initWithString:(_vm.summaryMetricsText ?: @"") attributes:@{
        NSFontAttributeName: [EBLabTheme monoMetricFontOfSize:12.5 weight:UIFontWeightRegular],
        NSForegroundColorAttributeName: [EBLabTheme inkSecondary],
        NSParagraphStyleAttributeName: mps,
    }];

    UIStackView *hdrStack = [[UIStackView alloc] initWithArrangedSubviews:@[badgeRow, titleLbl, hdrRule, metricsLbl]];
    hdrStack.axis = UILayoutConstraintAxisVertical;
    hdrStack.spacing = 10.0;
    hdrStack.translatesAutoresizingMaskIntoConstraints = NO;
    [headerCard addSubview:hdrStack];

    [NSLayoutConstraint activateConstraints:@[
        [headerCard.topAnchor constraintEqualToAnchor:headerHost.topAnchor],
        [headerCard.bottomAnchor constraintEqualToAnchor:headerHost.bottomAnchor],
        [headerCard.leadingAnchor constraintEqualToAnchor:headerHost.leadingAnchor],
        [headerCard.trailingAnchor constraintEqualToAnchor:headerHost.trailingAnchor],

        [hdrStack.topAnchor constraintEqualToAnchor:headerCard.topAnchor constant:14],
        [hdrStack.bottomAnchor constraintEqualToAnchor:headerCard.bottomAnchor constant:-14],
        [hdrStack.leadingAnchor constraintEqualToAnchor:headerCard.leadingAnchor constant:16],
        [hdrStack.trailingAnchor constraintEqualToAnchor:headerCard.trailingAnchor constant:-16],
    ]];

    // Causal Chain Heading
    UILabel *chainHeading = [[UILabel alloc] init];
    chainHeading.font = [EBLabTheme serifTitleFontOfSize:16.5];
    chainHeading.textColor = [EBLabTheme inkPrimary];
    chainHeading.text = @"因果链回溯";

    UILabel *chainSub = [[UILabel alloc] init];
    chainSub.font = [EBLabTheme bodyFontOfSize:12.0];
    chainSub.textColor = [EBLabTheme inkMuted];
    chainSub.text = @"基于物理通量日志归因";

    UIStackView *chainHeadRow = [[UIStackView alloc] initWithArrangedSubviews:@[chainHeading, chainSub]];
    chainHeadRow.axis = UILayoutConstraintAxisVertical;
    chainHeadRow.spacing = 2.0;

    _chainStack = [[UIStackView alloc] init];
    _chainStack.axis = UILayoutConstraintAxisVertical;
    _chainStack.spacing = 6.0;

    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    UIImageSymbolConfiguration *arrowCfg = [UIImageSymbolConfiguration configurationWithPointSize:12.5 weight:UIImageSymbolWeightSemibold];

    for (NSUInteger i = 0; i < _vm.causalChain.count; ++i) {
        BOOL isTerminal = (i == _vm.causalChain.count - 1);

        UIView *nodeBox = [[UIView alloc] init];
        nodeBox.backgroundColor = isTerminal
            ? [UIColor colorWithRed:0.992 green:0.957 blue:0.949 alpha:1.0]
            : [UIColor colorWithRed:0.988 green:0.984 blue:0.973 alpha:0.92];
        nodeBox.layer.cornerRadius = 14.0;
        nodeBox.layer.cornerCurve = kCACornerCurveContinuous;
        nodeBox.layer.borderWidth = 0.5;
        nodeBox.layer.borderColor = isTerminal
            ? [[EBLabTheme rustDanger] colorWithAlphaComponent:0.35].CGColor
            : [EBLabTheme hairlineColor].CGColor;
        nodeBox.alpha = reduceMotion ? 1.0 : 0.0;

        UILabel *numBadge = [[UILabel alloc] init];
        numBadge.font = [EBLabTheme monoMetricFontOfSize:11.5 weight:UIFontWeightSemibold];
        numBadge.textAlignment = NSTextAlignmentCenter;
        numBadge.text = [NSString stringWithFormat:@"%02lu", (unsigned long)(i + 1)];
        numBadge.layer.cornerRadius = 12.0;
        numBadge.clipsToBounds = YES;
        numBadge.translatesAutoresizingMaskIntoConstraints = NO;
        if (isTerminal) {
            numBadge.backgroundColor = [EBLabTheme rustDanger];
            numBadge.textColor = [UIColor whiteColor];
        } else {
            numBadge.backgroundColor = [[EBLabTheme mossAccent] colorWithAlphaComponent:0.14];
            numBadge.textColor = [EBLabTheme mossAccent];
        }
        [numBadge.widthAnchor constraintEqualToConstant:24.0].active = YES;
        [numBadge.heightAnchor constraintEqualToConstant:24.0].active = YES;

        UILabel *nodeLbl = [[UILabel alloc] init];
        nodeLbl.numberOfLines = 0;
        nodeLbl.attributedText = [EBLabTheme attributedBodyText:_vm.causalChain[i]
                                                       fontSize:13.5
                                                          color:[EBLabTheme inkPrimary]
                                                    lineSpacing:4.0];
        nodeLbl.translatesAutoresizingMaskIntoConstraints = NO;

        [nodeBox addSubview:numBadge];
        [nodeBox addSubview:nodeLbl];
        [NSLayoutConstraint activateConstraints:@[
            [numBadge.leadingAnchor constraintEqualToAnchor:nodeBox.leadingAnchor constant:12],
            [numBadge.topAnchor constraintEqualToAnchor:nodeBox.topAnchor constant:12],

            [nodeLbl.topAnchor constraintEqualToAnchor:nodeBox.topAnchor constant:12],
            [nodeLbl.bottomAnchor constraintEqualToAnchor:nodeBox.bottomAnchor constant:-12],
            [nodeLbl.leadingAnchor constraintEqualToAnchor:numBadge.trailingAnchor constant:10],
            [nodeLbl.trailingAnchor constraintEqualToAnchor:nodeBox.trailingAnchor constant:-14],
        ]];
        [_chainStack addArrangedSubview:nodeBox];

        if (!isTerminal) {
            BOOL nextIsTerminal = (i + 1 == _vm.causalChain.count - 1);
            UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.down" withConfiguration:arrowCfg]];
            arrow.contentMode = UIViewContentModeScaleAspectFit;
            arrow.tintColor = nextIsTerminal
                ? [[EBLabTheme rustDanger] colorWithAlphaComponent:0.65]
                : [EBLabTheme inkMuted];
            [arrow.heightAnchor constraintEqualToConstant:16.0].active = YES;
            [_chainStack addArrangedSubview:arrow];
        }

        if (!reduceMotion) {
            [UIView animateWithDuration:0.24 delay:0.06 * i options:UIViewAnimationOptionCurveEaseOut animations:^{
                nodeBox.alpha = 1.0;
            } completion:nil];
        }
    }

    EBLabStickyNoteView *adviceNote = [[EBLabStickyNoteView alloc] init];
    [adviceNote setTitle:@"实验复盘建议" body:_vm.suggestionText accentColor:[EBLabTheme amberWarn] animated:NO];

    UIButton *retryBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [retryBtn setTitle:@"按建议调整并重造一瓶" forState:UIControlStateNormal];
    [EBLabTheme styleInkButton:retryBtn primary:YES];
    [retryBtn addTarget:self action:@selector(onTapRetry) forControlEvents:UIControlEventTouchUpInside];

    [root addArrangedSubview:headerHost];
    [root addArrangedSubview:chainHeadRow];
    [root addArrangedSubview:_chainStack];
    [root addArrangedSubview:adviceNote];
    [root addArrangedSubview:retryBtn];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],

        [root.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [root.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [root.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [root.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [root.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];
}

- (void)onTapRetry {
    [_coordinator openCreationForDeskSlot:0 prefillConfig:_vm.suggestedRetryConfig];
}

@end
