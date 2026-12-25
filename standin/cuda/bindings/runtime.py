# SPDX-License-Identifier: Apache-2.0
"""cuda.bindings.runtime stand-in for the Mars HTHPCC platform.

Provides the ``cuda.bindings.runtime`` Python surface consumed by RAPIDS
Python bindings, implemented with ctypes against the platform runtime
(``libhcruntime.so``). Semantics mirror upstream cuda-bindings:
``(status, result)`` tuple returns and error enums mirroring the runtime
error codes (the platform runtime error values are identical to the
CUDA error code values).

This is a platform stand-in, not a re-implementation of NVIDIA's
cuda-bindings: only the API surface actually used by rmm is provided.
Device attribute values are the platform runtime's values (which differ
from NVIDIA CUDA values for some attributes); they were extracted from
the installed SDK headers on 2026-12-22 (SDK 3.10.2.6).
"""

import ctypes
from enum import IntEnum

__all__ = [
    "cudaError_t",
    "cudaDeviceAttr",
    "cudaMemRangeAttribute",
    "cudaDeviceProp",
    "cudaMemPool_t",
    "cudaCpuDeviceId",
    "cudaGetErrorName",
    "cudaGetErrorString",
    "cudaDriverGetVersion",
    "cudaRuntimeGetVersion",
    "getLocalRuntimeVersion",
    "cudaGetDevice",
    "cudaSetDevice",
    "cudaGetDeviceCount",
    "cudaDeviceGetAttribute",
    "cudaGetDeviceProperties",
    "cudaDeviceGetDefaultMemPool",
    "cudaMemRangeGetAttribute",
    "cudaMemAllocationType",
    "cudaMemLocationType",
    "cudaMemAllocationHandleType",
    "cudaMemPoolProps",
    "cudaMemLocation",
    "cudaMemPoolCreate",
    "cudaMemPoolDestroy",
    "cudaInvalidDeviceId",
]

# Reference to the host CPU as a "device" location (used with
# cudaMemAdvise/cudaMemPrefetchAsync host locations).
cudaCpuDeviceId = -1

# Platform "invalid device id" sentinel (hcInvalidDeviceId, SDK header:
# ((int)-2)); returned by range-attribute queries for un-advised memory.
cudaInvalidDeviceId = -2


class cudaError_t(IntEnum):
    """Runtime error codes (platform runtime values == CUDA error values)."""

    cudaSuccess = 0
    cudaErrorInvalidValue = 1
    cudaErrorMemoryAllocation = 2
    cudaErrorInitializationError = 3
    cudaErrorDeinitialized = 4
    cudaErrorProfilerDisabled = 5
    cudaErrorProfilerNotInitialized = 6
    cudaErrorProfilerAlreadyStarted = 7
    cudaErrorProfilerAlreadyStopped = 8
    cudaErrorInvalidConfiguration = 9
    cudaErrorInvalidPitchValue = 12
    cudaErrorInvalidSymbol = 13
    cudaErrorInvalidHostPointer = 16
    cudaErrorInvalidDevicePointer = 17
    cudaErrorInvalidTexture = 18
    cudaErrorInvalidTextureBinding = 19
    cudaErrorInvalidChannelDescriptor = 20
    cudaErrorInvalidMemcpyDirection = 21
    cudaErrorAddressOfConstant = 22
    cudaErrorTextureFetchFailed = 23
    cudaErrorTextureNotBound = 24
    cudaErrorSynchronizationError = 25
    cudaErrorInvalidFilterSetting = 26
    cudaErrorInvalidNormSetting = 27
    cudaErrorMixedDeviceExecution = 28
    cudaErrorNotYetImplemented = 31
    cudaErrorMemoryValueTooLarge = 32
    cudaErrorStubLibrary = 34
    cudaErrorInsufficientDriver = 35
    cudaErrorCallRequiresNewerDriver = 36
    cudaErrorInvalidSurface = 37
    cudaErrorDuplicateVariableName = 43
    cudaErrorDuplicateTextureName = 44
    cudaErrorDuplicateSurfaceName = 45
    cudaErrorDevicesUnavailable = 46
    cudaErrorIncompatibleDriverContext = 49
    cudaErrorMissingConfiguration = 52
    cudaErrorPriorLaunchFailure = 53
    cudaErrorLaunchMaxDepthExceeded = 65
    cudaErrorLaunchFileScopedTex = 66
    cudaErrorLaunchFileScopedSurf = 67
    cudaErrorSyncDepthExceeded = 68
    cudaErrorLaunchPendingCountExceeded = 69
    cudaErrorInvalidDeviceFunction = 98
    cudaErrorNoDevice = 100
    cudaErrorInvalidDevice = 101
    cudaErrorDeviceNotLicensed = 102
    cudaErrorSoftwareValidityNotEstablished = 103
    cudaErrorStartupFailure = 127
    cudaErrorInvalidKernelImage = 200
    cudaErrorDeviceUninitialized = 201
    cudaErrorContextAlreadyCurrent = 202
    cudaErrorMapBufferObjectFailed = 205
    cudaErrorUnmapBufferObjectFailed = 206
    cudaErrorArrayIsMapped = 207
    cudaErrorAlreadyMapped = 208
    cudaErrorNoKernelImageForDevice = 209
    cudaErrorAlreadyAcquired = 210
    cudaErrorNotMapped = 211
    cudaErrorNotMappedAsArray = 212
    cudaErrorInvalidSource = 300
    cudaErrorFileNotFound = 301
    cudaErrorSharedObjectSymbolNotFound = 302
    cudaErrorSharedObjectInitFailed = 303
    cudaErrorOperatingSystem = 304
    cudaErrorInvalidResourceHandle = 400
    cudaErrorIllegalState = 401
    cudaErrorSymbolNotFound = 500
    cudaErrorNotReady = 600
    cudaErrorIllegalAddress = 700
    cudaErrorLaunchOutOfResources = 701
    cudaErrorLaunchTimeout = 702
    cudaErrorLaunchIncompatibleTexturing = 703
    cudaErrorPeerAccessAlreadyEnabled = 704
    cudaErrorPeerAccessNotEnabled = 705
    cudaErrorSetOnActiveProcess = 708
    cudaErrorContextIsDestroyed = 709
    cudaErrorAssert = 710
    cudaErrorTooManyPeers = 711
    cudaErrorHostMemoryAlreadyRegistered = 712
    cudaErrorHostMemoryNotRegistered = 713
    cudaErrorHardwareStackError = 714
    cudaErrorIllegalInstruction = 715
    cudaErrorMisalignedAddress = 716
    cudaErrorInvalidAddressSpace = 717
    cudaErrorInvalidPc = 718
    cudaErrorLaunchFailure = 719
    cudaErrorCooperativeLaunchTooLarge = 720
    cudaErrorNotPermitted = 800
    cudaErrorNotSupported = 801
    cudaErrorSystemNotReady = 802
    cudaErrorSystemDriverMismatch = 803
    cudaErrorCompatNotSupportedOnDevice = 804
    cudaErrorMpsConnectionFailed = 805
    cudaErrorMpsRpcFailure = 806
    cudaErrorMpsServerNotReady = 807
    cudaErrorMpsMaxClientsReached = 808
    cudaErrorMpsMaxConnectionsReached = 809
    cudaErrorStreamCaptureUnsupported = 900
    cudaErrorStreamCaptureInvalidated = 901
    cudaErrorStreamCaptureMerge = 902
    cudaErrorStreamCaptureUnmatched = 903
    cudaErrorStreamCaptureUnjoined = 904
    cudaErrorStreamCaptureIsolation = 905
    cudaErrorStreamCaptureImplicit = 906
    cudaErrorCapturedEvent = 907
    cudaErrorStreamCaptureWrongThread = 908
    cudaErrorTimeout = 909
    cudaErrorGraphExecUpdateFailure = 910
    # Platform-specific alias: "cudart unloading" maps onto the platform
    # runtime's deinitialized code (bridge-level name mapping).
    cudaErrorCudartUnloading = 4


class cudaDeviceAttr(IntEnum):
    """Device attributes (platform runtime values; extracted from the
    installed SDK headers 2026-12-22 — some differ from NVIDIA CUDA values)."""

    cudaDevAttrMaxThreadsPerBlock = 1
    cudaDevAttrMaxBlockDimX = 2
    cudaDevAttrMaxBlockDimY = 3
    cudaDevAttrMaxBlockDimZ = 4
    cudaDevAttrMaxGridDimX = 5
    cudaDevAttrMaxGridDimY = 6
    cudaDevAttrMaxGridDimZ = 7
    cudaDevAttrMaxSharedMemoryPerBlock = 8
    cudaDevAttrTotalConstantMemory = 9
    cudaDevAttrWarpSize = 10
    cudaDevAttrMaxPitch = 11
    cudaDevAttrClockRate = 13
    cudaDevAttrGpuOverlap = 15
    cudaDevAttrMultiProcessorCount = 16
    cudaDevAttrIntegrated = 18
    cudaDevAttrCanMapHostMemory = 19
    cudaDevAttrKernelExecTimeout = 20
    cudaDevAttrEccEnabled = 32
    cudaDevAttrUnifiedAddressing = 41
    cudaDevAttrComputeCapabilityMajor = 75
    cudaDevAttrComputeCapabilityMinor = 76
    cudaDevAttrGlobalL1CacheSupported = 79
    cudaDevAttrManagedMemory = 83
    cudaDevAttrPageableMemoryAccess = 88
    cudaDevAttrConcurrentManagedAccess = 89
    cudaDevAttrCooperativeLaunch = 95
    cudaDevAttrHostRegisterSupported = 99
    cudaDevAttrMemoryPoolsSupported = 115
    cudaDevAttrMemoryPoolSupportedHandleTypes = 119


_lib = None


def _get_lib():
    global _lib
    if _lib is None:
        _lib = ctypes.CDLL("libhcruntime.so")
    return _lib


def _check(fn, argtypes, restype=ctypes.c_int):
    lib = _get_lib()
    f = getattr(lib, fn)
    f.argtypes = argtypes
    f.restype = restype
    return f


class cudaMemPool_t:
    """Memory pool handle (integer handle wrapper).

    Mirrors the upstream handle-class contract used by rmm: instances are
    recognized by ``isinstance`` checks and convertible via ``int()``.
    """

    __slots__ = ("_value",)

    def __init__(self, value=0):
        self._value = int(value)

    def __int__(self):
        return self._value

    def __index__(self):
        return self._value

    def __repr__(self):
        return f"cudaMemPool_t({self._value})"

    def __eq__(self, other):
        if isinstance(other, cudaMemPool_t):
            return self._value == other._value
        return NotImplemented

    def __hash__(self):
        return hash(self._value)


class cudaDeviceProp:
    """Minimal device properties object.

    Upstream returns a full property struct; this stand-in exposes the two
    properties rmm-adjacent code typically reads (name, total memory),
    fetched on demand from the platform runtime.
    """

    def __init__(self, device):
        self._device = int(device)
        self.name = ""
        self.total_memory = 0

    def _populate(self):
        lib = _get_lib()
        buf = ctypes.create_string_buffer(256)
        rc = lib.hcDeviceGetName(buf, 256, self._device)
        if rc == 0:
            self.name = buf.value.decode("utf-8", "replace")
        total = ctypes.c_size_t(0)
        rc = lib.hcDeviceTotalMem(ctypes.byref(total), self._device)
        if rc == 0:
            self.total_memory = total.value
        return self


class cudaMemRangeAttribute(IntEnum):
    """Memory range attributes (platform runtime values)."""

    cudaMemRangeAttributeReadMostly = 1
    cudaMemRangeAttributePreferredLocation = 2
    cudaMemRangeAttributeAccessedBy = 3
    cudaMemRangeAttributeLastPrefetchLocation = 4
    cudaMemRangeAttributeCoherencyMode = 100


def cudaGetErrorName(status):
    status = cudaError_t(int(status))
    lib = _get_lib()
    name = ctypes.c_char_p()
    rc = lib.hcGetErrorName(ctypes.c_int(int(status)), ctypes.byref(name))
    return cudaError_t(int(rc)), (name.value if name.value else b"")


def cudaGetErrorString(status):
    status = cudaError_t(int(status))
    lib = _get_lib()
    msg = ctypes.c_char_p()
    rc = lib.hcGetErrorString(ctypes.c_int(int(status)), ctypes.byref(msg))
    return cudaError_t(int(rc)), (msg.value if msg.value else b"")


def cudaDriverGetVersion():
    lib = _get_lib()
    version = ctypes.c_int(0)
    rc = lib.hcDriverGetVersion(ctypes.byref(version))
    return cudaError_t(int(rc)), int(version.value)


def cudaRuntimeGetVersion():
    lib = _get_lib()
    version = ctypes.c_int(0)
    rc = lib.hcRuntimeGetVersion(ctypes.byref(version))
    return cudaError_t(int(rc)), int(version.value)


# Upstream alias kept for call-site compatibility.
getLocalRuntimeVersion = cudaRuntimeGetVersion


def cudaGetDevice():
    lib = _get_lib()
    device = ctypes.c_int(0)
    rc = lib.hcGetDevice(ctypes.byref(device))
    return cudaError_t(int(rc)), int(device.value)


def cudaSetDevice(device):
    lib = _get_lib()
    rc = lib.hcSetDevice(ctypes.c_int(int(device)))
    return (cudaError_t(int(rc)),)


def cudaGetDeviceCount():
    lib = _get_lib()
    count = ctypes.c_int(0)
    rc = lib.hcGetDeviceCount(ctypes.byref(count))
    return cudaError_t(int(rc)), int(count.value)


def cudaDeviceGetAttribute(attr, device):
    lib = _get_lib()
    value = ctypes.c_int(0)
    rc = lib.hcDeviceGetAttribute(
        ctypes.byref(value), ctypes.c_int(int(attr)), ctypes.c_int(int(device))
    )
    return cudaError_t(int(rc)), int(value.value)


def cudaGetDeviceProperties(device):
    err, prop = cudaError_t(int(cudaError_t.cudaSuccess)), cudaDeviceProp(device)
    try:
        prop._populate()
    except OSError:
        err = cudaError_t.cudaErrorInitializationError
    return err, prop


def cudaDeviceGetDefaultMemPool(device):
    lib = _get_lib()
    pool = ctypes.c_void_p(None)
    rc = lib.hcDeviceGetDefaultMemPool(ctypes.byref(pool), ctypes.c_int(int(device)))
    return cudaError_t(int(rc)), cudaMemPool_t(pool.value or 0)


class cudaMemAllocationType(IntEnum):
    """Memory allocation types (platform runtime values == CUDA values)."""

    cudaMemAllocationTypeInvalid = 0
    cudaMemAllocationTypePinned = 1


class cudaMemLocationType(IntEnum):
    """Memory location types (platform runtime values == CUDA values)."""

    cudaMemLocationTypeInvalid = 0
    cudaMemLocationTypeDevice = 1
    cudaMemLocationTypeHost = 2
    cudaMemLocationTypeHostNuma = 3
    cudaMemLocationTypeHostNumaCurrent = 4


# Alias (same value as Invalid, mirroring the platform enum).
cudaMemLocationTypeNone = cudaMemLocationType.cudaMemLocationTypeInvalid


class cudaMemAllocationHandleType(IntEnum):
    """IPC export handle types (platform runtime values == CUDA values)."""

    cudaMemHandleTypeNone = 0
    cudaMemHandleTypePosixFileDescriptor = 1
    cudaMemHandleTypeWin32 = 2
    cudaMemHandleTypeWin32Kmt = 4
    cudaMemHandleTypeFabric = 8


class cudaMemLocation:
    """Python-side memory location holder (type + id)."""

    __slots__ = ("type", "id")

    def __init__(self):
        self.type = 0
        self.id = 0


class cudaMemPoolProps:
    """Python-side memory pool properties holder.

    Mirrors the upstream attribute surface used by rmm tests (allocType,
    handleTypes, location.type, location.id). Conversion to the platform C
    struct happens in cudaMemPoolCreate.
    """

    def __init__(self):
        self.allocType = 0
        self.handleTypes = 0
        self.location = cudaMemLocation()


class _CudaMemLocation(ctypes.Structure):
    _fields_ = [("type", ctypes.c_int), ("id", ctypes.c_int)]


class _CudaMemPoolProps(ctypes.Structure):
    # Mirrors struct hcMemPoolProps (SDK hc_runtime_types.h):
    # allocType, handleTypes, location, win32SecurityAttributes, reserved[64]
    _fields_ = [
        ("allocType", ctypes.c_int),
        ("handleTypes", ctypes.c_int),
        ("location", _CudaMemLocation),
        ("win32SecurityAttributes", ctypes.c_void_p),
        ("reserved", ctypes.c_ubyte * 64),
    ]


def cudaMemPoolCreate(props):
    """Create a memory pool from python-side props. Returns (status, handle)."""
    lib = _get_lib()
    c_props = _CudaMemPoolProps()
    c_props.allocType = int(props.allocType)
    c_props.handleTypes = int(getattr(props, "handleTypes", 0))
    c_props.location.type = int(props.location.type)
    c_props.location.id = int(props.location.id)
    pool = ctypes.c_void_p(None)
    rc = lib.hcMemPoolCreate(ctypes.byref(pool), ctypes.byref(c_props))
    return cudaError_t(int(rc)), cudaMemPool_t(pool.value or 0)


def cudaMemPoolDestroy(pool):
    """Destroy a memory pool. Returns (status,)."""
    lib = _get_lib()
    rc = lib.hcMemPoolDestroy(ctypes.c_void_p(int(pool)))
    return (cudaError_t(int(rc)),)


def cudaMemRangeGetAttribute(dataSize, attribute, devPtr, count):
    """Query an integer-valued attribute of a memory range.

    Call pattern (dataSize, attribute, devPtr, count) -> (status, value),
    matching the usage in rmm's test helpers (e.g. reading the last
    prefetch location device id). The attribute value is decoded as a
    little-endian integer from the runtime's output buffer.
    """
    lib = _get_lib()
    buf = (ctypes.c_ubyte * int(dataSize))()
    rc = lib.hcMemRangeGetAttribute(
        buf,
        ctypes.c_size_t(int(dataSize)),
        ctypes.c_int(int(attribute)),
        ctypes.c_void_p(int(devPtr)),
        ctypes.c_size_t(int(count)),
    )
    value = int.from_bytes(bytes(buf[: min(int(dataSize), 8)]), "little", signed=True)
    return cudaError_t(int(rc)), value
