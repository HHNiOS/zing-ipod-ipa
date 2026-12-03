#import <Foundation/Foundation.h>

@interface ZingSong : NSObject
@property (nonatomic, copy) NSString *songId;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, assign) NSInteger duration;
@property (nonatomic, assign) BOOL isVip;
- (NSDictionary *)toDictionary;
+ (instancetype)fromDictionary:(NSDictionary *)dict;
@end

@interface ZingAPI : NSObject
+ (instancetype)shared;
- (void)searchSongs:(NSString *)keyword completion:(void (^)(NSArray<ZingSong *> *songs, NSError *error))completion;
- (void)getStreamURL:(NSString *)songId completion:(void (^)(NSURL *streamURL, NSError *error))completion;
@end
