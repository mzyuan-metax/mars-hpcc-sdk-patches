/* lib_user.cpp —— 跨 TU 引用（验证下游能否解析导出符号） */
#include "export_macro.h"
namespace probe_ns { namespace impl { int probe_exported_function(int); } }
int probe_caller(int x) { return probe_ns::impl::probe_exported_function(x); }
