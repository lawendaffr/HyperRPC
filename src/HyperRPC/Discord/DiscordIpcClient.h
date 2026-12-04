#import <Foundation/Foundation.h>
#import "DiscordModels.h"

NS_ASSUME_NONNULL_BEGIN

/// Ultra-lightweight macOS Discord IPC Unix domain socket client (discord-ipc-0..9).
/// Supports dynamic switching between Discord Client IDs with zero external dependencies.
@interface HRDiscordIpcClient : NSObject

@property (nonatomic, readonly) BOOL isConnected;
@property (nonatomic, copy, readonly, nullable) NSString *connectedClientId;

/// Encodes a Discord IPC binary frame: [int32 LE opcode][int32 LE length][UTF-8 JSON].
+ (NSData *)encodeFrameWithOpcode:(HRDiscordOpcode)opcode payload:(NSData *)utf8Json;

/// Decodes an 8-byte Discord IPC little-endian header.
+ (BOOL)tryDecodeHeader:(NSData *)header opcode:(HRDiscordOpcode *)outOpcode payloadLength:(int32_t *)outLength;

/// Candidate Unix socket directories on macOS ($XDG_RUNTIME_DIR, $TMPDIR, $TMP, $TEMP, /tmp).
+ (NSArray<NSString *> *)candidateSocketDirectories;

- (BOOL)setActivityWithClientId:(NSString *)clientId
                      targetPid:(pid_t)targetPid
                       activity:(HRDiscordActivityPayload *)activity;

- (void)clearActivity;
- (void)close;

@end

NS_ASSUME_NONNULL_END
