/* thrust/system/cuda/execution_policy.h — Mars HTHPCC port compat override.
 *
 * The SDK's hcThrust renamed the CUDA execution-policy backend namespace
 * cuda_cub -> hc_cub (thrust/system/hc/...). The cu-bridge soft-links
 * <thrust/system/cuda/execution_policy.h> to the hc header, but that only
 * defines thrust::hc_cub. rmm's exec_policy.hpp (the sole consumer across
 * cudf + rmm + cuco + kvikio + rapids-logger) uses the NVIDIA names
 * thrust::cuda_cub::{execute_on_stream_base, execute_on_stream_nosync_base}.
 *
 * mars-compat is FIRST on the include path, so this file shadows the bridge's
 * soft-link for that one header: it pulls in the hc backend (defining hc_cub)
 * and aliases the NVIDIA namespace name, leaving rmm/cudf sources unmodified.
 *
 * Verified: hc/execution_policy.h -> hc/detail/par.h defines both base classes
 * in namespace thrust::hc_cub; hcThrust's thrust::detail::execute_with_allocator
 * (which rmm wraps) is hc-native, so the resulting rmm::exec_policy is a
 * hcThrust-native policy accepted by hcThrust algorithms.
 */
#pragma once

#include <thrust/system/hc/execution_policy.h>

namespace thrust {
/* NVIDIA execution-policy backend name -> hc backend. */
namespace cuda_cub = hc_cub;
/* NVIDIA public policy accessor namespace thrust::cuda::{par,par_nosync}
 * (rmm exec_policy.cpp) -> thrust::hc::{par,par_nosync} (par.h
 * re-exports them from hc_cub). */
namespace cuda = hc;
} // namespace thrust