#import "YTMUWGSettingsController.h"
#import "YTMUWGCore.h"
#import "../../Settings/YTMACERootOptionsController.h"
#import "../../Runtime/Preferences.h"
#import "../../UI/Notice.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <stdlib.h>

typedef NS_ENUM(NSInteger, YTMACEWGSection) {
    YTMACEWGSectionControl = 0,
    YTMACEWGSectionConfig,
    YTMACEWGSectionDiagnostics,
    YTMACEWGSectionAdvanced,
    YTMACEWGSectionCount
};

static NSString *YTMACEWGKindLabel(NSString *kind) {
    if ([kind isEqualToString:YTMUWGKindHTTP]) return @"HTTP";
    if ([kind isEqualToString:YTMUWGKindHTTPS]) return @"HTTPS";
    if ([kind isEqualToString:YTMUWGKindSOCKS5]) return @"SOCKS5";
    return @"WireGuard";
}

static NSString *YTMACEWGLocalizedState(YTMUWGState state) {
    switch (state) {
        case YTMUWGStateOff: return @"비활성";
        case YTMUWGStateUnsupported: return @"지원되지 않는 iOS (iOS 17 이상 필요)";
        case YTMUWGStateWaitingProfile: return @"키체인 잠금 해제 대기 중";
        case YTMUWGStateStarting: return @"터널 시작 중…";
        case YTMUWGStateRunning: return @"터널 실행 중";
        case YTMUWGStateFailed: return @"엔진 오류 (직접 연결 차단됨)";
        case YTMUWGStateExternalProxy: return @"외부 프록시 적용 중";
        case YTMUWGStateBlocked: return @"설정 오류 (직접 연결 차단됨)";
    }
    return @"알 수 없음";
}

static UIColor *YTMACEWGStateColor(YTMUWGState state) {
    switch (state) {
        case YTMUWGStateRunning:
        case YTMUWGStateExternalProxy:
            return UIColor.systemGreenColor;
        case YTMUWGStateStarting:
        case YTMUWGStateWaitingProfile:
            return UIColor.systemOrangeColor;
        case YTMUWGStateFailed:
        case YTMUWGStateBlocked:
        case YTMUWGStateUnsupported:
            return UIColor.systemRedColor;
        case YTMUWGStateOff:
        default:
            return UIColor.secondaryLabelColor;
    }
}

static NSString *YTMACEWGFormatBytes(long long bytes) {
    if (bytes < 0) bytes = 0;
    if (bytes < 1024) return [NSString stringWithFormat:@"%lld B", bytes];
    double kb = bytes / 1024.0;
    if (kb < 1024.0) return [NSString stringWithFormat:@"%.1f KB", kb];
    double mb = kb / 1024.0;
    if (mb < 1024.0) return [NSString stringWithFormat:@"%.1f MB", mb];
    return [NSString stringWithFormat:@"%.2f GB", mb / 1024.0];
}

static NSString *YTMACEWGFormatReason(NSString *reason) {
    if (!reason.length) return @"알 수 없는 오류가 발생했습니다.";
    if ([reason containsString:@"import a WireGuard"]) return @"먼저 WireGuard .conf 프로필을 가져오세요.";
    if ([reason containsString:@"host name or IP"]) return @"서버 주소는 프로토콜(http://)이나 공백 없이 호스트명 또는 IP만 입력하세요.";
    if ([reason containsString:@"port must be"]) return @"포트 번호는 1에서 65535 사이의 숫자여야 합니다.";
    if ([reason containsString:@"invalid user name"]) return @"사용자 이름 형식이 올바르지 않습니다.";
    if ([reason containsString:@"Keychain error"]) return [NSString stringWithFormat:@"키체인 저장에 실패했습니다 (%@).", reason];
    return reason;
}

static NSString *YTMACEWGErrorSummary(NSError *error) {
    if (!error) return @"";
    return [NSString stringWithFormat:@"%@ (%ld)", error.domain ?: @"error", (long)error.code];
}

#pragma mark - Report Modal Controller

@interface YTMACEWGReportController : UIViewController
@property(nonatomic, copy) NSString *reportText;
@property(nonatomic, strong) UITextView *textView;
@end

@implementation YTMACEWGReportController

- (instancetype)initWithTitle:(NSString *)title text:(NSString *)text {
    self = [super init];
    if (self) {
        self.title = title;
        self.reportText = text ?: @"";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = YTMACEInterfaceBackgroundColor(self.traitCollection);
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"닫기"
                style:UIBarButtonItemStylePlain
               target:self
               action:@selector(closeTapped)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"복사"
                style:UIBarButtonItemStyleDone
               target:self
               action:@selector(copyTapped)];

    UITextView *tv = [[UITextView alloc] initWithFrame:CGRectZero];
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    tv.editable = NO;
    tv.alwaysBounceVertical = YES;
    tv.backgroundColor = YTMACEInterfaceBackgroundColor(self.traitCollection);
    tv.textColor = UIColor.labelColor;
    tv.font = [UIFont monospacedSystemFontOfSize:12.0 weight:UIFontWeightRegular];
    tv.textContainerInset = UIEdgeInsetsMake(14.0, 14.0, 20.0, 14.0);
    tv.text = self.reportText;
    [self.view addSubview:tv];
    self.textView = tv;

    [NSLayoutConstraint activateConstraints:@[
        [tv.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [tv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [tv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [tv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    YTMACEApplyAppearance(self);
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)copyTapped {
    UIPasteboard.generalPasteboard.string = self.reportText;
    YTMACEShowNotice(@"진단 리포트를 클립보드에 복사했습니다");
}

@end

#pragma mark - Main Settings Controller

@interface YTMUWGSettingsController () <UITextFieldDelegate>
@property(nonatomic, strong) UISwitch *enabledSwitch;
@property(nonatomic, strong) UISwitch *forceStackSwitch;
@property(nonatomic, strong) UISegmentedControl *modeControl;
@property(nonatomic, strong) UITextField *hostField;
@property(nonatomic, strong) UITextField *portField;
@property(nonatomic, strong) UITextField *userField;
@property(nonatomic, strong) UITextField *passField;

@property(nonatomic, copy) NSDictionary *profileSummary;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *checkResults;
@property(nonatomic, copy) NSString *lastCheckSummary;
@property(nonatomic, copy) NSString *lastCountrySummary;
@property(nonatomic, strong) NSURLSession *diagnosticSession;
@property(nonatomic) BOOL busy;
@end

@implementation YTMUWGSettingsController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)dealloc {
    [self.diagnosticSession invalidateAndCancel];
    self.diagnosticSession = nil;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"WireGuard · 프록시";
    self.tableView.cellLayoutMarginsFollowReadableWidth = NO;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.estimatedRowHeight = 52.0;
    if (@available(iOS 15.0, *)) {
        self.tableView.sectionHeaderTopPadding = 10.0;
    }

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                style:UIBarButtonItemStylePlain
               target:self
               action:@selector(refreshTapped)];

    self.checkResults = [NSMutableDictionary dictionary];

    self.enabledSwitch = [UISwitch new];
    self.enabledSwitch.on = YTMUWGSettingEnabled();
    [self.enabledSwitch addTarget:self action:@selector(enabledSwitchChanged:) forControlEvents:UIControlEventValueChanged];

    self.forceStackSwitch = [UISwitch new];
    self.forceStackSwitch.on = YTMUWGSettingForceNativeStack();
    [self.forceStackSwitch addTarget:self action:@selector(forceStackChanged:) forControlEvents:UIControlEventValueChanged];

    self.modeControl = [[UISegmentedControl alloc] initWithItems:@[@"WireGuard", @"HTTP", @"HTTPS", @"SOCKS5"]];
    self.modeControl.selectedSegmentIndex = [self segmentIndexForKind:YTMUWGSettingKind()];
    [self.modeControl addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];

    NSDictionary *ext = YTMUWGSettingExternalProxy();
    self.hostField = [self makeInputField:@"예: proxy.example.com" text:ext[@"host"] keyboard:UIKeyboardTypeURL secure:NO];
    self.portField = [self makeInputField:@"예: 8080" text:ext[@"port"] keyboard:UIKeyboardTypeNumberPad secure:NO];
    self.userField = [self makeInputField:@"선택 사항" text:ext[@"username"] keyboard:UIKeyboardTypeASCIICapable secure:NO];
    self.passField = [self makeInputField:YTMUWGHasStoredProxyPassword() ? @"저장됨 (변경 시 입력)" : @"선택 사항"
                                     text:@""
                                 keyboard:UIKeyboardTypeASCIICapable
                                   secure:YES];

    [self reloadStateAndUI];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:NO];
    YTMACEApplyAppearance(self);
    self.tableView.backgroundColor = YTMACEInterfaceBackgroundColor(self.traitCollection);
    [self reloadStateAndUI];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController || self.isBeingDismissed) {
        [self.diagnosticSession invalidateAndCancel];
        self.diagnosticSession = nil;
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *header = self.tableView.tableHeaderView;
    if (header != nil) {
        CGFloat width = CGRectGetWidth(self.tableView.bounds);
        if (width > 0 && fabs(CGRectGetWidth(header.frame) - width) > 0.5) {
            [self updateHeaderCard];
        }
    }
}

#pragma mark - Helpers

- (UITextField *)makeInputField:(NSString *)placeholder text:(NSString *)text keyboard:(UIKeyboardType)keyboard secure:(BOOL)secure {
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectZero];
    field.placeholder = placeholder;
    field.text = text ?: @"";
    field.keyboardType = keyboard;
    field.secureTextEntry = secure;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.spellCheckingType = UITextSpellCheckingTypeNo;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    field.textAlignment = NSTextAlignmentRight;
    field.font = [UIFont systemFontOfSize:15.0];
    field.textColor = UIColor.labelColor;
    field.delegate = self;
    field.returnKeyType = UIReturnKeyDone;
    return field;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (NSInteger)segmentIndexForKind:(NSString *)kind {
    if ([kind isEqualToString:YTMUWGKindHTTP]) return 1;
    if ([kind isEqualToString:YTMUWGKindHTTPS]) return 2;
    if ([kind isEqualToString:YTMUWGKindSOCKS5]) return 3;
    return 0;
}

- (NSString *)selectedKind {
    switch (self.modeControl.selectedSegmentIndex) {
        case 1: return YTMUWGKindHTTP;
        case 2: return YTMUWGKindHTTPS;
        case 3: return YTMUWGKindSOCKS5;
        default: return YTMUWGKindWireGuard;
    }
}

- (BOOL)isWireGuardSelected {
    return [[self selectedKind] isEqualToString:YTMUWGKindWireGuard];
}

- (BOOL)needsRestart {
    BOOL settingEnabled = YTMUWGSettingEnabled();
    BOOL active = YTMUWGActiveThisLaunch();
    if (settingEnabled != active) return YES;
    if (active && ![YTMUWGActiveKind() isEqualToString:YTMUWGSettingKind()]) return YES;
    return NO;
}

- (void)reloadStateAndUI {
    self.profileSummary = YTMUWGStoredProfileSummary();
    self.enabledSwitch.on = YTMUWGSettingEnabled();
    self.forceStackSwitch.on = YTMUWGSettingForceNativeStack();
    self.passField.placeholder = YTMUWGHasStoredProxyPassword() ? @"저장됨 (변경 시 입력)" : @"선택 사항";
    [self updateHeaderCard];
    [self.tableView reloadData];
}

#pragma mark - Dashboard Header Card

- (void)updateHeaderCard {
    CGFloat width = CGRectGetWidth(self.tableView.bounds);
    if (width <= 0) width = UIScreen.mainScreen.bounds.size.width;

    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 0)];
    container.backgroundColor = UIColor.clearColor;

    UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = YTMACEInterfaceSurfaceColor(self.traitCollection);
    card.layer.cornerRadius = 16.0;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:0.35].CGColor;
    [container addSubview:card];

    YTMUWGState state = YTMUWGCurrentState();
    UIColor *statusColor = YTMACEWGStateColor(state);

    UIView *dot = [[UIView alloc] initWithFrame:CGRectZero];
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    dot.backgroundColor = statusColor;
    dot.layer.cornerRadius = 5.0;

    UILabel *titleLabel = [UILabel new];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.text = YTMACEWGLocalizedState(state);

    UILabel *badgeLabel = [UILabel new];
    badgeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    badgeLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold];
    badgeLabel.textColor = statusColor;
    badgeLabel.backgroundColor = [statusColor colorWithAlphaComponent:0.14];
    badgeLabel.layer.cornerRadius = 8.0;
    badgeLabel.layer.masksToBounds = YES;
    NSString *modeText = YTMUWGActiveThisLaunch()
        ? YTMACEWGKindLabel(YTMUWGActiveKind())
        : (YTMUWGSettingEnabled() ? [NSString stringWithFormat:@"%@ (대기)", YTMACEWGKindLabel(YTMUWGSettingKind())] : @"꺼짐");
    badgeLabel.text = [NSString stringWithFormat:@"  %@  ", modeText];

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[dot, titleLabel, [UIView new], badgeLabel]];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.alignment = UIStackViewAlignmentCenter;
    topRow.spacing = 8.0;
    [NSLayoutConstraint activateConstraints:@[
        [dot.widthAnchor constraintEqualToConstant:10.0],
        [dot.heightAnchor constraintEqualToConstant:10.0],
        [badgeLabel.heightAnchor constraintEqualToConstant:22.0]
    ]];

    UILabel *detailLabel = [UILabel new];
    detailLabel.numberOfLines = 0;
    detailLabel.font = [UIFont systemFontOfSize:13.0];
    detailLabel.textColor = UIColor.secondaryLabelColor;
    detailLabel.text = [self dashboardMetricTextForState:state];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[topRow, detailLabel]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8.0;

    if ([self needsRestart]) {
        UIView *banner = [UIView new];
        banner.backgroundColor = [UIColor.systemOrangeColor colorWithAlphaComponent:0.14];
        banner.layer.cornerRadius = 10.0;
        banner.layer.cornerCurve = kCACornerCurveContinuous;

        UILabel *restartText = [UILabel new];
        restartText.translatesAutoresizingMaskIntoConstraints = NO;
        restartText.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
        restartText.textColor = UIColor.systemOrangeColor;
        restartText.numberOfLines = 0;
        restartText.text = @"변경된 연결 설정은 앱 재시작 후 적용됩니다.";

        UIButton *restartBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        restartBtn.translatesAutoresizingMaskIntoConstraints = NO;
        [restartBtn setTitle:@"앱 종료" forState:UIControlStateNormal];
        restartBtn.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
        restartBtn.backgroundColor = UIColor.systemOrangeColor;
        [restartBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        restartBtn.layer.cornerRadius = 8.0;
        restartBtn.contentEdgeInsets = UIEdgeInsetsMake(5.0, 10.0, 5.0, 10.0);
        [restartBtn addTarget:self action:@selector(restartAppTapped) forControlEvents:UIControlEventTouchUpInside];

        [banner addSubview:restartText];
        [banner addSubview:restartBtn];
        [NSLayoutConstraint activateConstraints:@[
            [restartText.leadingAnchor constraintEqualToAnchor:banner.leadingAnchor constant:10.0],
            [restartText.topAnchor constraintEqualToAnchor:banner.topAnchor constant:8.0],
            [restartText.bottomAnchor constraintEqualToAnchor:banner.bottomAnchor constant:-8.0],
            [restartBtn.leadingAnchor constraintGreaterThanOrEqualToAnchor:restartText.trailingAnchor constant:8.0],
            [restartBtn.trailingAnchor constraintEqualToAnchor:banner.trailingAnchor constant:-10.0],
            [restartBtn.centerYAnchor constraintEqualToAnchor:banner.centerYAnchor]
        ]];
        [restartBtn setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [stack addArrangedSubview:banner];
    }

    [card addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:container.topAnchor constant:12.0],
        [card.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:16.0],
        [card.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-16.0],
        [card.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-6.0],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:14.0],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14.0],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14.0],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14.0]
    ]];

    CGSize fitting = [container systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                              withHorizontalFittingPriority:UILayoutPriorityRequired
                                    verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    container.frame = CGRectMake(0, 0, width, ceil(fitting.height));
    self.tableView.tableHeaderView = container;
}

- (NSString *)dashboardMetricTextForState:(YTMUWGState)state {
    if (state == YTMUWGStateRunning) {
        NSDictionary *st = YTMUWGEngineStatus();
        long long age = [st[@"handshakeAgeSec"] longLongValue];
        NSString *hs = age < 0 ? @"핸드셰이크 대기" : [NSString stringWithFormat:@"핸드셰이크 %lld초 전", age];
        NSString *rx = YTMACEWGFormatBytes([st[@"wgRxBytes"] longLongValue]);
        NSString *tx = YTMACEWGFormatBytes([st[@"wgTxBytes"] longLongValue]);
        NSDictionary *conn = st[@"connections"];
        return [NSString stringWithFormat:@"%@ · 수신 %@ / 송신 %@\n활성 연결 %@개 (누적 %@개)",
            hs, rx, tx, conn[@"active"] ?: @0, conn[@"total"] ?: @0];
    }
    if (state == YTMUWGStateExternalProxy) {
        NSDictionary *p = YTMUWGProxyCounters();
        return [NSString stringWithFormat:@"외부 %@ 프록시로 트래픽을 라우팅 중입니다.\n적용된 세션 %@개 · 차단 %@건",
            YTMACEWGKindLabel(YTMUWGActiveKind()), p[@"sessions"] ?: @0, p[@"blockedRequests"] ?: @0];
    }
    if (state == YTMUWGStateFailed || state == YTMUWGStateBlocked) {
        NSDictionary *st = YTMUWGEngineStatus();
        NSString *err = [st[@"error"] isKindOfClass:NSString.class] ? st[@"error"] : nil;
        return err.length
            ? [NSString stringWithFormat:@"직접 연결 유출 방지를 위해 트래픽이 차단되었습니다. (%@)", err]
            : @"직접 연결 유출 방지를 위해 트래픽이 차단되었습니다. 설정을 확인하세요.";
    }
    return @"시스템 VPN을 켜지 않고 YouTube Music 앱 트래픽만 WireGuard 또는 외부 프록시로 보냅니다. (iOS 17 이상)";
}

#pragma mark - Actions

- (void)refreshTapped {
    [self reloadStateAndUI];
    YTMACEShowNotice(@"연결 상태를 새로고침했습니다");
}

- (void)restartAppTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"앱 종료"
                                                                   message:@"설정을 적용하기 위해 YouTube Music을 종료합니다. 종료 후 앱을 다시 실행해 주세요."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"취소" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"종료" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        (void)action;
        [NSUserDefaults.standardUserDefaults synchronize];
        exit(0);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)enabledSwitchChanged:(UISwitch *)sender {
    if (sender.on) {
        if ([self isWireGuardSelected] && !YTMUWGHasProfile()) {
            sender.on = NO;
            YTMACEShowNotice(@"먼저 WireGuard .conf 프로필을 가져오세요");
            return;
        }
        if (![self isWireGuardSelected]) {
            NSString *reason = nil;
            NSString *pass = self.passField.text.length ? self.passField.text : nil;
            if (!YTMUWGSaveConnection([self selectedKind], self.hostField.text, self.portField.text, self.userField.text, pass, &reason)) {
                sender.on = NO;
                [self showAlertTitle:@"프록시 설정 확인" message:YTMACEWGFormatReason(reason)];
                return;
            }
            self.passField.text = @"";
        } else {
            NSString *reason = nil;
            YTMUWGSaveConnection(YTMUWGKindWireGuard, nil, nil, nil, nil, &reason);
        }
    }
    YTMUWGSetSettingEnabled(sender.on);
    [self reloadStateAndUI];
}

- (void)modeChanged:(UISegmentedControl *)sender {
    (void)sender;
    [self.view endEditing:YES];
    if ([self isWireGuardSelected] && YTMUWGHasProfile()) {
        YTMUWGSaveConnection(YTMUWGKindWireGuard, nil, nil, nil, nil, NULL);
    }
    [self reloadStateAndUI];
}

- (void)forceStackChanged:(UISwitch *)sender {
    YTMUWGSetSettingForceNativeStack(sender.on);
    YTMACEShowNotice(@"앱 재시작 후 적용됩니다");
}

- (void)saveProxyTapped {
    [self.view endEditing:YES];
    NSString *reason = nil;
    NSString *pass = self.passField.text.length ? self.passField.text : nil;
    if (!YTMUWGSaveConnection([self selectedKind], self.hostField.text, self.portField.text, self.userField.text, pass, &reason)) {
        [self showAlertTitle:@"저장 실패" message:YTMACEWGFormatReason(reason)];
        return;
    }
    self.passField.text = @"";
    YTMACEShowNotice([NSString stringWithFormat:@"%@ 프록시 설정을 저장했습니다", YTMACEWGKindLabel([self selectedKind])]);
    [self reloadStateAndUI];
}

- (void)importFromFile {
    NSArray<UTType *> *types = @[UTTypeItem, UTTypePlainText, UTTypeData];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types asCopy:YES];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)importFromClipboard {
    NSString *text = UIPasteboard.generalPasteboard.string;
    if (!text.length) {
        YTMACEShowNotice(@"클립보드가 비어 있습니다");
        return;
    }
    [self applyProfileText:text];
}

- (void)applyProfileText:(NSString *)text {
    NSString *reason = nil;
    if (!YTMUWGImportProfile(text, &reason)) {
        [self showAlertTitle:@"프로필 가져오기 실패" message:YTMACEWGFormatReason(reason)];
        return;
    }
    YTMUWGSaveConnection(YTMUWGKindWireGuard, nil, nil, nil, nil, NULL);
    YTMUWGSetSettingEnabled(YES);
    self.modeControl.selectedSegmentIndex = 0;
    YTMACEShowNotice(@"프로필을 저장했습니다. 앱을 재시작하면 연결됩니다");
    [self reloadStateAndUI];
}

- (void)deleteProfileTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"WireGuard 프로필 삭제"
                                                                   message:@"키체인에 저장된 .conf 프로필을 삭제하고 WireGuard 사용을 끕니다."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"취소" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"삭제" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        (void)action;
        NSString *reason = nil;
        if (!YTMUWGDeleteProfile(&reason)) {
            [self showAlertTitle:@"삭제 실패" message:YTMACEWGFormatReason(reason)];
            return;
        }
        YTMACEShowNotice(@"WireGuard 프로필을 삭제했습니다");
        [self reloadStateAndUI];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - UIDocumentPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    (void)controller;
    NSURL *url = urls.firstObject;
    if (!url) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *err = nil;
    NSString *text = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:&err];
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!text.length) {
        [self showAlertTitle:@"파일 읽기 실패" message:err.localizedDescription ?: @"선택한 파일을 읽을 수 없습니다."];
        return;
    }
    [self applyProfileText:text];
}

#pragma mark - Diagnostics

- (NSURLSession *)activeDiagnosticSession {
    if (!self.diagnosticSession) {
        self.diagnosticSession = YTMUWGTunnelSession(nil);
    }
    return self.diagnosticSession;
}

- (void)fetchURL:(NSString *)urlString range:(NSString *)range completion:(void (^)(NSHTTPURLResponse *response, NSData *data, NSError *error, NSTimeInterval sec))completion {
    NSURLSession *session = [self activeDiagnosticSession];
    if (!session) {
        completion(nil, nil, [NSError errorWithDomain:@"YTMACE.WG" code:1 userInfo:@{NSLocalizedDescriptionKey: @"터널이 활성화되지 않았습니다"}], 0);
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlString]];
    req.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    if (range.length) [req setValue:range forHTTPHeaderField:@"Range"];
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    [[session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSTimeInterval elapsed = CFAbsoluteTimeGetCurrent() - start;
        NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(http, data, error, elapsed);
        });
    }] resume];
}

- (void)runCountryCheck {
    if (self.busy) return;
    if (!YTMUWGActiveThisLaunch()) {
        YTMACEShowNotice(@"먼저 VPN/프록시를 켜고 앱을 재시작해 주세요");
        return;
    }
    self.busy = YES;
    self.lastCountrySummary = @"확인 중…";
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:YTMACEWGSectionDiagnostics] withRowAnimation:UITableViewRowAnimationNone];

    __weak YTMUWGSettingsController *weakSelf = self;
    [self fetchURL:@"https://www.cloudflare.com/cdn-cgi/trace" range:nil completion:^(NSHTTPURLResponse *response, NSData *data, NSError *error, NSTimeInterval sec) {
        __strong YTMUWGSettingsController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.busy = NO;
        if (error || response.statusCode != 200 || !data.length) {
            NSString *msg = [NSString stringWithFormat:@"실패 (HTTP %ld %@)", (long)response.statusCode, YTMACEWGErrorSummary(error)];
            strongSelf.lastCountrySummary = msg;
            strongSelf.checkResults[@"country"] = msg;
        } else {
            NSString *body = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
            NSString *loc = @"?", *ip = @"?";
            for (NSString *line in [body componentsSeparatedByString:@"\n"]) {
                if ([line hasPrefix:@"loc="]) loc = [line substringFromIndex:4];
                else if ([line hasPrefix:@"ip="]) ip = [line substringFromIndex:3];
            }
            strongSelf.lastCountrySummary = [NSString stringWithFormat:@"국가: %@ · IP: %@ (%.1f초)", loc, ip, sec];
            strongSelf.checkResults[@"country"] = [NSString stringWithFormat:@"loc=%@ %.1fs", loc, sec];
        }
        [strongSelf reloadStateAndUI];
    }];
}

- (void)runFullDiagnostics {
    if (self.busy) return;
    if (!YTMUWGActiveThisLaunch()) {
        YTMACEShowNotice(@"먼저 VPN/프록시를 켜고 앱을 재시작해 주세요");
        return;
    }
    self.busy = YES;
    self.lastCheckSummary = @"진단 실행 중…";
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:YTMACEWGSectionDiagnostics] withRowAnimation:UITableViewRowAnimationNone];

    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    if ([YTMUWGActiveKind() isEqualToString:YTMUWGKindWireGuard]) {
        NSArray<NSString *> *hosts = @[@"music.youtube.com", @"youtubei.googleapis.com"];
        __block NSUInteger remaining = hosts.count;
        __weak YTMUWGSettingsController *weakSelf = self;
        for (NSString *host in hosts) {
            YTMUWGLookupInTunnel(host, ^(NSDictionary *res) {
                __strong YTMUWGSettingsController *strongSelf = weakSelf;
                if (!strongSelf) return;
                BOOL ok = [res[@"ok"] boolValue];
                NSString *entry = ok
                    ? [NSString stringWithFormat:@"터널 DNS (%@): 정상 (%@개, %@ms)", host, res[@"count"], res[@"ms"]]
                    : [NSString stringWithFormat:@"터널 DNS (%@): 실패 (%@)", host, res[@"error"] ?: @"failed"];
                [lines addObject:entry];
                strongSelf.checkResults[[@"dns." stringByAppendingString:host]] = ok ? @"ok" : (res[@"error"] ?: @"failed");
                if (--remaining == 0) [strongSelf runHTTPSDiagnosticWithLines:lines];
            });
        }
    } else {
        [lines addObject:@"DNS: 외부 프록시 서버에서 직접 조회"];
        [self runHTTPSDiagnosticWithLines:lines];
    }
}

- (void)runHTTPSDiagnosticWithLines:(NSMutableArray<NSString *> *)lines {
    __weak YTMUWGSettingsController *weakSelf = self;
    [self fetchURL:@"https://www.google.com/generate_204" range:nil completion:^(NSHTTPURLResponse *response, NSData *data, NSError *error, NSTimeInterval sec) {
        (void)data;
        __strong YTMUWGSettingsController *strongSelf = weakSelf;
        if (!strongSelf) return;
        BOOL ok = !error && response.statusCode == 204;
        [lines addObject:[NSString stringWithFormat:@"HTTPS 연결: %@ (HTTP %ld, %.1f초)", ok ? @"정상" : @"실패", (long)response.statusCode, sec]];
        strongSelf.checkResults[@"https.204"] = [NSString stringWithFormat:@"HTTP %ld %.1fs", (long)response.statusCode, sec];

        [strongSelf fetchURL:@"https://www.gstatic.com/images/branding/googlelogo/2x/googlelogo_color_272x92dp.png"
                       range:@"bytes=0-1023"
                  completion:^(NSHTTPURLResponse *r2, NSData *d2, NSError *e2, NSTimeInterval s2) {
            __strong YTMUWGSettingsController *sSelf = weakSelf;
            if (!sSelf) return;
            BOOL ok2 = !e2 && r2.statusCode == 206 && d2.length > 0;
            [lines addObject:[NSString stringWithFormat:@"HTTP 206 스트리밍 범위 요청: %@ (HTTP %ld, %lu B, %.1f초)",
                ok2 ? @"정상" : @"실패", (long)r2.statusCode, (unsigned long)d2.length, s2]];
            sSelf.checkResults[@"range.206"] = [NSString stringWithFormat:@"HTTP %ld %.1fs", (long)r2.statusCode, s2];
            sSelf.busy = NO;
            sSelf.lastCheckSummary = (ok && ok2) ? @"정상 (HTTPS · 206 스트리밍 통과)" : @"일부 항목 실패 — 리포트 확인";
            [sSelf reloadStateAndUI];
            [sSelf presentReportWithTitle:@"연결 진단 결과" prefixLines:lines];
        }];
    }];
}

- (void)presentReportWithTitle:(NSString *)title prefixLines:(NSArray<NSString *> *)prefixLines {
    NSMutableString *full = [NSMutableString string];
    if (prefixLines.count) {
        [full appendString:[prefixLines componentsJoinedByString:@"\n"]];
        [full appendString:@"\n\n--- 상세 진단 로그 (키/주소 마스킹됨) ---\n"];
    }
    [full appendString:YTMUWGDiagnosticsReport(self.checkResults)];
    YTMACEWGReportController *vc = [[YTMACEWGReportController alloc] initWithTitle:title text:full];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)runTransportScan {
    NSArray<NSString *> *scan = YTMUWGScanTransportClasses();
    [self presentReportWithTitle:@"전송 계층 클래스 스캔" prefixLines:scan];
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"확인" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return YTMACEWGSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    switch ((YTMACEWGSection)section) {
        case YTMACEWGSectionControl:
            return 2;
        case YTMACEWGSectionConfig:
            if ([self isWireGuardSelected]) {
                return self.profileSummary ? 4 : 2;
            }
            return 5;
        case YTMACEWGSectionDiagnostics:
            return 3;
        case YTMACEWGSectionAdvanced:
            return (YTMUWGActiveThisLaunch() && [YTMUWGActiveKind() isEqualToString:YTMUWGKindWireGuard]) ? 3 : 2;
        default:
            return 0;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView;
    switch ((YTMACEWGSection)section) {
        case YTMACEWGSectionControl: return @"연결 제어";
        case YTMACEWGSectionConfig: return [self isWireGuardSelected] ? @"WireGuard 프로필" : @"외부 프록시 서버";
        case YTMACEWGSectionDiagnostics: return @"연결 확인 및 진단";
        case YTMACEWGSectionAdvanced: return @"고급";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    (void)tableView;
    switch ((YTMACEWGSection)section) {
        case YTMACEWGSectionConfig:
            if ([self isWireGuardSelected]) {
                return @"개인키가 포함된 .conf 파일은 이 기기의 키체인에만 안전하게 저장되며, 진단 로그에는 포함되지 않습니다.";
            }
            return @"HTTP/HTTPS는 HTTP CONNECT 방식을 사용하며, 비밀번호는 키체인에 저장됩니다. YTMACE의 모든 스트리밍과 다운로드는 설정된 프록시를 경유하며, 실패 시 직접 연결로 우회하지 않습니다.";
        case YTMACEWGSectionAdvanced:
            return @"YouTube Music 업데이트 후 Envoy/Cronet 우회가 의심될 때만 네이티브 네트워크 스택 강제 옵션을 켜세요.";
        default:
            return nil;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = YTMACEInterfaceSurfaceColor(self.traitCollection);
    cell.textLabel.font = [UIFont systemFontOfSize:15.5];
    cell.textLabel.textColor = UIColor.labelColor;
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12.5];
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.detailTextLabel.numberOfLines = 0;

    switch ((YTMACEWGSection)indexPath.section) {
        case YTMACEWGSectionControl: {
            if (indexPath.row == 0) {
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
                cell.textLabel.text = @"앱 전용 VPN · 프록시 사용";
                cell.detailTextLabel.text = @"활성화 후 앱을 재시작하면 적용됩니다";
                cell.accessoryView = self.enabledSwitch;
            } else {
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
                self.modeControl.translatesAutoresizingMaskIntoConstraints = NO;
                [cell.contentView addSubview:self.modeControl];
                [NSLayoutConstraint activateConstraints:@[
                    [self.modeControl.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:8.0],
                    [self.modeControl.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-8.0],
                    [self.modeControl.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:12.0],
                    [self.modeControl.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-12.0]
                ]];
            }
            break;
        }
        case YTMACEWGSectionConfig: {
            if ([self isWireGuardSelected]) {
                BOOL hasProfile = self.profileSummary != nil;
                NSInteger row = indexPath.row;
                if (hasProfile && row == 0) {
                    cell.selectionStyle = UITableViewCellSelectionStyleNone;
                    NSDictionary *p = self.profileSummary;
                    NSString *ep = p[@"endpoint"] ?: @"-";
                    NSString *addr = [p[@"addresses"] isKindOfClass:NSArray.class] ? [p[@"addresses"] componentsJoinedByString:@", "] : @"-";
                    NSString *dns = [p[@"dns"] isKindOfClass:NSArray.class] ? [p[@"dns"] componentsJoinedByString:@", "] : @"-";
                    cell.textLabel.text = [NSString stringWithFormat:@"Endpoint: %@", ep];
                    cell.textLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightMedium];
                    cell.detailTextLabel.text = [NSString stringWithFormat:@"주소: %@ · DNS: %@ · MTU %@", addr, dns, p[@"mtu"] ?: @"-"];
                    cell.imageView.image = [UIImage systemImageNamed:@"checkmark.shield.fill"];
                    cell.imageView.tintColor = UIColor.systemGreenColor;
                } else {
                    NSInteger actionIdx = hasProfile ? row - 1 : row;
                    if (actionIdx == 0) {
                        cell.textLabel.text = @".conf 파일에서 가져오기";
                        cell.imageView.image = [UIImage systemImageNamed:@"doc.badge.plus"];
                        cell.imageView.tintColor = UIColor.systemBlueColor;
                        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                    } else if (actionIdx == 1) {
                        cell.textLabel.text = @"클립보드에서 붙여넣기";
                        cell.imageView.image = [UIImage systemImageNamed:@"doc.on.clipboard"];
                        cell.imageView.tintColor = UIColor.systemBlueColor;
                        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
                    } else {
                        cell.textLabel.text = @"저장된 프로필 삭제";
                        cell.textLabel.textColor = UIColor.systemRedColor;
                        cell.imageView.image = [UIImage systemImageNamed:@"trash"];
                        cell.imageView.tintColor = UIColor.systemRedColor;
                    }
                }
            } else {
                if (indexPath.row < 4) {
                    cell.selectionStyle = UITableViewCellSelectionStyleNone;
                    NSArray<NSString *> *labels = @[@"서버 주소", @"포트", @"사용자 이름", @"비밀번호"];
                    NSArray<UITextField *> *fields = @[self.hostField, self.portField, self.userField, self.passField];
                    UILabel *title = [UILabel new];
                    title.translatesAutoresizingMaskIntoConstraints = NO;
                    title.text = labels[(NSUInteger)indexPath.row];
                    title.font = [UIFont systemFontOfSize:15.0];
                    title.textColor = UIColor.labelColor;
                    [title setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
                    [title setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

                    UITextField *field = fields[(NSUInteger)indexPath.row];
                    field.translatesAutoresizingMaskIntoConstraints = NO;
                    [cell.contentView addSubview:title];
                    [cell.contentView addSubview:field];
                    [NSLayoutConstraint activateConstraints:@[
                        [title.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16.0],
                        [title.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
                        [field.leadingAnchor constraintEqualToAnchor:title.trailingAnchor constant:12.0],
                        [field.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16.0],
                        [field.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:11.0],
                        [field.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-11.0]
                    ]];
                } else {
                    cell.textLabel.text = [NSString stringWithFormat:@"%@ 프록시 설정 저장", YTMACEWGKindLabel([self selectedKind])];
                    cell.textLabel.textColor = UIColor.systemBlueColor;
                    cell.textLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
                    cell.textLabel.textAlignment = NSTextAlignmentCenter;
                }
            }
            break;
        }
        case YTMACEWGSectionDiagnostics: {
            if (indexPath.row == 0) {
                cell.textLabel.text = @"출구 IP · 국가 확인";
                cell.detailTextLabel.text = self.lastCountrySummary ?: @"터널을 통해 외부 IP와 국가 코드를 조회합니다";
                cell.imageView.image = [UIImage systemImageNamed:@"globe"];
                cell.imageView.tintColor = UIColor.systemBlueColor;
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            } else if (indexPath.row == 1) {
                cell.textLabel.text = @"전체 연결 테스트 실행";
                cell.detailTextLabel.text = self.lastCheckSummary ?: @"터널 DNS · HTTPS · HTTP 206 스트리밍을 점검합니다";
                cell.imageView.image = [UIImage systemImageNamed:@"stethoscope"];
                cell.imageView.tintColor = UIColor.systemGreenColor;
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            } else {
                cell.textLabel.text = @"진단 리포트 보기 · 복사";
                cell.detailTextLabel.text = @"개인키와 서버 주소는 자동으로 마스킹됩니다";
                cell.imageView.image = [UIImage systemImageNamed:@"doc.text.magnifyingglass"];
                cell.imageView.tintColor = UIColor.secondaryLabelColor;
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            }
            break;
        }
        case YTMACEWGSectionAdvanced: {
            if (indexPath.row == 0) {
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
                cell.textLabel.text = @"네이티브 네트워크 스택 강제";
                cell.detailTextLabel.text = @"미검증 버전에서도 URLSession 로더를 강제 사용";
                cell.accessoryView = self.forceStackSwitch;
            } else if (indexPath.row == 1) {
                cell.textLabel.text = @"전송 계층 클래스 스캔";
                cell.detailTextLabel.text = @"현재 앱의 Cronet · Envoy · DataLoader 클래스 확인";
                cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            } else {
                cell.textLabel.text = @"터널 소켓 수동 재바인딩";
                cell.detailTextLabel.text = @"네트워크 전환 후 응답이 없을 때 UDP 소켓을 다시 엽니다";
                cell.textLabel.textColor = UIColor.systemBlueColor;
            }
            break;
        }
        default:
            break;
    }
    return cell;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    switch ((YTMACEWGSection)indexPath.section) {
        case YTMACEWGSectionConfig: {
            if ([self isWireGuardSelected]) {
                BOOL hasProfile = self.profileSummary != nil;
                if (hasProfile && indexPath.row == 0) return;
                NSInteger actionIdx = hasProfile ? indexPath.row - 1 : indexPath.row;
                if (actionIdx == 0) [self importFromFile];
                else if (actionIdx == 1) [self importFromClipboard];
                else [self deleteProfileTapped];
            } else if (indexPath.row == 4) {
                [self saveProxyTapped];
            }
            break;
        }
        case YTMACEWGSectionDiagnostics: {
            if (indexPath.row == 0) [self runCountryCheck];
            else if (indexPath.row == 1) [self runFullDiagnostics];
            else [self presentReportWithTitle:@"상세 진단 리포트" prefixLines:nil];
            break;
        }
        case YTMACEWGSectionAdvanced: {
            if (indexPath.row == 1) {
                [self runTransportScan];
            } else if (indexPath.row == 2) {
                YTMUWGRequestRebind(@"manual");
                YTMACEShowNotice(@"터널 소켓 재바인딩을 요청했습니다");
                [self reloadStateAndUI];
            }
            break;
        }
        default:
            break;
    }
}

@end
