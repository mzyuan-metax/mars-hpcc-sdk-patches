/* lib_impl.cpp —— 定义被导出宏标注的符号（hidden preset 下应导出为 DEFAULT） */
#include "export_macro.h"

namespace probe_ns {
PROBE_EXPORT int probe_exported_function(int x) { return x + 1; }
PROBE_EXPORT int probe_exported_helper(int x)  { return x * 2; }
} /* namespace probe_ns */
