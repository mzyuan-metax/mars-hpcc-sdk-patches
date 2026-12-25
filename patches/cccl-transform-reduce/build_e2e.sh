#!/bin/bash
# cuco 手术包——e2e 编译脚本（真机 cu-bridge 链；CPU 限核 taskset -c 0-7 nice 10）
# 用法（真机）：TREE=<手术树目录> ./build_e2e.sh [s2|s3|s4|s5|all]
# 产物：bin/<test>；日志：logs/<test>_compile.log
set -u
export CUDA_HOME=$HOME/fa-cudir
export HPCC_PATH=/opt/hpcc
export PATH=$CUDA_HOME/bin:$HPCC_PATH/htgpu_llvm/bin:/opt/hpcc/bin:$PATH
export HTCC_TOOLCHAIN_PROGRAM_TIMEOUT=1200
export CUCC_TARGETS=htcore1000
export LD_LIBRARY_PATH=/opt/hpcc/ompi/lib:/opt/hpcc/lib64:/opt/hpcc/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
cd "$(dirname "$0")"

TREE="${TREE:-$PWD/cuco-surgery-tree}"
[ -d "$TREE/include/cuco" ] || { echo "FATAL: 手术树不存在: $TREE（先跑 apply_surgery.sh）"; exit 1; }
LIM="taskset -c 0-7 nice -n 10"
NVCC_FLAGS="-std=c++17 --expt-relaxed-constexpr --expt-extended-lambda"

# include 栈（顺序即优先级；铁律：fa-cudir 旧树后端目录 detail/libcxx/include 禁上 -I）：
#   1. overlay-hash   —— cuda::hash murmurhash3_32 shim（必须最先：顶替 cccl cuda/functional，
#                        后者无 cuda::hash；shim 自行转发 cccl 的 proclaim_return_type）
#   2. cccl 树        —— cuda/std 真头（tuple/optional/__algorithm/… 3.x 内容代际）
#   3. overlay-include —— cccl 缺项：cuda/{stream,utility,barrier,iterator,graph_spike_ext}
#                        + cuda/std/algorithm 顶层 wrapper（旧树 backup：__algorithm min/max、
#                        __cccl/ptx_isa 桩——cccl 真头在位时被遮蔽、不生效）
#   4. 手术树 cuco     —— P1/P2 手术后源码
#   5. /opt/hpcc/include —— hcCUB/thrust 等供应商头
INC="-I$PWD/overlay-hash -I$CUDA_HOME/include/cccl -I$PWD/overlay-include -I$TREE/include -I$HPCC_PATH/include"

mkdir -p bin logs
TARGET="${1:-all}"
rc=0
for t in s2_cuco_shim_map s3_cuco_shim_set s4_hash_e2e s5_warp64_container s6_traversal; do
  [ "$TARGET" = "all" ] || [ "$TARGET" = "${t%%_*}" ] || continue
  echo "=== compile $t ==="
  if $LIM nvcc $NVCC_FLAGS $INC "tests/$t.cu" -o "bin/$t" 2> "logs/${t}_compile.log"; then
    echo "$t COMPILE-OK"
  else
    echo "$t COMPILE-FAIL (logs/${t}_compile.log)"
    grep -E "error" "logs/${t}_compile.log" | head -8
    rc=1
  fi
done
exit $rc
