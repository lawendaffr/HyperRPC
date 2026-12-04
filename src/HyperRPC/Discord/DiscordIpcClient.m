#import "DiscordIpcClient.h"
#import <sys/socket.h>
#import <sys/un.h>
#import <poll.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <libkern/OSByteOrder.h>

static const int32_t HRDiscordMaxFrameBytes = 64 * 1024;

@interface HRDiscordIpcClient ()
@property (nonatomic, strong) NSLock *ioLock;
@property (nonatomic, assign) int socketFd;
@property (nonatomic, copy, nullable) NSString *connectedClientId;
@end

@implementation HRDiscordIpcClient

- (instancetype)init {
    self = [super init];
    if (self) {
        _ioLock = [[NSLock alloc] init];
        _socketFd = -1;
    }
    return self;
}

- (void)dealloc {
    [self close];
}

- (BOOL)isConnected {
    return self.socketFd >= 0;
}

+ (NSData *)encodeFrameWithOpcode:(HRDiscordOpcode)opcode payload:(NSData *)utf8Json {
    int32_t opLE = OSSwapHostToLittleInt32((int32_t)opcode);
    int32_t lenLE = OSSwapHostToLittleInt32((int32_t)utf8Json.length);

    NSMutableData *buffer = [NSMutableData dataWithCapacity:8 + utf8Json.length];
    [buffer appendBytes:&opLE length:4];
    [buffer appendBytes:&lenLE length:4];
    if (utf8Json.length > 0) {
        [buffer appendData:utf8Json];
    }
    return buffer;
}

+ (BOOL)tryDecodeHeader:(NSData *)header opcode:(HRDiscordOpcode *)outOpcode payloadLength:(int32_t *)outLength {
    if (header.length < 8) {
        if (outOpcode) *outOpcode = HRDiscordOpcodeClose;
        if (outLength) *outLength = 0;
        return NO;
    }

    int32_t rawOp = 0;
    int32_t rawLen = 0;
    [header getBytes:&rawOp range:NSMakeRange(0, 4)];
    [header getBytes:&rawLen range:NSMakeRange(4, 4)];

    int32_t op = OSSwapLittleToHostInt32(rawOp);
    int32_t len = OSSwapLittleToHostInt32(rawLen);

    if (outOpcode) *outOpcode = (HRDiscordOpcode)op;
    if (outLength) *outLength = len;

    return (len >= 0 && len <= HRDiscordMaxFrameBytes);
}

+ (NSArray<NSString *> *)candidateSocketDirectories {
    NSDictionary<NSString *, NSString *> *env = [[NSProcessInfo processInfo] environment];
    NSMutableArray<NSString *> *dirs = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];

    void (^addDir)(NSString *) = ^(NSString *raw) {
        if (raw.length == 0) return;
        NSString *cleaned = [raw stringByStandardizingPath];
        while (cleaned.length > 1 && [cleaned hasSuffix:@"/"]) {
            cleaned = [cleaned substringToIndex:cleaned.length - 1];
        }
        if (cleaned.length > 0 && ![seen containsObject:cleaned]) {
            [seen addObject:cleaned];
            [dirs addObject:cleaned];
        }
    };

    addDir(env[@"XDG_RUNTIME_DIR"]);
    addDir(env[@"TMPDIR"]);
    addDir(NSTemporaryDirectory());
    addDir(env[@"TMP"]);
    addDir(env[@"TEMP"]);
    addDir(@"/tmp");

    return dirs;
}

- (BOOL)setActivityWithClientId:(NSString *)clientId
                      targetPid:(pid_t)targetPid
                       activity:(HRDiscordActivityPayload *)activity {
    NSString *trimmedClientId = [clientId stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmedClientId.length == 0) {
        return NO;
    }

    [self.ioLock lock];
    @try {
        if (!self.isConnected || ![self.connectedClientId isEqualToString:trimmedClientId]) {
            [self disconnectLocked];
            if (![self connectLockedWithClientId:trimmedClientId]) {
                return NO;
            }
        }

        pid_t pidToReport = targetPid > 0 ? targetPid : getpid();
        NSString *nonce = [[NSUUID UUID].UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString;

        NSDictionary *frameDict = @{
            @"cmd": @"SET_ACTIVITY",
            @"args": @{
                @"pid": @(pidToReport),
                @"activity": [activity toJSONDictionary],
            },
            @"nonce": nonce,
        };

        NSError *err = nil;
        NSData *jsonBytes = [NSJSONSerialization dataWithJSONObject:frameDict options:0 error:&err];
        if (err || !jsonBytes) {
            return NO;
        }

        BOOL sent = [self writeAndDrainResponseLockedWithOpcode:HRDiscordOpcodeFrame
                                                        payload:jsonBytes
                                                      timeoutMs:2000];
        if (!sent) {
            [self disconnectLocked];
            return NO;
        }

        return YES;
    } @finally {
        [self.ioLock unlock];
    }
}

- (void)clearActivity {
    [self.ioLock lock];
    @try {
        if (self.isConnected) {
            NSString *nonce = [[NSUUID UUID].UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString;
            NSDictionary *clearDict = @{
                @"cmd": @"SET_ACTIVITY",
                @"args": @{
                    @"pid": @(getpid()),
                    @"activity": [NSNull null],
                },
                @"nonce": nonce,
            };

            NSData *jsonBytes = [NSJSONSerialization dataWithJSONObject:clearDict options:0 error:nil];
            if (jsonBytes) {
                [self writeAndDrainResponseLockedWithOpcode:HRDiscordOpcodeFrame
                                                    payload:jsonBytes
                                                  timeoutMs:500];
            }
        }
        [self disconnectLocked];
    } @finally {
        [self.ioLock unlock];
    }
}

- (void)close {
    [self.ioLock lock];
    @try {
        [self disconnectLocked];
    } @finally {
        [self.ioLock unlock];
    }
}

#pragma mark - Private Locked Helpers

- (BOOL)connectLockedWithClientId:(NSString *)clientId {
    NSArray<NSString *> *baseDirs = [HRDiscordIpcClient candidateSocketDirectories];
    NSFileManager *fm = [NSFileManager defaultManager];

    for (NSString *dir in baseDirs) {
        for (int i = 0; i < 10; i++) {
            NSString *sockPath = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"discord-ipc-%d", i]];
            if (![fm fileExistsAtPath:sockPath]) {
                continue;
            }

            int fd = [self openUnixSocketAtPath:sockPath timeoutMs:250];
            if (fd < 0) {
                continue;
            }

            self.socketFd = fd;

            NSDictionary *handshake = @{
                @"v": @(1),
                @"client_id": clientId,
            };
            NSData *handshakeBytes = [NSJSONSerialization dataWithJSONObject:handshake options:0 error:nil];
            if (handshakeBytes && [self writeAndDrainResponseLockedWithOpcode:HRDiscordOpcodeHandshake
                                                                      payload:handshakeBytes
                                                                    timeoutMs:2000]) {
                self.connectedClientId = clientId;
                return YES;
            }

            [self disconnectLocked];
        }
    }

    return NO;
}

- (int)openUnixSocketAtPath:(NSString *)path timeoutMs:(int)timeoutMs {
    const char *cPath = path.fileSystemRepresentation;
    if (!cPath) {
        return -1;
    }

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(cPath) >= sizeof(addr.sun_path)) {
        return -1;
    }
    strncpy(addr.sun_path, cPath, sizeof(addr.sun_path) - 1);

    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) {
        return -1;
    }

    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));

    int flags = fcntl(fd, F_GETFL, 0);
    if (flags >= 0) {
        fcntl(fd, F_SETFL, flags | O_NONBLOCK);
    }

    int rc = connect(fd, (struct sockaddr *)&addr, sizeof(addr));
    if (rc < 0) {
        if (errno != EINPROGRESS) {
            close(fd);
            return -1;
        }

        struct pollfd pfd;
        pfd.fd = fd;
        pfd.events = POLLOUT;
        pfd.revents = 0;

        int prc = poll(&pfd, 1, timeoutMs);
        if (prc <= 0) {
            close(fd);
            return -1;
        }

        int soErr = 0;
        socklen_t soLen = sizeof(soErr);
        if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &soLen) < 0 || soErr != 0) {
            close(fd);
            return -1;
        }
    }

    return fd;
}

- (BOOL)writeExactLocked:(const uint8_t *)bytes length:(size_t)length timeoutMs:(int)timeoutMs {
    if (self.socketFd < 0) return NO;

    size_t sent = 0;
    while (sent < length) {
        struct pollfd pfd;
        pfd.fd = self.socketFd;
        pfd.events = POLLOUT;
        pfd.revents = 0;

        int prc = poll(&pfd, 1, timeoutMs);
        if (prc <= 0) {
            return NO;
        }

        ssize_t n = send(self.socketFd, bytes + sent, length - sent, 0);
        if (n < 0) {
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == EWOULDBLOCK) continue;
            return NO;
        }
        if (n == 0) {
            return NO;
        }
        sent += (size_t)n;
    }

    return YES;
}

- (BOOL)readExactLocked:(uint8_t *)dest length:(size_t)length timeoutMs:(int)timeoutMs {
    if (self.socketFd < 0) return NO;

    size_t received = 0;
    while (received < length) {
        struct pollfd pfd;
        pfd.fd = self.socketFd;
        pfd.events = POLLIN;
        pfd.revents = 0;

        int prc = poll(&pfd, 1, timeoutMs);
        if (prc <= 0) {
            return NO;
        }

        ssize_t n = recv(self.socketFd, dest + received, length - received, 0);
        if (n < 0) {
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == EWOULDBLOCK) continue;
            return NO;
        }
        if (n == 0) {
            return NO;
        }
        received += (size_t)n;
    }

    return YES;
}

- (BOOL)writeAndDrainResponseLockedWithOpcode:(HRDiscordOpcode)opcode
                                      payload:(NSData *)utf8Payload
                                    timeoutMs:(int)timeoutMs {
    if (self.socketFd < 0) return NO;

    NSData *packet = [HRDiscordIpcClient encodeFrameWithOpcode:opcode payload:utf8Payload];
    if (![self writeExactLocked:(const uint8_t *)packet.bytes length:packet.length timeoutMs:timeoutMs]) {
        return NO;
    }

    while (YES) {
        uint8_t headerBytes[8];
        if (![self readExactLocked:headerBytes length:8 timeoutMs:timeoutMs]) {
            return NO;
        }

        NSData *headerData = [NSData dataWithBytesNoCopy:headerBytes length:8 freeWhenDone:NO];
        HRDiscordOpcode replyOp = HRDiscordOpcodeClose;
        int32_t replyLen = 0;
        if (![HRDiscordIpcClient tryDecodeHeader:headerData opcode:&replyOp payloadLength:&replyLen]) {
            return NO;
        }

        NSMutableData *replyPayload = [NSMutableData dataWithLength:(NSUInteger)replyLen];
        if (replyLen > 0) {
            if (![self readExactLocked:(uint8_t *)replyPayload.mutableBytes length:(size_t)replyLen timeoutMs:timeoutMs]) {
                return NO;
            }
        }

        if (replyOp == HRDiscordOpcodePing) {
            NSData *pong = [HRDiscordIpcClient encodeFrameWithOpcode:HRDiscordOpcodePong payload:replyPayload];
            if (![self writeExactLocked:(const uint8_t *)pong.bytes length:pong.length timeoutMs:timeoutMs]) {
                return NO;
            }
            continue;
        }

        if (replyOp == HRDiscordOpcodeClose) {
            return NO;
        }

        NSString *replyJson = [[NSString alloc] initWithData:replyPayload encoding:NSUTF8StringEncoding];
        if (replyJson && [replyJson rangeOfString:@"\"evt\":\"ERROR\"" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            return NO;
        }

        return YES;
    }
}

- (void)disconnectLocked {
    self.connectedClientId = nil;
    if (self.socketFd >= 0) {
        NSData *emptyObj = [@"{}" dataUsingEncoding:NSUTF8StringEncoding];
        NSData *closePacket = [HRDiscordIpcClient encodeFrameWithOpcode:HRDiscordOpcodeClose payload:emptyObj];
        [self writeExactLocked:(const uint8_t *)closePacket.bytes length:closePacket.length timeoutMs:100];
        close(self.socketFd);
        self.socketFd = -1;
    }
}

@end
