#import "LDProjectMRenderer.h"
#import <OpenGL/gl3.h>
#include <dlfcn.h>
#include <stdbool.h>

// The few libprojectM 4 functions LullDeck uses (signatures from projectM-4/*.h, Dec 2026).
typedef struct projectm *projectm_handle;
static projectm_handle (*pm_create)(void);
static void (*pm_destroy)(projectm_handle);
static void (*pm_load_preset_file)(projectm_handle, const char *, bool);
static void (*pm_pcm_add_float)(projectm_handle, const float *, unsigned int, int);
static void (*pm_render_frame)(projectm_handle);
static void (*pm_set_window_size)(projectm_handle, size_t, size_t);
static void (*pm_set_texture_search_paths)(projectm_handle, const char **, size_t);
static void (*pm_set_preset_locked)(projectm_handle, bool);   // optional
static void (*pm_set_fps)(projectm_handle, int32_t);            // optional

static NSString *gLibraryPath;

static BOOL loadLibrary(void) {
    static BOOL loaded = NO;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *folder in LDProjectMRenderer.searchPaths) {
            NSArray<NSString *> *names = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil]
                filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'libprojectM-4' AND SELF ENDSWITH '.dylib'"]];
            // Prefer the unversioned name, then the shortest (libprojectM-4.dylib before libprojectM-4.4.dylib).
            names = [names sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
                return a.length < b.length ? NSOrderedAscending : a.length > b.length ? NSOrderedDescending : [a compare:b];
            }];
            for (NSString *name in names) {
                NSString *path = [folder stringByAppendingPathComponent:name];
                if ([name containsString:@"playlist"]) continue;
                void *handle = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
                if (!handle) {
                    NSLog(@"LullDeck: couldn't load %@: %s", path, dlerror());
                    continue;
                }
                pm_create = dlsym(handle, "projectm_create");
                pm_destroy = dlsym(handle, "projectm_destroy");
                pm_load_preset_file = dlsym(handle, "projectm_load_preset_file");
                pm_pcm_add_float = dlsym(handle, "projectm_pcm_add_float");
                pm_render_frame = dlsym(handle, "projectm_opengl_render_frame");
                pm_set_window_size = dlsym(handle, "projectm_set_window_size");
                pm_set_texture_search_paths = dlsym(handle, "projectm_set_texture_search_paths");
                pm_set_preset_locked = dlsym(handle, "projectm_set_preset_locked");
                pm_set_fps = dlsym(handle, "projectm_set_fps");
                if (pm_create && pm_destroy && pm_load_preset_file && pm_pcm_add_float && pm_render_frame &&
                    pm_set_window_size && pm_set_texture_search_paths) {
                    gLibraryPath = path;
                    loaded = YES;
                    return;
                }
                NSLog(@"LullDeck: %@ is missing projectM 4 functions", path);
                dlclose(handle);
            }
        }
    });
    return loaded;
}

@implementation LDProjectMRenderer {
    NSString *_presetPath;
    NSArray<NSString *> *_texturePaths;
    projectm_handle _projectM;
    int _width, _height;
    float *_pcm;
    NSString *_errorMessage;
}

static const NSInteger kMaxFramesPerRender = 4096;

+ (NSArray<NSString *> *)searchPaths {
    NSString *support = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject
                         stringByAppendingPathComponent:@"LullDeck/lib"];
    NSMutableArray *paths = [NSMutableArray array];
    if (support) [paths addObject:support];
    NSString *frameworks = NSBundle.mainBundle.privateFrameworksPath;
    if (frameworks) [paths addObject:frameworks];
    [paths addObjectsFromArray:@[@"/opt/homebrew/lib", @"/usr/local/lib"]];
    return paths;
}

+ (BOOL)isAvailable {
    return loadLibrary();
}

+ (NSString *)libraryPath {
    return loadLibrary() ? gLibraryPath : nil;
}

- (instancetype)initWithPresetPath:(NSString *)presetPath texturePaths:(NSArray<NSString *> *)texturePaths {
    self = [super init];
    if (self) {
        _presetPath = [presetPath copy];
        _texturePaths = [texturePaths copy];
        _pcm = calloc((size_t)kMaxFramesPerRender * 2, sizeof(float));
    }
    return self;
}

- (void)dealloc {
    free(_pcm);
}

- (NSString *)errorMessage {
    return _errorMessage;
}

- (BOOL)prepare {
    [self teardown];
    _errorMessage = nil;
    if (!loadLibrary()) {
        _errorMessage = @"libprojectM 4 isn't installed, so MilkDrop presets can't play.";
        return NO;
    }
    _projectM = pm_create();
    if (!_projectM) {
        _errorMessage = @"projectM couldn't start with this OpenGL context.";
        return NO;
    }
    NSUInteger count = _texturePaths.count;
    const char **paths = calloc(MAX(count, 1), sizeof(char *));
    for (NSUInteger i = 0; i < count; i++) paths[i] = _texturePaths[i].fileSystemRepresentation;
    pm_set_texture_search_paths(_projectM, paths, count);
    free(paths);
    if (pm_set_fps) pm_set_fps(_projectM, 60);
    // LullDeck chooses presets (click to cycle); don't let projectM switch on its own.
    if (pm_set_preset_locked) pm_set_preset_locked(_projectM, true);
    pm_load_preset_file(_projectM, _presetPath.fileSystemRepresentation, false);
    _width = _height = 0;
    return YES;
}

- (void)renderFrame:(const LDAudioFrame *)frame time:(double)time delta:(double)delta
         frameIndex:(int)frameIndex width:(int)width height:(int)height {
    if (!_projectM) return;
    if (width != _width || height != _height) {
        pm_set_window_size(_projectM, (size_t)width, (size_t)height);
        _width = width;
        _height = height;
    }
    if (self.pcmProvider) {
        NSInteger frames = self.pcmProvider(_pcm, kMaxFramesPerRender);
        if (frames > 0) pm_pcm_add_float(_projectM, _pcm, (unsigned int)frames, 2);
    }
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    pm_render_frame(_projectM);
}

- (void)teardown {
    if (_projectM) {
        pm_destroy(_projectM);
        _projectM = NULL;
    }
}

@end
