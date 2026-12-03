#import "PlayerViewController.h"
#import "ZingAPI.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>

typedef NS_ENUM(NSInteger, RepeatMode) {
    RepeatModeOff = 0,
    RepeatModeAll = 1,
    RepeatModeOne = 2
};

static NSString * const kSavedPlaylistsKey = @"zing_saved_playlists_v1";

@interface PlayerViewController () <UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UIView *playlistHeaderBar;
@property (nonatomic, strong) UIButton *playlistActionLeftBtn;
@property (nonatomic, strong) UIButton *playlistActionRightBtn;
@property (nonatomic, strong) UILabel *playlistHeaderTitle;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *statusLabel;

@property (nonatomic, strong) UIView *playerDock;
@property (nonatomic, strong) UIView *dividerLine;
@property (nonatomic, strong) UILabel *npTitleLabel;
@property (nonatomic, strong) UILabel *npArtistLabel;
@property (nonatomic, strong) UISlider *seekSlider;
@property (nonatomic, strong) UILabel *curTimeLabel;
@property (nonatomic, strong) UILabel *durTimeLabel;
@property (nonatomic, strong) UIButton *shuffleBtn;
@property (nonatomic, strong) UIButton *prevBtn;
@property (nonatomic, strong) UIButton *playBtn;
@property (nonatomic, strong) UIButton *nextBtn;
@property (nonatomic, strong) UIButton *repeatBtn;

@property (nonatomic, strong) NSArray<ZingSong *> *searchResults;
@property (nonatomic, strong) NSMutableArray<ZingSong *> *queue;
@property (nonatomic, strong) NSMutableArray<NSMutableDictionary *> *playlists;
@property (nonatomic, assign) NSInteger selectedPlaylistIndex;
@property (nonatomic, assign) NSInteger currentIndex;
@property (nonatomic, assign) BOOL shuffleOn;
@property (nonatomic, assign) RepeatMode repeatMode;
@property (nonatomic, assign) BOOL isSeeking;

@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) id timeObserver;
@end

@implementation PlayerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.08 alpha:1.0];
    self.searchResults = @[];
    self.queue = [NSMutableArray array];
    self.selectedPlaylistIndex = -1;
    self.currentIndex = -1;
    self.repeatMode = RepeatModeOff;
    self.shuffleOn = NO;

    [self loadPlaylists];
    [self setupUI];
    [self setupRemoteCommands];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(onTrackEnded:)
                                                 name:AVPlayerItemDidPlayToEndTimeNotification
                                               object:nil];
}

- (void)dealloc {
    if (self.timeObserver && self.player) {
        [self.player removeTimeObserver:self.timeObserver];
    }
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

#pragma mark - Playlists Storage

- (void)loadPlaylists {
    self.playlists = [NSMutableArray array];
    NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:kSavedPlaylistsKey];
    if ([saved isKindOfClass:[NSArray class]]) {
        for (NSDictionary *pl in saved) {
            if (![pl isKindOfClass:[NSDictionary class]]) continue;
            NSMutableDictionary *mutPl = [NSMutableDictionary dictionary];
            mutPl[@"name"] = pl[@"name"] ?: @"Playlist";
            NSMutableArray *songs = [NSMutableArray array];
            for (NSDictionary *sd in (pl[@"songs"] ?: @[])) {
                ZingSong *s = [ZingSong fromDictionary:sd];
                if (s && s.songId.length > 0) {
                    [songs addObject:[s toDictionary]];
                }
            }
            mutPl[@"songs"] = songs;
            [self.playlists addObject:mutPl];
        }
    }
    if (self.playlists.count == 0) {
        [self.playlists addObject:[NSMutableDictionary dictionaryWithDictionary:@{
            @"name": @"Yêu thích",
            @"songs": [NSMutableArray array]
        }]];
        [self savePlaylists];
    }
}

- (void)savePlaylists {
    [[NSUserDefaults standardUserDefaults] setObject:self.playlists forKey:kSavedPlaylistsKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - UI Setup

- (void)setupUI {
    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectZero];
    self.searchBar.delegate = self;
    self.searchBar.placeholder = @"Tìm bài hát, ca sĩ trên Zing MP3...";
    self.searchBar.barStyle = UIBarStyleBlack;
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    if (@available(iOS 13.0, *)) {
        self.searchBar.searchTextField.textColor = [UIColor whiteColor];
    } else {
        UITextField *tf = [self.searchBar valueForKey:@"_searchField"];
        if ([tf isKindOfClass:[UITextField class]]) {
            tf.textColor = [UIColor whiteColor];
        }
    }
    [self.view addSubview:self.searchBar];

    self.tabControl = [[UISegmentedControl alloc] initWithItems:@[@"Tìm kiếm", @"Đang phát (0)", @"Playlist"]];
    self.tabControl.selectedSegmentIndex = 0;
    UIColor *accentPurple = [UIColor colorWithRed:0.61 green:0.35 blue:0.71 alpha:1.0];
    if (@available(iOS 13.0, *)) {
        self.tabControl.selectedSegmentTintColor = accentPurple;
        self.tabControl.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1.0];
        [self.tabControl setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor lightGrayColor], NSFontAttributeName: [UIFont systemFontOfSize:12]} forState:UIControlStateNormal];
        [self.tabControl setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor whiteColor], NSFontAttributeName: [UIFont boldSystemFontOfSize:12]} forState:UIControlStateSelected];
    } else {
        self.tabControl.tintColor = accentPurple;
        [self.tabControl setTitleTextAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:12]} forState:UIControlStateNormal];
    }
    [self.tabControl addTarget:self action:@selector(onTabChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.tabControl];

    self.playlistHeaderBar = [[UIView alloc] initWithFrame:CGRectZero];
    self.playlistHeaderBar.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1.0];
    self.playlistHeaderBar.hidden = YES;
    [self.view addSubview:self.playlistHeaderBar];

    self.playlistActionLeftBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.playlistActionLeftBtn setTitle:@"+ Tạo mới" forState:UIControlStateNormal];
    [self.playlistActionLeftBtn setTitleColor:[UIColor colorWithRed:0.8 green:0.6 blue:0.95 alpha:1.0] forState:UIControlStateNormal];
    self.playlistActionLeftBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [self.playlistActionLeftBtn addTarget:self action:@selector(onPlaylistLeftAction) forControlEvents:UIControlEventTouchUpInside];
    [self.playlistHeaderBar addSubview:self.playlistActionLeftBtn];

    self.playlistHeaderTitle = [[UILabel alloc] initWithFrame:CGRectZero];
    self.playlistHeaderTitle.text = @"Danh sách Playlist";
    self.playlistHeaderTitle.textColor = [UIColor whiteColor];
    self.playlistHeaderTitle.font = [UIFont boldSystemFontOfSize:13];
    self.playlistHeaderTitle.textAlignment = NSTextAlignmentCenter;
    [self.playlistHeaderBar addSubview:self.playlistHeaderTitle];

    self.playlistActionRightBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.playlistActionRightBtn setTitle:@"Phát tất cả" forState:UIControlStateNormal];
    [self.playlistActionRightBtn setTitleColor:[UIColor colorWithRed:0.8 green:0.6 blue:0.95 alpha:1.0] forState:UIControlStateNormal];
    self.playlistActionRightBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    self.playlistActionRightBtn.hidden = YES;
    [self.playlistActionRightBtn addTarget:self action:@selector(onPlayAllPlaylist) forControlEvents:UIControlEventTouchUpInside];
    [self.playlistHeaderBar addSubview:self.playlistActionRightBtn];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    if (@available(iOS 11.0, *)) {
        self.tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    }
    [self.view addSubview:self.tableView];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.statusLabel.text = @"Nhập tên bài hát để tìm kiếm.";
    self.statusLabel.textColor = [UIColor lightGrayColor];
    self.statusLabel.font = [UIFont systemFontOfSize:13];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.numberOfLines = 2;
    [self.view addSubview:self.statusLabel];

    self.playerDock = [[UIView alloc] initWithFrame:CGRectZero];
    self.playerDock.backgroundColor = [UIColor colorWithRed:0.11 green:0.11 blue:0.12 alpha:1.0];
    [self.view addSubview:self.playerDock];

    self.dividerLine = [[UIView alloc] initWithFrame:CGRectZero];
    self.dividerLine.backgroundColor = [UIColor colorWithWhite:0.25 alpha:1.0];
    [self.playerDock addSubview:self.dividerLine];

    self.npTitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.npTitleLabel.text = @"Chưa phát bài nào";
    self.npTitleLabel.textColor = [UIColor whiteColor];
    self.npTitleLabel.font = [UIFont boldSystemFontOfSize:14];
    [self.playerDock addSubview:self.npTitleLabel];

    self.npArtistLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.npArtistLabel.text = @"Chọn bài hát để nghe";
    self.npArtistLabel.textColor = [UIColor lightGrayColor];
    self.npArtistLabel.font = [UIFont systemFontOfSize:12];
    [self.playerDock addSubview:self.npArtistLabel];

    self.curTimeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.curTimeLabel.text = @"0:00";
    self.curTimeLabel.textColor = [UIColor lightGrayColor];
    self.curTimeLabel.font = [UIFont systemFontOfSize:11];
    [self.playerDock addSubview:self.curTimeLabel];

    self.durTimeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.durTimeLabel.text = @"0:00";
    self.durTimeLabel.textColor = [UIColor lightGrayColor];
    self.durTimeLabel.font = [UIFont systemFontOfSize:11];
    self.durTimeLabel.textAlignment = NSTextAlignmentRight;
    [self.playerDock addSubview:self.durTimeLabel];

    self.seekSlider = [[UISlider alloc] initWithFrame:CGRectZero];
    self.seekSlider.minimumValue = 0.0;
    self.seekSlider.maximumValue = 1.0;
    self.seekSlider.minimumTrackTintColor = [UIColor colorWithRed:0.61 green:0.35 blue:0.71 alpha:1.0];
    self.seekSlider.maximumTrackTintColor = [UIColor colorWithWhite:0.3 alpha:1.0];
    [self.seekSlider setThumbImage:[self sliderThumbImageWithDiameter:14.0] forState:UIControlStateNormal];
    [self.seekSlider setThumbImage:[self sliderThumbImageWithDiameter:18.0] forState:UIControlStateHighlighted];
    [self.seekSlider addTarget:self action:@selector(onSeekTouchDown) forControlEvents:UIControlEventTouchDown];
    [self.seekSlider addTarget:self action:@selector(onSeekRelease) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [self.playerDock addSubview:self.seekSlider];

    self.shuffleBtn = [self makeControlButton:@"Trộn" frame:CGRectZero primary:NO action:@selector(onShuffleTap)];
    self.prevBtn    = [self makeControlButton:@"<<" frame:CGRectZero primary:NO action:@selector(onPrevTap)];
    self.playBtn    = [self makeControlButton:@"Phát" frame:CGRectZero primary:YES action:@selector(onPlayTap)];
    self.nextBtn    = [self makeControlButton:@">>" frame:CGRectZero primary:NO action:@selector(onNextTap)];
    self.repeatBtn  = [self makeControlButton:@"Lặp:0" frame:CGRectZero primary:NO action:@selector(onRepeatTap)];

    [self.playerDock addSubview:self.shuffleBtn];
    [self.playerDock addSubview:self.prevBtn];
    [self.playerDock addSubview:self.playBtn];
    [self.playerDock addSubview:self.nextBtn];
    [self.playerDock addSubview:self.repeatBtn];
}

- (void)viewSafeAreaInsetsDidChange {
    [super viewSafeAreaInsetsDidChange];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    CGFloat topPad = 20.0;
    CGFloat bottomPad = 0.0;
    if (@available(iOS 11.0, *)) {
        topPad = MAX(20.0, self.view.safeAreaInsets.top);
        bottomPad = self.view.safeAreaInsets.bottom;
    }

    self.searchBar.frame = CGRectMake(0, topPad, bounds.size.width, 44);
    self.tabControl.frame = CGRectMake(12, topPad + 50, bounds.size.width - 24, 30);

    CGFloat barTop = topPad + 88.0;
    CGFloat headerH = (self.tabControl.selectedSegmentIndex == 2) ? 38.0 : 0.0;
    self.playlistHeaderBar.frame = CGRectMake(0, barTop, bounds.size.width, headerH);
    self.playlistActionLeftBtn.frame = CGRectMake(8, 0, 88, headerH);
    self.playlistHeaderTitle.frame = CGRectMake(96, 0, bounds.size.width - 192, headerH);
    self.playlistActionRightBtn.frame = CGRectMake(bounds.size.width - 96, 0, 88, headerH);

    CGFloat dockHeight = 140.0 + bottomPad;
    CGFloat listTop = barTop + headerH;
    self.tableView.frame = CGRectMake(0, listTop, bounds.size.width, bounds.size.height - listTop - dockHeight);
    self.statusLabel.frame = CGRectMake(16, listTop + 20, bounds.size.width - 32, 44);

    self.playerDock.frame = CGRectMake(0, bounds.size.height - dockHeight, bounds.size.width, dockHeight);
    self.dividerLine.frame = CGRectMake(0, 0, bounds.size.width, 1);
    self.npTitleLabel.frame = CGRectMake(12, 8, bounds.size.width - 24, 20);
    self.npArtistLabel.frame = CGRectMake(12, 28, bounds.size.width - 24, 16);
    self.curTimeLabel.frame = CGRectMake(12, 52, 42, 20);
    self.durTimeLabel.frame = CGRectMake(bounds.size.width - 54, 52, 42, 20);
    self.seekSlider.frame = CGRectMake(58, 48, bounds.size.width - 116, 28);

    CGFloat btnY = 86.0;
    CGFloat totalW = bounds.size.width - 24;
    CGFloat btnW = floor((totalW - 16) / 5.0);
    self.shuffleBtn.frame = CGRectMake(12, btnY, btnW, 38);
    self.prevBtn.frame    = CGRectMake(12 + (btnW + 4) * 1, btnY, btnW, 38);
    self.playBtn.frame    = CGRectMake(12 + (btnW + 4) * 2, btnY, btnW, 38);
    self.nextBtn.frame    = CGRectMake(12 + (btnW + 4) * 3, btnY, btnW, 38);
    self.repeatBtn.frame  = CGRectMake(12 + (btnW + 4) * 4, btnY, btnW, 38);
}

- (UIImage *)sliderThumbImageWithDiameter:(CGFloat)diameter {
    CGSize size = CGSizeMake(diameter, diameter);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetFillColorWithColor(ctx, [UIColor whiteColor].CGColor);
    CGContextFillEllipseInRect(ctx, CGRectMake(0, 0, diameter, diameter));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

- (UIButton *)makeControlButton:(NSString *)title frame:(CGRect)frame primary:(BOOL)primary action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = frame;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    btn.titleLabel.adjustsFontSizeToFitWidth = YES;
    btn.titleLabel.minimumScaleFactor = 0.75;
    btn.backgroundColor = primary
        ? [UIColor colorWithRed:0.61 green:0.35 blue:0.71 alpha:1.0]
        : [UIColor colorWithWhite:0.2 alpha:1.0];
    btn.layer.cornerRadius = 8.0;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

#pragma mark - Lock Screen / Remote Commands

- (void)setupRemoteCommands {
    MPRemoteCommandCenter *rcc = [MPRemoteCommandCenter sharedCommandCenter];
    __weak typeof(self) weakSelf = self;

    [rcc.playCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        if (weakSelf.player && weakSelf.player.rate == 0.0) {
            [weakSelf onPlayTap];
            return MPRemoteCommandHandlerStatusSuccess;
        }
        return MPRemoteCommandHandlerStatusCommandFailed;
    }];
    [rcc.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        if (weakSelf.player && weakSelf.player.rate != 0.0) {
            [weakSelf onPlayTap];
            return MPRemoteCommandHandlerStatusSuccess;
        }
        return MPRemoteCommandHandlerStatusCommandFailed;
    }];
    [rcc.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [weakSelf onPlayTap];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.nextTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [weakSelf onNextTap];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.previousTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [weakSelf onPrevTap];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    if (@available(iOS 9.1, *)) {
        [rcc.changePlaybackPositionCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
            MPChangePlaybackPositionCommandEvent *posEvent = (MPChangePlaybackPositionCommandEvent *)event;
            if (weakSelf.player) {
                [weakSelf.player seekToTime:CMTimeMakeWithSeconds(posEvent.positionTime, NSEC_PER_SEC)];
                [weakSelf updateNowPlayingInfo];
                return MPRemoteCommandHandlerStatusSuccess;
            }
            return MPRemoteCommandHandlerStatusCommandFailed;
        }];
    }
}

- (void)updateNowPlayingInfo {
    if (self.currentIndex < 0 || self.currentIndex >= (NSInteger)self.queue.count) {
        [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = nil;
        return;
    }
    ZingSong *song = self.queue[self.currentIndex];
    Float64 cur = self.player ? CMTimeGetSeconds(self.player.currentTime) : 0.0;
    Float64 dur = (self.player && self.player.currentItem) ? CMTimeGetSeconds(self.player.currentItem.duration) : (Float64)song.duration;
    if (isnan(cur) || cur < 0) cur = 0.0;
    if (isnan(dur) || dur <= 0) dur = (Float64)song.duration;

    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[MPMediaItemPropertyTitle] = song.title ?: @"ZingIPod";
    info[MPMediaItemPropertyArtist] = song.artist ?: @"";
    info[MPMediaItemPropertyPlaybackDuration] = @(dur);
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(cur);
    info[MPNowPlayingInfoPropertyPlaybackRate] = @(self.player ? self.player.rate : 0.0);
    [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = info;
}

#pragma mark - Helpers & Tabs

- (NSString *)formatTime:(NSInteger)seconds {
    if (seconds < 0) seconds = 0;
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)];
}

- (void)updateQueueTabTitle {
    [self.tabControl setTitle:[NSString stringWithFormat:@"Đang phát (%lu)", (unsigned long)self.queue.count] forSegmentAtIndex:1];
}

- (void)refreshPlaylistHeader {
    BOOL isPlaylistTab = (self.tabControl.selectedSegmentIndex == 2);
    self.playlistHeaderBar.hidden = !isPlaylistTab;
    if (isPlaylistTab) {
        if (self.selectedPlaylistIndex >= 0 && self.selectedPlaylistIndex < (NSInteger)self.playlists.count) {
            NSDictionary *pl = self.playlists[self.selectedPlaylistIndex];
            [self.playlistActionLeftBtn setTitle:@"< Quay lại" forState:UIControlStateNormal];
            self.playlistHeaderTitle.text = pl[@"name"] ?: @"Playlist";
            self.playlistActionRightBtn.hidden = NO;
        } else {
            [self.playlistActionLeftBtn setTitle:@"+ Tạo mới" forState:UIControlStateNormal];
            self.playlistHeaderTitle.text = @"Danh sách Playlist";
            self.playlistActionRightBtn.hidden = YES;
        }
    }
    [self.view setNeedsLayout];
}

- (void)onTabChanged:(UISegmentedControl *)sender {
    [self.searchBar resignFirstResponder];
    [self refreshPlaylistHeader];
    [self.tableView reloadData];
    if (sender.selectedSegmentIndex == 0) {
        self.statusLabel.hidden = (self.searchResults.count > 0);
        self.statusLabel.text = @"Nhập tên bài hát để tìm kiếm.";
    } else if (sender.selectedSegmentIndex == 1) {
        self.statusLabel.hidden = (self.queue.count > 0);
        self.statusLabel.text = @"Danh sách phát đang trống.";
    } else {
        if (self.selectedPlaylistIndex >= 0 && self.selectedPlaylistIndex < (NSInteger)self.playlists.count) {
            NSArray *songs = self.playlists[self.selectedPlaylistIndex][@"songs"];
            self.statusLabel.hidden = (songs.count > 0);
            self.statusLabel.text = @"Playlist này chưa có bài nào.";
        } else {
            self.statusLabel.hidden = (self.playlists.count > 0);
            self.statusLabel.text = @"Chưa có Playlist nào.";
        }
    }
}

#pragma mark - Playlist Actions

- (void)onPlaylistLeftAction {
    if (self.selectedPlaylistIndex >= 0) {
        self.selectedPlaylistIndex = -1;
        [self refreshPlaylistHeader];
        [self.tableView reloadData];
        self.statusLabel.hidden = (self.playlists.count > 0);
        return;
    }

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Tạo Playlist mới"
                                                                   message:@"Nhập tên playlist:"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"Ví dụ: Nhạc Chill";
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Tạo" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (name.length > 0) {
            [self.playlists addObject:[NSMutableDictionary dictionaryWithDictionary:@{
                @"name": name,
                @"songs": [NSMutableArray array]
            }]];
            [self savePlaylists];
            [self.tableView reloadData];
            self.statusLabel.hidden = YES;
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)onPlayAllPlaylist {
    if (self.selectedPlaylistIndex < 0 || self.selectedPlaylistIndex >= (NSInteger)self.playlists.count) return;
    NSArray *rawSongs = self.playlists[self.selectedPlaylistIndex][@"songs"];
    if (rawSongs.count == 0) return;

    [self.queue removeAllObjects];
    for (NSDictionary *d in rawSongs) {
        ZingSong *s = [ZingSong fromDictionary:d];
        if (s) [self.queue addObject:s];
    }
    [self updateQueueTabTitle];
    if (self.queue.count > 0) {
        [self playSongAtQueueIndex:0];
    }
}

- (void)promptAddSongToPlaylist:(ZingSong *)song {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:song.title
                                                                   message:@"Chọn hành động:"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Thêm vào Đang phát" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        for (ZingSong *q in self.queue) {
            if ([q.songId isEqualToString:song.songId]) return;
        }
        [self.queue addObject:song];
        [self updateQueueTabTitle];
    }]];

    for (NSInteger i = 0; i < (NSInteger)self.playlists.count; i++) {
        NSMutableDictionary *pl = self.playlists[i];
        NSString *plTitle = [NSString stringWithFormat:@"Thêm vào Playlist: %@", pl[@"name"]];
        [sheet addAction:[UIAlertAction actionWithTitle:plTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSMutableArray *songs = pl[@"songs"];
            for (NSDictionary *d in songs) {
                if ([d[@"songId"] isEqualToString:song.songId]) return;
            }
            [songs addObject:[song toDictionary]];
            [self savePlaylists];
            if (self.tabControl.selectedSegmentIndex == 2) {
                [self.tableView reloadData];
            }
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2.0, self.view.bounds.size.height / 2.0, 1, 1);
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Search & Playback

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    NSString *kw = [searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (kw.length == 0) return;

    self.tabControl.selectedSegmentIndex = 0;
    [self refreshPlaylistHeader];
    self.statusLabel.hidden = NO;
    self.statusLabel.text = [NSString stringWithFormat:@"Đang tìm \"%@\"...", kw];

    [[ZingAPI shared] searchSongs:kw completion:^(NSArray<ZingSong *> *songs, NSError *error) {
        if (error) {
            self.statusLabel.hidden = NO;
            self.statusLabel.text = @"Lỗi kết nối Zing MP3.";
            return;
        }
        self.searchResults = songs;
        self.statusLabel.hidden = (songs.count > 0);
        if (songs.count == 0) {
            self.statusLabel.text = @"Không tìm thấy bài hát nào.";
        }
        [self.tableView reloadData];
    }];
}

- (void)playSongAtQueueIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)self.queue.count) return;
    self.currentIndex = idx;
    ZingSong *song = self.queue[idx];
    self.npTitleLabel.text = song.title;
    self.npArtistLabel.text = @"Đang tải stream...";
    [self.tableView reloadData];

    NSError *sessErr = nil;
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:&sessErr];
    [[AVAudioSession sharedInstance] setActive:YES error:&sessErr];

    [[ZingAPI shared] getStreamURL:song.songId completion:^(NSURL *streamURL, NSError *error) {
        if (error || !streamURL) {
            self.npArtistLabel.text = error.localizedDescription ?: @"Không phát được bài này";
            [self.playBtn setTitle:@"Phát" forState:UIControlStateNormal];
            return;
        }
        self.npArtistLabel.text = song.artist;
        if (self.timeObserver && self.player) {
            [self.player removeTimeObserver:self.timeObserver];
            self.timeObserver = nil;
        }
        AVPlayerItem *item = [AVPlayerItem playerItemWithURL:streamURL];
        self.player = [AVPlayer playerWithPlayerItem:item];
        [self.player play];
        [self.playBtn setTitle:@"Dừng" forState:UIControlStateNormal];
        [self updateNowPlayingInfo];

        __weak typeof(self) weakSelf = self;
        self.timeObserver = [self.player addPeriodicTimeObserverForInterval:CMTimeMake(1, 2) queue:dispatch_get_main_queue() usingBlock:^(CMTime time) {
            if (weakSelf.isSeeking || !weakSelf.player.currentItem) return;
            Float64 cur = CMTimeGetSeconds(time);
            Float64 dur = CMTimeGetSeconds(weakSelf.player.currentItem.duration);
            if (!isnan(dur) && dur > 0) {
                weakSelf.curTimeLabel.text = [weakSelf formatTime:(NSInteger)cur];
                weakSelf.durTimeLabel.text = [weakSelf formatTime:(NSInteger)dur];
                weakSelf.seekSlider.value = (float)(cur / dur);
                [weakSelf updateNowPlayingInfo];
            }
        }];
    }];
}

- (void)onTrackEnded:(NSNotification *)note {
    [self playNextManual:NO];
}

- (void)playNextManual:(BOOL)manual {
    if (self.queue.count == 0) return;
    if (!manual && self.repeatMode == RepeatModeOne && self.currentIndex >= 0) {
        [self.player seekToTime:kCMTimeZero];
        [self.player play];
        [self updateNowPlayingInfo];
        return;
    }
    if (self.shuffleOn && self.queue.count > 1) {
        NSInteger nextIdx = self.currentIndex;
        while (nextIdx == self.currentIndex) {
            nextIdx = arc4random_uniform((uint32_t)self.queue.count);
        }
        [self playSongAtQueueIndex:nextIdx];
        return;
    }
    NSInteger next = self.currentIndex + 1;
    if (next < (NSInteger)self.queue.count) {
        [self playSongAtQueueIndex:next];
    } else if (self.repeatMode == RepeatModeAll || manual) {
        [self playSongAtQueueIndex:0];
    } else {
        [self.playBtn setTitle:@"Phát" forState:UIControlStateNormal];
        [self updateNowPlayingInfo];
    }
}

- (void)onPlayTap {
    if (!self.player) {
        if (self.queue.count > 0) [self playSongAtQueueIndex:0];
        return;
    }
    if (self.player.rate == 0.0) {
        [[AVAudioSession sharedInstance] setActive:YES error:nil];
        [self.player play];
        [self.playBtn setTitle:@"Dừng" forState:UIControlStateNormal];
    } else {
        [self.player pause];
        [self.playBtn setTitle:@"Phát" forState:UIControlStateNormal];
    }
    [self updateNowPlayingInfo];
}

- (void)onNextTap {
    [self playNextManual:YES];
}

- (void)onPrevTap {
    if (self.queue.count == 0) return;
    if (self.player && CMTimeGetSeconds(self.player.currentTime) > 3.0) {
        [self.player seekToTime:kCMTimeZero];
        [self updateNowPlayingInfo];
        return;
    }
    NSInteger prev = self.currentIndex - 1;
    if (prev < 0) prev = (NSInteger)self.queue.count - 1;
    [self playSongAtQueueIndex:prev];
}

- (void)onShuffleTap {
    self.shuffleOn = !self.shuffleOn;
    self.shuffleBtn.backgroundColor = self.shuffleOn
        ? [UIColor colorWithRed:0.35 green:0.20 blue:0.45 alpha:1.0]
        : [UIColor colorWithWhite:0.2 alpha:1.0];
}

- (void)onRepeatTap {
    self.repeatMode = (self.repeatMode + 1) % 3;
    if (self.repeatMode == RepeatModeOff) {
        [self.repeatBtn setTitle:@"Lặp:0" forState:UIControlStateNormal];
        self.repeatBtn.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    } else if (self.repeatMode == RepeatModeAll) {
        [self.repeatBtn setTitle:@"Lặp:All" forState:UIControlStateNormal];
        self.repeatBtn.backgroundColor = [UIColor colorWithRed:0.35 green:0.20 blue:0.45 alpha:1.0];
    } else {
        [self.repeatBtn setTitle:@"Lặp:1" forState:UIControlStateNormal];
        self.repeatBtn.backgroundColor = [UIColor colorWithRed:0.35 green:0.20 blue:0.45 alpha:1.0];
    }
}

- (void)onSeekTouchDown {
    self.isSeeking = YES;
}

- (void)onSeekRelease {
    if (self.player.currentItem) {
        Float64 dur = CMTimeGetSeconds(self.player.currentItem.duration);
        if (!isnan(dur) && dur > 0) {
            CMTime target = CMTimeMakeWithSeconds(self.seekSlider.value * dur, NSEC_PER_SEC);
            [self.player seekToTime:target];
            [self updateNowPlayingInfo];
        }
    }
    self.isSeeking = NO;
}

#pragma mark - UITableViewDataSource & Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    NSInteger tab = self.tabControl.selectedSegmentIndex;
    if (tab == 0) return self.searchResults.count;
    if (tab == 1) return self.queue.count;
    if (self.selectedPlaylistIndex >= 0 && self.selectedPlaylistIndex < (NSInteger)self.playlists.count) {
        NSArray *songs = self.playlists[self.selectedPlaylistIndex][@"songs"];
        return songs.count;
    }
    return self.playlists.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellId = @"SongCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellId];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.textColor = [UIColor whiteColor];
        cell.textLabel.font = [UIFont boldSystemFontOfSize:14];
        cell.detailTextLabel.textColor = [UIColor lightGrayColor];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
    }

    NSInteger tab = self.tabControl.selectedSegmentIndex;
    if (tab == 2 && self.selectedPlaylistIndex < 0) {
        NSDictionary *pl = self.playlists[indexPath.row];
        NSArray *songs = pl[@"songs"];
        cell.textLabel.text = pl[@"name"] ?: @"Playlist";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu bài hát", (unsigned long)songs.count];
        cell.backgroundColor = [UIColor clearColor];

        UIButton *delPlBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        delPlBtn.frame = CGRectMake(0, 0, 44, 30);
        [delPlBtn setTitle:@"Xóa" forState:UIControlStateNormal];
        [delPlBtn setTitleColor:[UIColor colorWithRed:0.9 green:0.4 blue:0.4 alpha:1.0] forState:UIControlStateNormal];
        delPlBtn.tag = indexPath.row;
        [delPlBtn addTarget:self action:@selector(onDeletePlaylistRow:) forControlEvents:UIControlEventTouchUpInside];
        cell.accessoryView = delPlBtn;
        return cell;
    }

    ZingSong *song = nil;
    if (tab == 0) {
        song = self.searchResults[indexPath.row];
    } else if (tab == 1) {
        song = self.queue[indexPath.row];
    } else {
        NSArray *songs = self.playlists[self.selectedPlaylistIndex][@"songs"];
        song = [ZingSong fromDictionary:songs[indexPath.row]];
    }

    cell.textLabel.text = song.isVip ? [NSString stringWithFormat:@"[VIP] %@", song.title] : song.title;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ • %@", song.artist, [self formatTime:song.duration]];

    ZingSong *cur = (self.currentIndex >= 0 && self.currentIndex < (NSInteger)self.queue.count) ? self.queue[self.currentIndex] : nil;
    BOOL playing = (cur && [cur.songId isEqualToString:song.songId]);
    cell.backgroundColor = playing ? [UIColor colorWithRed:0.18 green:0.12 blue:0.22 alpha:1.0] : [UIColor clearColor];

    UIButton *accBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    accBtn.frame = CGRectMake(0, 0, 46, 30);
    [accBtn setTitle:(tab == 0 ? @"+Thêm" : @"Xóa") forState:UIControlStateNormal];
    [accBtn setTitleColor:[UIColor colorWithRed:0.8 green:0.6 blue:0.95 alpha:1.0] forState:UIControlStateNormal];
    accBtn.tag = indexPath.row;
    if (tab == 0) {
        [accBtn addTarget:self action:@selector(onAddSearchRow:) forControlEvents:UIControlEventTouchUpInside];
    } else if (tab == 1) {
        [accBtn addTarget:self action:@selector(onDeleteQueueRow:) forControlEvents:UIControlEventTouchUpInside];
    } else {
        [accBtn addTarget:self action:@selector(onDeletePlaylistSongRow:) forControlEvents:UIControlEventTouchUpInside];
    }
    cell.accessoryView = accBtn;
    return cell;
}

- (void)onAddSearchRow:(UIButton *)sender {
    NSInteger row = sender.tag;
    if (row < 0 || row >= (NSInteger)self.searchResults.count) return;
    [self promptAddSongToPlaylist:self.searchResults[row]];
}

- (void)onDeleteQueueRow:(UIButton *)sender {
    NSInteger row = sender.tag;
    if (row < 0 || row >= (NSInteger)self.queue.count) return;
    [self.queue removeObjectAtIndex:row];
    if (row == self.currentIndex) {
        [self.player pause];
        self.player = nil;
        self.currentIndex = -1;
        self.npTitleLabel.text = @"Chưa phát bài nào";
        self.npArtistLabel.text = @"Chọn bài hát để nghe";
        [self.playBtn setTitle:@"Phát" forState:UIControlStateNormal];
        [self updateNowPlayingInfo];
    } else if (row < self.currentIndex) {
        self.currentIndex--;
    }
    [self updateQueueTabTitle];
    [self.tableView reloadData];
}

- (void)onDeletePlaylistRow:(UIButton *)sender {
    NSInteger row = sender.tag;
    if (row < 0 || row >= (NSInteger)self.playlists.count) return;
    [self.playlists removeObjectAtIndex:row];
    [self savePlaylists];
    [self.tableView reloadData];
    self.statusLabel.hidden = (self.playlists.count > 0);
}

- (void)onDeletePlaylistSongRow:(UIButton *)sender {
    if (self.selectedPlaylistIndex < 0 || self.selectedPlaylistIndex >= (NSInteger)self.playlists.count) return;
    NSMutableArray *songs = self.playlists[self.selectedPlaylistIndex][@"songs"];
    NSInteger row = sender.tag;
    if (row < 0 || row >= (NSInteger)songs.count) return;
    [songs removeObjectAtIndex:row];
    [self savePlaylists];
    [self.tableView reloadData];
    self.statusLabel.hidden = (songs.count > 0);
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self.searchBar resignFirstResponder];

    NSInteger tab = self.tabControl.selectedSegmentIndex;
    if (tab == 0) {
        ZingSong *song = self.searchResults[indexPath.row];
        NSInteger existing = -1;
        for (NSInteger i = 0; i < (NSInteger)self.queue.count; i++) {
            if ([self.queue[i].songId isEqualToString:song.songId]) {
                existing = i;
                break;
            }
        }
        if (existing != -1) {
            [self playSongAtQueueIndex:existing];
        } else {
            [self.queue addObject:song];
            [self updateQueueTabTitle];
            [self playSongAtQueueIndex:self.queue.count - 1];
        }
    } else if (tab == 1) {
        [self playSongAtQueueIndex:indexPath.row];
    } else {
        if (self.selectedPlaylistIndex < 0) {
            self.selectedPlaylistIndex = indexPath.row;
            [self refreshPlaylistHeader];
            [self.tableView reloadData];
            NSArray *songs = self.playlists[self.selectedPlaylistIndex][@"songs"];
            self.statusLabel.hidden = (songs.count > 0);
            self.statusLabel.text = @"Playlist này chưa có bài nào.";
        } else {
            NSArray *rawSongs = self.playlists[self.selectedPlaylistIndex][@"songs"];
            [self.queue removeAllObjects];
            for (NSDictionary *d in rawSongs) {
                ZingSong *s = [ZingSong fromDictionary:d];
                if (s) [self.queue addObject:s];
            }
            [self updateQueueTabTitle];
            if (indexPath.row < (NSInteger)self.queue.count) {
                [self playSongAtQueueIndex:indexPath.row];
            }
        }
    }
}

@end
