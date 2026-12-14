// An OpenGL 4.1 core view that drives an LDRenderer from the screen's display link.
// All OpenGL lives in Objective-C so Swift never touches the deprecated GL API.
#pragma once
#import <AppKit/AppKit.h>
#import "LDRenderer.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDVisualizerView : NSOpenGLView
@property (nonatomic, strong, nullable) id<LDRenderer> renderer;
/// Called once per rendered frame, before rendering, to fill in the audio data.
@property (nonatomic, copy, nullable) void (^audioProvider)(double time, LDAudioFrame *frame);
@property (nonatomic, copy, nullable) void (^onClick)(void);
/// Called after the renderer is prepared: nil on success, else the compile error.
@property (nonatomic, copy, nullable) void (^onPrepared)(NSString * _Nullable error);
/// Rendering runs only while this is YES and the window is visible.
@property (nonatomic) BOOL running;
@end

NS_ASSUME_NONNULL_END
