#import "LDVisualizerView.h"
#import <OpenGL/gl3.h>
#import <QuartzCore/QuartzCore.h>
#include <string.h>

@implementation LDVisualizerView {
    CADisplayLink *_link;
    CFTimeInterval _start;
    CFTimeInterval _last;
    int _frameIndex;
    BOOL _needsPrepare;
    LDAudioFrame _frame;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    NSOpenGLPixelFormatAttribute attributes[] = {
        NSOpenGLPFAOpenGLProfile, NSOpenGLProfileVersion4_1Core,
        NSOpenGLPFAColorSize, 24,
        NSOpenGLPFAAlphaSize, 8,
        NSOpenGLPFADoubleBuffer,
        NSOpenGLPFAAccelerated,
        0,
    };
    NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes:attributes];
    self = [super initWithFrame:frameRect pixelFormat:format];
    if (self) {
        self.wantsBestResolutionOpenGLSurface = YES;
        _start = CACurrentMediaTime();
        memset(&_frame, 0, sizeof _frame);
        memset(_frame.waveform, 128, sizeof _frame.waveform);
    }
    return self;
}

- (void)dealloc {
    [_link invalidate];
    if (self.openGLContext) {
        [self.openGLContext makeCurrentContext];
        [_renderer teardown];
    }
}

- (void)prepareOpenGL {
    [super prepareOpenGL];
    GLint swapInterval = 1;
    [self.openGLContext setValues:&swapInterval forParameter:NSOpenGLContextParameterSwapInterval];
    _needsPrepare = YES;
}

- (void)setRenderer:(id<LDRenderer>)renderer {
    if (_renderer == renderer) return;
    if (self.openGLContext) {
        [self.openGLContext makeCurrentContext];
        [_renderer teardown];
    }
    _renderer = renderer;
    _needsPrepare = YES;
    _frameIndex = 0;
    [self setNeedsDisplay:YES];
}

- (void)setRunning:(BOOL)running {
    _running = running;
    [self updateDisplayLink];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self updateDisplayLink];
}

- (void)updateDisplayLink {
    if (self.window && _running) {
        if (!_link) {
            _link = [self displayLinkWithTarget:self selector:@selector(step:)];
            [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        }
    } else {
        [_link invalidate];
        _link = nil;
    }
}

- (void)step:(CADisplayLink *)link {
    // Don't spend GPU time on a hidden or fully covered window.
    if (self.isHiddenOrHasHiddenAncestor || !(self.window.occlusionState & NSWindowOcclusionStateVisible)) return;
    // Draw through drawRect: so it also works when AppKit makes the view layer-backed (SwiftUI does).
    [self setNeedsDisplay:YES];
}

- (void)renderNow {
    NSOpenGLContext *context = self.openGLContext;
    if (!context) return;
    [context makeCurrentContext];
    NSRect pixels = [self convertRectToBacking:self.bounds];
    int width = (int)pixels.size.width;
    int height = (int)pixels.size.height;
    if (width <= 0 || height <= 0) return;

    CFTimeInterval now = CACurrentMediaTime() - _start;
    double delta = _last > 0 ? now - _last : 1.0 / 60.0;
    _last = now;
    if (self.audioProvider) self.audioProvider(now, &_frame);

    if (_renderer && _needsPrepare) {
        _needsPrepare = NO;
        BOOL ok = [_renderer prepare];
        if (self.onPrepared) self.onPrepared(ok ? nil : _renderer.errorMessage);
    }
    glViewport(0, 0, width, height);
    if (_renderer && !_renderer.errorMessage) {
        [_renderer renderFrame:&_frame time:now delta:delta frameIndex:_frameIndex++ width:width height:height];
    } else {
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
    }
    [context flushBuffer];
}

- (void)reshape {
    [super reshape];
    [self.openGLContext update];
}

- (void)drawRect:(NSRect)dirtyRect {
    [self renderNow];
}

// Clicks count even when the window isn't key (the mini player panel never becomes key).
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return self.onClick != nil;
}

- (void)mouseDown:(NSEvent *)event {
    if (self.onClick) {
        self.onClick();
    } else {
        [super mouseDown:event];
    }
}

@end
