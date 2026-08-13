#import <Foundation/Foundation.h>

__attribute__((constructor))
static void TweakLoaderConstructor() {
    const char *tweakFolderC = getenv("LC_GLOBAL_TWEAKS_FOLDER");
    unsetenv("LC_GLOBAL_TWEAKS_FOLDER");
    (void)tweakFolderC;
    NSLog(@"External tweak loading is disabled in this build");
}
