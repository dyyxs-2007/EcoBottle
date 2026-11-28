#import "EBLabStickyNoteView.h"
#import "EBLabTheme.h"

@implementation EBLabStickyNoteView {
    UIView *_accentBar;
    UILabel *_titleLabel;
    UILabel *_bodyLabel;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) { [self setupViews]; }
    return self;
}

- (void)setupViews {
    self.backgroundColor = [UIColor colorWithRed:0.965 green:0.949 blue:0.914 alpha:0.88];
    self.layer.cornerRadius = 12.0;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 0.5;
    self.layer.borderColor = [EBLabTheme hairlineColor].CGColor;

    _accentBar = [[UIView alloc] init];
    _accentBar.backgroundColor = [EBLabTheme mossAccent];
    _accentBar.layer.cornerRadius = 1.25;
    _accentBar.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_accentBar];

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.font = [EBLabTheme serifTitleFontOfSize:13.5];
    _titleLabel.textColor = [EBLabTheme inkPrimary];
    _titleLabel.numberOfLines = 1;

    _bodyLabel = [[UILabel alloc] init];
    _bodyLabel.font = [EBLabTheme bodyFontOfSize:12.5];
    _bodyLabel.textColor = [EBLabTheme inkSecondary];
    _bodyLabel.numberOfLines = 0;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_titleLabel, _bodyLabel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 4.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [_accentBar.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:10],
        [_accentBar.topAnchor constraintEqualToAnchor:self.topAnchor constant:10],
        [_accentBar.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10],
        [_accentBar.widthAnchor constraintEqualToConstant:2.5],

        [stack.leadingAnchor constraintEqualToAnchor:_accentBar.trailingAnchor constant:9],
        [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12],
        [stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:10],
        [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10],
    ]];
}

- (void)setTitle:(NSString *)title body:(NSString *)body accentColor:(UIColor *)accentColor animated:(BOOL)animated {
    _accentBar.backgroundColor = accentColor ?: [EBLabTheme mossAccent];
    _titleLabel.text = title;
    _bodyLabel.attributedText = [EBLabTheme attributedBodyText:(body ?: @"")
                                                      fontSize:12.5
                                                         color:[EBLabTheme inkSecondary]
                                                   lineSpacing:3.5];
    if (animated) {
        [EBLabTheme animatePageTurnInView:self forward:YES];
    }
}

@end
