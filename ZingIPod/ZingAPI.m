#import "ZingAPI.h"
#import <CommonCrypto/CommonDigest.h>
#import <CommonCrypto/CommonHMAC.h>

static NSString * const kZingVersion   = @"1.6.34";
static NSString * const kZingBaseURL   = @"https://zingmp3.vn";
static NSString * const kZingSecretKey = @"2aa2d1c561e809b267f3638c4a307aab";
static NSString * const kZingApiKey    = @"88265e23d4284f25963e6eedac8fbfa3";

@implementation ZingSong
- (NSDictionary *)toDictionary {
    return @{
        @"songId": self.songId ?: @"",
        @"title": self.title ?: @"",
        @"artist": self.artist ?: @"",
        @"duration": @(self.duration),
        @"isVip": @(self.isVip)
    };
}

+ (instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    ZingSong *s = [[ZingSong alloc] init];
    s.songId = dict[@"songId"] ?: @"";
    s.title = dict[@"title"] ?: @"Không rõ tên";
    s.artist = dict[@"artist"] ?: @"Nhiều ca sĩ";
    s.duration = [dict[@"duration"] integerValue];
    s.isVip = [dict[@"isVip"] boolValue];
    return s;
}
@end

@interface ZingAPI ()
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, assign) BOOL cookieInitialized;
@end

@implementation ZingAPI

+ (instancetype)shared {
    static ZingAPI *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ZingAPI alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 12.0;
        cfg.HTTPAdditionalHeaders = @{
            @"User-Agent": @"Mozilla/5.0 (iPhone; CPU iPhone OS 12_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
            @"Referer": @"https://zingmp3.vn/"
        };
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _cookieInitialized = NO;
    }
    return self;
}

- (NSString *)sha256Hex:(NSString *)input {
    NSData *data = [input dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

- (NSString *)hmac512Hex:(NSString *)input {
    NSData *keyData = [kZingSecretKey dataUsingEncoding:NSUTF8StringEncoding];
    NSData *msgData = [input dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t digest[CC_SHA512_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA512, keyData.bytes, keyData.length, msgData.bytes, msgData.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA512_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA512_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", digest[i]];
    }
    return hex;
}

- (void)ensureCookiesWithCompletion:(void (^)(void))completion {
    if (self.cookieInitialized) {
        completion();
        return;
    }
    NSURL *url = [NSURL URLWithString:kZingBaseURL];
    NSURLSessionDataTask *task = [self.session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        self.cookieInitialized = YES;
        completion();
    }];
    [task resume];
}

- (void)requestPath:(NSString *)path
             params:(NSDictionary<NSString *, NSString *> *)params
             withId:(NSString *)songId
         completion:(void (^)(NSDictionary *json, NSError *error))completion {
    [self ensureCookiesWithCompletion:^{
        NSString *ctime = [NSString stringWithFormat:@"%ld", (long)[[NSDate date] timeIntervalSince1970]];
        NSString *sigSource = songId
            ? [NSString stringWithFormat:@"ctime=%@id=%@version=%@", ctime, songId, kZingVersion]
            : [NSString stringWithFormat:@"ctime=%@version=%@", ctime, kZingVersion];
        NSString *sig = [self hmac512Hex:[path stringByAppendingString:[self sha256Hex:sigSource]]];

        NSURLComponents *comps = [NSURLComponents componentsWithString:[kZingBaseURL stringByAppendingString:path]];
        if (!comps) {
            comps = [[NSURLComponents alloc] init];
        }

        NSMutableArray<NSURLQueryItem *> *items = [NSMutableArray array];
        [params enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
            [items addObject:[NSURLQueryItem queryItemWithName:k value:v]];
        }];
        [items addObject:[NSURLQueryItem queryItemWithName:@"ctime" value:ctime]];
        [items addObject:[NSURLQueryItem queryItemWithName:@"version" value:kZingVersion]];
        [items addObject:[NSURLQueryItem queryItemWithName:@"apiKey" value:kZingApiKey]];
        [items addObject:[NSURLQueryItem queryItemWithName:@"sig" value:sig]];
        comps.queryItems = items;

        NSURLSessionDataTask *task = [self.session dataTaskWithURL:comps.URL completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            if (err || !data) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(nil, err ?: [NSError errorWithDomain:@"ZingAPI" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"Không có dữ liệu"}]);
                });
                return;
            }
            NSError *jsonErr = nil;
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonErr];
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(json, jsonErr);
            });
        }];
        [task resume];
    }];
}

- (void)searchSongs:(NSString *)keyword completion:(void (^)(NSArray<ZingSong *> *, NSError *))completion {
    [self requestPath:@"/api/v2/search/multi" params:@{@"q": keyword ?: @""} withId:nil completion:^(NSDictionary *json, NSError *error) {
        if (error || ![json isKindOfClass:[NSDictionary class]]) {
            completion(@[], error);
            return;
        }
        NSDictionary *data = json[@"data"];
        NSArray *rawSongs = [data isKindOfClass:[NSDictionary class]] ? data[@"songs"] : nil;
        NSMutableArray<ZingSong *> *result = [NSMutableArray array];
        if ([rawSongs isKindOfClass:[NSArray class]]) {
            for (NSDictionary *item in rawSongs) {
                if (![item isKindOfClass:[NSDictionary class]]) continue;
                NSString *sid = item[@"encodeId"];
                if (!sid) continue;
                ZingSong *s = [[ZingSong alloc] init];
                s.songId = sid;
                s.title = item[@"title"] ?: @"Không rõ tên";
                s.artist = item[@"artistsNames"] ?: @"Nhiều ca sĩ";
                s.duration = [item[@"duration"] integerValue];
                s.isVip = ([item[@"streamingStatus"] integerValue] == 2);
                [result addObject:s];
            }
        }
        completion(result, nil);
    }];
}

- (void)getStreamURL:(NSString *)songId completion:(void (^)(NSURL *, NSError *))completion {
    [self requestPath:@"/api/v2/song/get/streaming" params:@{@"id": songId ?: @""} withId:songId completion:^(NSDictionary *json, NSError *error) {
        if (error || ![json isKindOfClass:[NSDictionary class]]) {
            completion(nil, error);
            return;
        }
        if ([json[@"err"] integerValue] != 0) {
            NSError *apiErr = [NSError errorWithDomain:@"ZingAPI" code:-2 userInfo:@{NSLocalizedDescriptionKey: json[@"msg"] ?: @"Không lấy được link phát"}];
            completion(nil, apiErr);
            return;
        }
        NSDictionary *data = json[@"data"];
        NSString *urlStr = [data isKindOfClass:[NSDictionary class]] ? data[@"128"] : nil;
        if (!urlStr || urlStr.length == 0) {
            NSError *vipErr = [NSError errorWithDomain:@"ZingAPI" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"Bài hát yêu cầu VIP hoặc không khả dụng"}];
            completion(nil, vipErr);
            return;
        }
        completion([NSURL URLWithString:urlStr], nil);
    }];
}

@end
