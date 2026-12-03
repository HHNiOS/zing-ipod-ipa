#import "AppDelegate.h"
#import "PlayerViewController.h"
#import <AVFoundation/AVFoundation.h>

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    NSError *err = nil;
    [session setCategory:AVAudioSessionCategoryPlayback error:&err];
    [session setActive:YES error:&err];
    [application beginReceivingRemoteControlEvents];

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    PlayerViewController *rootVC = [[PlayerViewController alloc] init];
    self.window.rootViewController = rootVC;
    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    NSError *err = nil;
    [[AVAudioSession sharedInstance] setActive:YES error:&err];
}

@end
