// A visualizer engine's OpenGL side. Every call happens with the view's context current.
#pragma once
#import <Foundation/Foundation.h>
#import "LDAudioFrame.h"

NS_ASSUME_NONNULL_BEGIN

@protocol LDRenderer <NSObject>
/// Compiles shaders and creates GL objects. Returns NO and sets `errorMessage` on failure.
- (BOOL)prepare;
@property (nonatomic, readonly, nullable) NSString *errorMessage;
- (void)renderFrame:(const LDAudioFrame *)frame
               time:(double)time
              delta:(double)delta
         frameIndex:(int)frameIndex
              width:(int)width
             height:(int)height;
/// Deletes GL objects. Safe to call more than once.
- (void)teardown;
@end

NS_ASSUME_NONNULL_END
