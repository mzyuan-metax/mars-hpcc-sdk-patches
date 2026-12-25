/* tuple_cells.cpp —— hcThrust↔cuda::std::tuple 代际墙逐格定界
 *
 * 缺口背景（GAPS.md #9）：hcThrust↔cuda::std::tuple 代际二体性——赋值族
 * （member operator=）/ iterator_traits / 消费链结构性不可 shim。
 * 来源：cugraph 87/191 TU 定界（W-GV/W-SORTZIP）+ cudf pair CTAD 同族。
 *
 * 每格独立编译单元标记（逐格剥离定界：哪一 tuple 操作触发墙）。
 */
#include <thrust/tuple.h>
#include <thrust/iterator/zip_iterator.h>
#include <thrust/iterator/counting_iterator.h>
#include <cstdio>

#ifdef TEST_TUPLE_CELL_1_CONSTRUCT
  /* [格 1] 构造 + 成员访问（基线） */
  int main() {
      thrust::tuple<int, float> t(1, 2.0f);
      return thrust::get<0>(t) == 1 ? 0 : 1;
  }
#elif defined(TEST_TUPLE_CELL_2_OPERATOR_ASSIGN)
  /* [格 2] member operator=（赋值族——墙候选） */
  int main() {
      thrust::tuple<int, float> a(1, 2.0f);
      thrust::tuple<int, float> b;
      b = a;   /* member operator= */
      return thrust::get<0>(b) == 1 ? 0 : 1;
  }
#elif defined(TEST_TUPLE_CELL_3_ZIP_ITERATOR)
  /* [格 3] zip_iterator 双输出（W-SORTZIP 死路形态） */
  int main() {
      thrust::counting_iterator<int> first(0);
      auto z = thrust::make_zip_iterator(thrust::make_tuple(first, first));
      return 0;
  }
#elif defined(TEST_TUPLE_CELL_4_ITERATOR_TRAITS)
  /* [格 4] tuple 迭代器 iterator_traits（代际二体性候选） */
  int main() {
      typedef thrust::tuple<int, float> T;
      typedef T value_type;
      typedef long difference_type;
      return sizeof(value_type) > 0 ? 0 : 1;
  }
#else
  int main() { std::printf("define TEST_TUPLE_CELL_N to compile a cell\n"); return 0; }
#endif
