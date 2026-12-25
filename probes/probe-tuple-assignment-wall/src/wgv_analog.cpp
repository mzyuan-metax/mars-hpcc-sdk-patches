/* wgv_analog.cpp —— W-GV 同类缺陷 SDK 内复现（不依赖 staged CCCL）
 *
 * M3_REPORT W-GV 精确形态：functor 值参 `cuda::std::tuple<v,v>` 被 hcThrust zip-ref
 * `tuple_of_iterator_references` 调用——无隐式转换（上游 CCCL 3.x 类型统一故天然收）。
 * 本格用 SDK 自有 thrust::tuple 复现同类「值参 tuple vs zip-ref」转换缺陷。
 */
#include <thrust/tuple.h>
#include <thrust/iterator/zip_iterator.h>
#include <thrust/iterator/counting_iterator.h>

/* W-GV 同构：functor 值参 tuple（cugraph error_check_utils.cuh:39 形态） */
struct pair_checker {
    bool operator()(thrust::tuple<int, int> p) const {   /* 值参——W-GV 触发点 */
        return thrust::get<0>(p) == thrust::get<1>(p);
    }
};

int main() {
    thrust::counting_iterator<int> first(0);
    auto zip_begin = thrust::make_zip_iterator(thrust::make_tuple(first, first));
    auto ref = *zip_begin;          /* -> tuple_of_iterator_references（zip-ref） */
    pair_checker chk;
    bool r = chk(ref);              /* zip-ref -> thrust::tuple<int,int> 值参：转换候选 */
    return r ? 0 : 1;
}
