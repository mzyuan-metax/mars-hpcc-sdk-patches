# 配方：htcc namespace-visibility 传播缺陷的构建侧修复

**缺口**（GAPS.md #8）：htcc 不传播 `CXX_VISIBILITY_PRESET hidden` + namespace 导出宏
到目标定义——g++ 把 hidden preset + 导出宏传播为 DEFAULT，htcc 不传播 → 定义落成
HIDDEN，下游 cimport / 跨 TU 链接未定义。

**实证**：cudf-mars P86（pylibcudf 加载期墙：libcudf.so 导出符号 2057 → 修复后 3826）；
cuml-mars W-C5（namespace visibility 失效）同族。跨项目 2/2。

**规避（构建侧门控，一行改动）**：

```cmake
# 消费项目 CMake：把 hidden preset 改 default（htcc 工具链下）
set_target_properties(<target> PROPERTIES
  CXX_VISIBILITY_PRESET default
  CUDA_VISIBILITY_PRESET default)
# 或全局：set(CMAKE_CXX_VISIBILITY_PRESET default)
```

**验证方法**：

1. `nm -D --defined-only lib<target>.so | wc -l` 对比修复前后导出符号数；
2. 下游 `ctypes.CDLL` / cimport 加载 + 符号解析冒烟；
3. 数值对拍（修复只改可见性，不改语义——对拍应逐位一致）。

**适用条件**：目标库以 hidden preset 编译且依赖 namespace 导出宏传播；htcc 工具链
（g++ 直编的 host-only TU 无此问题——传播行为差异在 htcc 侧）。

**回退条件**：default preset 增大动态符号表面——若目标库有严格符号隔离需求
（插件式加载），改用显式 `__attribute__((visibility("default")))` 标注导出符号
（逐符号白名单），不要全局放开。

**来源**：cudf-mars（P86）/ cuml-mars（W-C5）；台账链接见根 GAPS.md。
