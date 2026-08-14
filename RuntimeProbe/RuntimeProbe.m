@import Foundation;

 __attribute__((constructor))
static void RuntimeProbeConstructor() {
    NSLog(@"runtime mode test succeed");
    setenv("LC_RUNTIME_MODE_TEST_LOADED", "1", 1);
}
