#import "PlayerViewController.h"
#import "ZingAPI.h"
#import <AVFoundation/AVFoundation.h>

typedef NS_ENUM(NSInteger, RepeatMode) {
    RepeatModeOff = 0,
    RepeatModeAll = 1,
    RepeatModeOne = 2
};

@interface PlayerViewController () <UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *statusLabel;

@property (nonatomic, strong) UIView *playerDock;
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
@property (nonatomic, assign) NSInteger currentIndex;
@property (nonatomic, assign) BOOL shuffleOn;
@property (nonatomic, assign) RepeatMode repeatMode;
@property (nonatomic, assign) BOOL isSeeking;

@property (nonatomic, strong) UIView *dividerLine;
@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) id timeObserver;
@end

@implementation PlayerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.08 alpha:1.0];
    self.searchResults = @[];
    self.queue = [NSMutableArray array];
    self.currentIndex = -1;
    self.repeatMode = RepeatModeOff;
    self.shuffleOn = NO;

    [self setupUI];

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

    self.tabControl = [[UISegmentedControl alloc] initWithItems:@[@"Tìm kiếm", @"Danh sách (0)"]];
    self.tabControl.selectedSegmentIndex = 0;
    self.tabControl.tintColor = [UIColor colorWithRed:0.61 green:0.35 blue:0.71 alpha:1.0];
    [self.tabControl addTarget:self action:@selector(onTabChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.tabControl];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = [UIColor colorWithWhite:0.2 alpha:1.0];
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

    CGFloat dockHeight = 140.0 + bottomPad;
    CGFloat listTop = topPad + 88.0;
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

- (UIButton *)makeControlButton:(NSString *)title frame:(CGRect)frame primary:(BOOL)primary action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = frame;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    btn.backgroundColor = primary
        ? [UIColor colorWithRed:0.61 green:0.35 blue:0.71 alpha:1.0]
        : [UIColor colorWithWhite:0.2 alpha:1.0];
    btn.layer.cornerRadius = 8.0;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (NSString *)formatTime:(NSInteger)seconds {
    if (seconds < 0) seconds = 0;
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)];
}

- (void)updateQueueTabTitle {
    [self.tabControl setTitle:[NSString stringWithFormat:@"Danh sách (%lu)", (unsigned long)self.queue.count] forSegmentAtIndex:1];
}

- (void)onTabChanged:(UISegmentedControl *)sender {
    [self.searchBar resignFirstResponder];
    [self.tableView reloadData];
    if (sender.selectedSegmentIndex == 0) {
        self.statusLabel.hidden = (self.searchResults.count > 0);
        self.statusLabel.text = @"Nhập tên bài hát để tìm kiếm.";
    } else {
        self.statusLabel.hidden = (self.queue.count > 0);
        self.statusLabel.text = @"Danh sách phát đang trống.";
    }
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    NSString *kw = [searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (kw.length == 0) return;

    self.tabControl.selectedSegmentIndex = 0;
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

        __weak typeof(self) weakSelf = self;
        self.timeObserver = [self.player addPeriodicTimeObserverForInterval:CMTimeMake(1, 2) queue:dispatch_get_main_queue() usingBlock:^(CMTime time) {
            if (weakSelf.isSeeking || !weakSelf.player.currentItem) return;
            Float64 cur = CMTimeGetSeconds(time);
            Float64 dur = CMTimeGetSeconds(weakSelf.player.currentItem.duration);
            if (!isnan(dur) && dur > 0) {
                weakSelf.curTimeLabel.text = [weakSelf formatTime:(NSInteger)cur];
                weakSelf.durTimeLabel.text = [weakSelf formatTime:(NSInteger)dur];
                weakSelf.seekSlider.value = (float)(cur / dur);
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
    }
}

- (void)onPlayTap {
    if (!self.player) {
        if (self.queue.count > 0) [self playSongAtQueueIndex:0];
        return;
    }
    if (self.player.rate == 0.0) {
        [self.player play];
        [self.playBtn setTitle:@"Dừng" forState:UIControlStateNormal];
    } else {
        [self.player pause];
        [self.playBtn setTitle:@"Phát" forState:UIControlStateNormal];
    }
}

- (void)onNextTap {
    [self playNextManual:YES];
}

- (void)onPrevTap {
    if (self.queue.count == 0) return;
    if (self.player && CMTimeGetSeconds(self.player.currentTime) > 3.0) {
        [self.player seekToTime:kCMTimeZero];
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
        }
    }
    self.isSeeking = NO;
}

#pragma mark - UITableViewDataSource & Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (self.tabControl.selectedSegmentIndex == 0) ? self.searchResults.count : self.queue.count;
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

    BOOL isSearchTab = (self.tabControl.selectedSegmentIndex == 0);
    ZingSong *song = isSearchTab ? self.searchResults[indexPath.row] : self.queue[indexPath.row];
    cell.textLabel.text = song.isVip ? [NSString stringWithFormat:@"[VIP] %@", song.title] : song.title;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ • %@", song.artist, [self formatTime:song.duration]];

    ZingSong *cur = (self.currentIndex >= 0 && self.currentIndex < (NSInteger)self.queue.count) ? self.queue[self.currentIndex] : nil;
    BOOL playing = (cur && [cur.songId isEqualToString:song.songId]);
    cell.backgroundColor = playing ? [UIColor colorWithRed:0.18 green:0.12 blue:0.22 alpha:1.0] : [UIColor clearColor];

    UIButton *accBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    accBtn.frame = CGRectMake(0, 0, 44, 30);
    [accBtn setTitle:(isSearchTab ? @"+DS" : @"Xóa") forState:UIControlStateNormal];
    [accBtn setTitleColor:[UIColor colorWithRed:0.8 green:0.6 blue:0.95 alpha:1.0] forState:UIControlStateNormal];
    accBtn.tag = indexPath.row;
    [accBtn removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
    [accBtn addTarget:self action:(isSearchTab ? @selector(onAddQueueRow:) : @selector(onDeleteQueueRow:)) forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = accBtn;
    return cell;
}

- (void)onAddQueueRow:(UIButton *)sender {
    NSInteger row = sender.tag;
    if (row < 0 || row >= (NSInteger)self.searchResults.count) return;
    ZingSong *song = self.searchResults[row];
    for (ZingSong *q in self.queue) {
        if ([q.songId isEqualToString:song.songId]) return;
    }
    [self.queue addObject:song];
    [self updateQueueTabTitle];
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
    } else if (row < self.currentIndex) {
        self.currentIndex--;
    }
    [self updateQueueTabTitle];
    [self.tableView reloadData];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self.searchBar resignFirstResponder];

    if (self.tabControl.selectedSegmentIndex == 0) {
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
    } else {
        [self playSongAtQueueIndex:indexPath.row];
    }
}

@end
