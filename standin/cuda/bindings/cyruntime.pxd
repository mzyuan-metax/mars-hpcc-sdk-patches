# SPDX-License-Identifier: Apache-2.0
#
# cuda.bindings.cyruntime stand-in for the Mars HTHPCC platform (compile-time
# Cython declarations only).
#
# Declaration style mirrors upstream cuda-bindings' generated cyruntime.pxd:
# handle types use the quoted-name ctypedef form so generated C code refers to
# the C type names directly; on this platform those names are provided by the
# CUDA-compatibility bridge headers (cuda_runtime_api.h -> bridge -> hc
# runtime), which map cuda* identifiers onto the platform runtime.
#
# Enum members are declared without explicit values inside cdef extern blocks
# so their values are resolved by the C compiler from the bridge headers
# (single source of truth; e.g. cudaStreamLegacy maps to the platform's
# all-threads stream constant, cudaErrorCudartUnloading to the platform's
# deinitialized error code).

cdef extern from "cuda_runtime_api.h":
    # Opaque underlying handle structs. The bridge maps cudaStream_t/cudaMemPool_t
    # onto the platform runtime stream/pool handle types; these declarations give
    # Cython a stable type identity. The struct tags MUST match the SDK's real
    # underlying types (hcStream_t = struct HCstream_st*, hcMemPool_t =
    # struct ihcMemPool_t*): Cython emits `typedef <tag>* <C-name>;` and the
    # bridge macro renames it to the hc typedef — an identical redundant
    # typedef is legal C++, a mismatched one is a conflict.
    cdef struct HCstream_st:
        pass
    cdef struct ihcMemPool_t:
        pass

ctypedef HCstream_st* cudaStream_t 'cudaStream_t'
ctypedef ihcMemPool_t* cudaMemPool_t 'cudaMemPool_t'

cdef extern from "cuda_runtime_api.h":
    cdef enum cudaError:
        cudaSuccess
        cudaErrorInvalidValue
        cudaErrorMemoryAllocation
        cudaErrorInitializationError
        cudaErrorDeinitialized
        cudaErrorCudartUnloading
        cudaErrorInvalidDevicePointer
        cudaErrorInvalidDeviceFunction
        cudaErrorNoDevice
        cudaErrorInvalidDevice
        cudaErrorDeviceUninitialized
        cudaErrorNotSupported
        cudaErrorStreamCaptureUnsupported

    ctypedef cudaError cudaError_t

    cdef enum cudaMemcpyKind:
        cudaMemcpyHostToHost
        cudaMemcpyHostToDevice
        cudaMemcpyDeviceToHost
        cudaMemcpyDeviceToDevice
        cudaMemcpyDefault

    cdef enum:
        cudaStreamDefault
        cudaStreamNonBlocking

    # Stream handle constants: the bridge maps these onto platform stream
    # handles; reference them by C name (do not hardcode values).
    cdef enum:
        cudaStreamLegacy
        cudaStreamPerThread

    cdef cudaError_t cudaMemcpyAsync(void* dst,
                                     const void* src,
                                     size_t count,
                                     cudaMemcpyKind kind,
                                     cudaStream_t stream) nogil