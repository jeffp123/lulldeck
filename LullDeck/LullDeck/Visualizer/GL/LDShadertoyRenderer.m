#import "LDShadertoyRenderer.h"
#import <OpenGL/gl3.h>

static NSString *const kVertexSource =
    @"#version 410 core\n"
     "void main() {\n"
     "    vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);\n"
     "    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);\n"
     "}\n";

typedef struct {
    GLuint program;
    GLint resolution, time, timeDelta, frame, mouse, date, sampleRate;
    GLint channel[4], channelResolution, channelTime;
    GLint bass, mid, treble, levelL, levelR, beat;
} LDPass;

@implementation LDShadertoyRenderer {
    NSString *_imageSource;
    NSString *_bufferSource;
    LDChannel _imageChannels[4];
    LDChannel _bufferChannels[4];
    LDPass _image;
    LDPass _buffer;
    GLuint _vao;
    GLuint _audioTexture;
    GLuint _blackTexture;
    GLuint _bufferTextures[2];
    GLuint _bufferFramebuffers[2];
    int _bufferWidth, _bufferHeight;
    int _latest;   // index of the most recently written Buffer A texture
    NSString *_errorMessage;
}

- (instancetype)initWithImageSource:(NSString *)imageSource
                      imageChannels:(NSArray<NSNumber *> *)imageChannels
                      bufferASource:(NSString *)bufferASource
                    bufferAChannels:(NSArray<NSNumber *> *)bufferAChannels {
    self = [super init];
    if (self) {
        _imageSource = [imageSource copy];
        _bufferSource = [bufferASource copy];
        for (int i = 0; i < 4; i++) {
            _imageChannels[i] = i < (int)imageChannels.count ? imageChannels[i].integerValue : LDChannelNone;
            _bufferChannels[i] = i < (int)bufferAChannels.count ? bufferAChannels[i].integerValue : LDChannelNone;
        }
    }
    return self;
}

- (NSString *)errorMessage {
    return _errorMessage;
}

#pragma mark - Setup

static GLuint compileShader(GLenum type, NSString *source, NSString **error) {
    GLuint shader = glCreateShader(type);
    const char *text = source.UTF8String;
    glShaderSource(shader, 1, &text, NULL);
    glCompileShader(shader);
    GLint ok = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        GLint length = 0;
        glGetShaderiv(shader, GL_INFO_LOG_LENGTH, &length);
        NSMutableData *log = [NSMutableData dataWithLength:(NSUInteger)MAX(length, 1)];
        glGetShaderInfoLog(shader, length, NULL, log.mutableBytes);
        *error = [[NSString alloc] initWithUTF8String:log.bytes] ?: @"Shader didn't compile.";
        glDeleteShader(shader);
        return 0;
    }
    return shader;
}

static BOOL buildPass(LDPass *pass, NSString *fragmentSource, NSString *label, NSString **error) {
    NSString *message = nil;
    GLuint vertex = compileShader(GL_VERTEX_SHADER, kVertexSource, &message);
    if (!vertex) { *error = [NSString stringWithFormat:@"Vertex shader: %@", message]; return NO; }
    GLuint fragment = compileShader(GL_FRAGMENT_SHADER, fragmentSource, &message);
    if (!fragment) {
        glDeleteShader(vertex);
        *error = [NSString stringWithFormat:@"%@: %@", label, message];
        return NO;
    }
    GLuint program = glCreateProgram();
    glAttachShader(program, vertex);
    glAttachShader(program, fragment);
    glLinkProgram(program);
    glDeleteShader(vertex);
    glDeleteShader(fragment);
    GLint linked = 0;
    glGetProgramiv(program, GL_LINK_STATUS, &linked);
    if (!linked) {
        GLint length = 0;
        glGetProgramiv(program, GL_INFO_LOG_LENGTH, &length);
        NSMutableData *log = [NSMutableData dataWithLength:(NSUInteger)MAX(length, 1)];
        glGetProgramInfoLog(program, length, NULL, log.mutableBytes);
        *error = [NSString stringWithFormat:@"%@ (link): %s", label, (const char *)log.bytes];
        glDeleteProgram(program);
        return NO;
    }
    pass->program = program;
    pass->resolution = glGetUniformLocation(program, "iResolution");
    pass->time = glGetUniformLocation(program, "iTime");
    pass->timeDelta = glGetUniformLocation(program, "iTimeDelta");
    pass->frame = glGetUniformLocation(program, "iFrame");
    pass->mouse = glGetUniformLocation(program, "iMouse");
    pass->date = glGetUniformLocation(program, "iDate");
    pass->sampleRate = glGetUniformLocation(program, "iSampleRate");
    pass->channelResolution = glGetUniformLocation(program, "iChannelResolution");
    pass->channelTime = glGetUniformLocation(program, "iChannelTime");
    for (int i = 0; i < 4; i++) {
        char name[16];
        snprintf(name, sizeof name, "iChannel%d", i);
        pass->channel[i] = glGetUniformLocation(program, name);
    }
    pass->bass = glGetUniformLocation(program, "iBass");
    pass->mid = glGetUniformLocation(program, "iMid");
    pass->treble = glGetUniformLocation(program, "iTreble");
    pass->levelL = glGetUniformLocation(program, "iLevelL");
    pass->levelR = glGetUniformLocation(program, "iLevelR");
    pass->beat = glGetUniformLocation(program, "iBeat");
    return YES;
}

- (BOOL)prepare {
    [self teardown];
    _errorMessage = nil;
    NSString *error = nil;
    if (!buildPass(&_image, _imageSource, @"Image", &error)) {
        _errorMessage = error;
        return NO;
    }
    if (_bufferSource && !buildPass(&_buffer, _bufferSource, @"Buffer A", &error)) {
        _errorMessage = error;
        [self teardown];
        _errorMessage = error;
        return NO;
    }
    glGenVertexArrays(1, &_vao);

    // The audio texture: 512 x 2, one byte per texel, linear, clamped (Shadertoy's music input).
    glGenTextures(1, &_audioTexture);
    glBindTexture(GL_TEXTURE_2D, _audioTexture);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_R8, LD_AUDIO_TEXTURE_WIDTH, 2, 0, GL_RED, GL_UNSIGNED_BYTE, NULL);
    [self setSampling];

    const uint8_t black[4] = {0, 0, 0, 255};
    glGenTextures(1, &_blackTexture);
    glBindTexture(GL_TEXTURE_2D, _blackTexture);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, black);
    [self setSampling];
    return YES;
}

- (void)setSampling {
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
}

/// (Re)creates the Buffer A ping-pong pair at the view's size, cleared to zero.
- (void)ensureBufferWidth:(int)width height:(int)height {
    if (!_bufferSource || (width == _bufferWidth && height == _bufferHeight && _bufferTextures[0])) return;
    if (_bufferTextures[0]) {
        glDeleteTextures(2, _bufferTextures);
        glDeleteFramebuffers(2, _bufferFramebuffers);
    }
    glGenTextures(2, _bufferTextures);
    glGenFramebuffers(2, _bufferFramebuffers);
    for (int i = 0; i < 2; i++) {
        glBindTexture(GL_TEXTURE_2D, _bufferTextures[i]);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA16F, width, height, 0, GL_RGBA, GL_HALF_FLOAT, NULL);
        [self setSampling];
        glBindFramebuffer(GL_FRAMEBUFFER, _bufferFramebuffers[i]);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, _bufferTextures[i], 0);
        glClearColor(0, 0, 0, 0);
        glClear(GL_COLOR_BUFFER_BIT);
    }
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    _bufferWidth = width;
    _bufferHeight = height;
    _latest = 0;
}

#pragma mark - Rendering

- (void)renderFrame:(const LDAudioFrame *)frame time:(double)time delta:(double)delta
         frameIndex:(int)frameIndex width:(int)width height:(int)height {
    glBindTexture(GL_TEXTURE_2D, _audioTexture);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, LD_AUDIO_TEXTURE_WIDTH, 1, GL_RED, GL_UNSIGNED_BYTE, frame->spectrum);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 1, LD_AUDIO_TEXTURE_WIDTH, 1, GL_RED, GL_UNSIGNED_BYTE, frame->waveform);

    glDisable(GL_BLEND);
    glDisable(GL_DEPTH_TEST);
    glBindVertexArray(_vao);

    if (_bufferSource) {
        [self ensureBufferWidth:width height:height];
        int write = 1 - _latest;
        glBindFramebuffer(GL_FRAMEBUFFER, _bufferFramebuffers[write]);
        glViewport(0, 0, width, height);
        [self drawPass:&_buffer channels:_bufferChannels bufferTexture:_bufferTextures[_latest]
                 frame:frame time:time delta:delta frameIndex:frameIndex width:width height:height];
        _latest = write;
    }

    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, width, height);
    [self drawPass:&_image channels:_imageChannels bufferTexture:_bufferSource ? _bufferTextures[_latest] : 0
             frame:frame time:time delta:delta frameIndex:frameIndex width:width height:height];
}

- (void)drawPass:(LDPass *)pass channels:(const LDChannel *)channels bufferTexture:(GLuint)bufferTexture
           frame:(const LDAudioFrame *)frame time:(double)time delta:(double)delta
      frameIndex:(int)frameIndex width:(int)width height:(int)height {
    glUseProgram(pass->program);
    float resolutions[12] = {0};
    for (int i = 0; i < 4; i++) {
        GLuint texture = _blackTexture;
        if (channels[i] == LDChannelAudio) {
            texture = _audioTexture;
            resolutions[i * 3] = LD_AUDIO_TEXTURE_WIDTH;
            resolutions[i * 3 + 1] = 2;
            resolutions[i * 3 + 2] = 1;
        } else if (channels[i] == LDChannelBufferA && bufferTexture) {
            texture = bufferTexture;
            resolutions[i * 3] = width;
            resolutions[i * 3 + 1] = height;
            resolutions[i * 3 + 2] = 1;
        }
        glActiveTexture(GL_TEXTURE0 + (GLenum)i);
        glBindTexture(GL_TEXTURE_2D, texture);
        if (pass->channel[i] >= 0) glUniform1i(pass->channel[i], i);
    }
    glActiveTexture(GL_TEXTURE0);

    if (pass->resolution >= 0) glUniform3f(pass->resolution, (float)width, (float)height, 1);
    if (pass->time >= 0) glUniform1f(pass->time, (float)time);
    if (pass->timeDelta >= 0) glUniform1f(pass->timeDelta, (float)delta);
    if (pass->frame >= 0) glUniform1i(pass->frame, frameIndex);
    if (pass->mouse >= 0) glUniform4f(pass->mouse, 0, 0, 0, 0);
    if (pass->sampleRate >= 0) glUniform1f(pass->sampleRate, frame->sampleRate);
    if (pass->channelResolution >= 0) glUniform3fv(pass->channelResolution, 4, resolutions);
    if (pass->channelTime >= 0) {
        float times[4] = {(float)time, (float)time, (float)time, (float)time};
        glUniform1fv(pass->channelTime, 4, times);
    }
    if (pass->date >= 0) {
        NSDateComponents *now = [NSCalendar.currentCalendar
            components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour |
                       NSCalendarUnitMinute | NSCalendarUnitSecond | NSCalendarUnitNanosecond
              fromDate:NSDate.date];
        float seconds = (float)(now.hour * 3600 + now.minute * 60 + now.second) + (float)now.nanosecond / 1e9f;
        glUniform4f(pass->date, (float)now.year, (float)(now.month - 1), (float)now.day, seconds);
    }
    if (pass->bass >= 0) glUniform1f(pass->bass, frame->bass);
    if (pass->mid >= 0) glUniform1f(pass->mid, frame->mid);
    if (pass->treble >= 0) glUniform1f(pass->treble, frame->treble);
    if (pass->levelL >= 0) glUniform1f(pass->levelL, frame->levelLeft);
    if (pass->levelR >= 0) glUniform1f(pass->levelR, frame->levelRight);
    if (pass->beat >= 0) glUniform1f(pass->beat, frame->beat);

    glDrawArrays(GL_TRIANGLES, 0, 3);
}

#pragma mark - Teardown

- (void)teardown {
    if (_image.program) glDeleteProgram(_image.program);
    if (_buffer.program) glDeleteProgram(_buffer.program);
    memset(&_image, 0, sizeof _image);
    memset(&_buffer, 0, sizeof _buffer);
    if (_vao) glDeleteVertexArrays(1, &_vao);
    if (_audioTexture) glDeleteTextures(1, &_audioTexture);
    if (_blackTexture) glDeleteTextures(1, &_blackTexture);
    if (_bufferTextures[0]) {
        glDeleteTextures(2, _bufferTextures);
        glDeleteFramebuffers(2, _bufferFramebuffers);
    }
    _vao = _audioTexture = _blackTexture = 0;
    _bufferTextures[0] = _bufferTextures[1] = 0;
    _bufferFramebuffers[0] = _bufferFramebuffers[1] = 0;
    _bufferWidth = _bufferHeight = 0;
}

@end
