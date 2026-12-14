// Renders a MilkDrop preset with libprojectM 4, loaded at runtime with dlopen so LullDeck builds
// and runs without it (MilkDrop is simply hidden then). projectM is LGPL-2.1, dynamically linked.
#pragma once
#import "LDRenderer.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDProjectMRenderer : NSObject <LDRenderer>
/// Loads libprojectM-4 on first use; YES if it and every function LullDeck needs were found.
@property (class, nonatomic, readonly) BOOL isAvailable;
/// Where the library was found, for Settings.
@property (class, nonatomic, readonly, nullable) NSString *libraryPath;
/// The folders searched, in order.
@property (class, nonatomic, readonly) NSArray<NSString *> *searchPaths;

- (instancetype)initWithPresetPath:(NSString *)presetPath
                      texturePaths:(NSArray<NSString *> *)texturePaths NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Fills `destination` with up to `maxFrames` interleaved stereo frames not yet sent; returns the count.
@property (nonatomic, copy, nullable) NSInteger (^pcmProvider)(float *destination, NSInteger maxFrames);
@end

NS_ASSUME_NONNULL_END
