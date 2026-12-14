// Runs a Shadertoy-style shader: an Image pass plus an optional Buffer A (ping-pong, RGBA16F).
// Sources arrive fully assembled (header, #line 1, user code, main) from Swift.
#pragma once
#import "LDRenderer.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LDChannel) {
    LDChannelNone = 0,
    LDChannelAudio = 1,
    LDChannelBufferA = 2,
};

@interface LDShadertoyRenderer : NSObject <LDRenderer>
- (instancetype)initWithImageSource:(NSString *)imageSource
                      imageChannels:(NSArray<NSNumber *> *)imageChannels
                      bufferASource:(nullable NSString *)bufferASource
                    bufferAChannels:(NSArray<NSNumber *> *)bufferAChannels NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
