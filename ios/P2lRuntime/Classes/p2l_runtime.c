// CocoaPods 要有源文件才会生成框架。实际内容来自 lib/ 里的静态库，由 podspec 的 -force_load 链接进来。
int p2l_runtime_pod(void) { return 1; }
