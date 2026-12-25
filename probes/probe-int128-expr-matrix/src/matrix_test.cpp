/* matrix_test.cpp —— 逐格编译定界：哪一格触发 htcc 拒绝 */
#include "context_matrix.h"
#include <cstdio>

/* 逐格独立编译单元标记（便于逐格剥离） */
#ifdef TEST_CELL_1_TYPE_ONLY
  /* [格 1] 类型上下文：应 OK */
  using T = probe_type_only<probe_int128_t>::type;
  static_assert(std::is_same<T, __int128>::value, "cell1");
  int main() { T v = 7; return static_cast<int>(v) == 7 ? 0 : 1; }
#elif defined(TEST_CELL_2_ARITH)
  /* [格 2] 运算 */
  int main() { probe_int128_t a = 1, b = 2; return probe_arith(a, b) == 3 ? 0 : 1; }
#elif defined(TEST_CELL_3_CAST)
  /* [格 3] 转换 */
  int main() { probe_int128_t v = 42; return probe_cast_down(v) == 42 ? 0 : 1; }
#elif defined(TEST_CELL_4_ITER_DIFF)
  /* [格 4] 迭代器差值推导（类型层） */
  using DT = probe_difference_type<probe_counting_iter>;
  int main() { DT d{}; return static_cast<int>(sizeof(d)) > 0 ? 0 : 1; }
#elif defined(TEST_CELL_5_TEMPLATE_INSTANTIATION)
  /* [格 5] 模板实例化上下文（W-C1 确切形态）：int128 差值 → static_cast<size_type> */
  int main() {
      probe_counting_iter a{}, b{};
      long r = probe_for_each_like_distance(a, b);
      return r == 0 ? 0 : 1;
  }
#else
  int main() { std::printf("define TEST_CELL_N to compile a cell\n"); return 0; }
#endif
