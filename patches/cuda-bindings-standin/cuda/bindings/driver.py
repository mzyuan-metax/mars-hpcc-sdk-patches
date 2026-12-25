# SPDX-License-Identifier: Apache-2.0
"""cuda.bindings.driver stand-in for the Mars HTHPCC platform.

Provides the small ``cuda.bindings.driver`` surface consumed by RAPIDS
Python bindings, implemented with ctypes against the platform's driver
compatibility library (``libcuda.so`` bridge wrapper, ``wcu*`` symbols).
Semantics mirror upstream cuda-bindings: ``(status, result)`` tuple
returns.

Only the API surface actually used by rmm (and its optional allocator
integrations) is provided.
"""

import ctypes
from enum import IntEnum

__all__ = [
    "CUresult",
    "CUdevice",
    "CUmemoryPool",
    "CUdeviceptr",
    "cuGetErrorName",
    "cuGetErrorString",
    "cuDeviceGetName",
    "cuDeviceGetCount",
    "cuIpcGetMemHandle",
]


class CUresult(IntEnum):
    CUDA_SUCCESS = 0
    CUDA_ERROR_INVALID_VALUE = 1
    CUDA_ERROR_OUT_OF_MEMORY = 2
    CUDA_ERROR_NOT_INITIALIZED = 3
    CUDA_ERROR_DEINITIALIZED = 4
    CUDA_ERROR_INVALID_DEVICE = 101
    CUDA_ERROR_INVALID_CONTEXT = 201
    CUDA_ERROR_NOT_SUPPORTED = 801


class CUdevice:
    """Device handle (integer handle wrapper)."""

    __slots__ = ("_value",)

    def __init__(self, value=0):
        self._value = int(value)

    def __int__(self):
        return self._value

    def __index__(self):
        return self._value

    def __repr__(self):
        return f"CUdevice({self._value})"

    def __eq__(self, other):
        if isinstance(other, CUdevice):
            return self._value == other._value
        return NotImplemented

    def __hash__(self):
        return hash(self._value)


class CUmemoryPool:
    """Driver memory pool handle (integer handle wrapper)."""

    __slots__ = ("_value",)

    def __init__(self, value=0):
        self._value = int(value)

    def __int__(self):
        return self._value

    def __index__(self):
        return self._value

    def __repr__(self):
        return f"CUmemoryPool({self._value})"

    def __eq__(self, other):
        if isinstance(other, CUmemoryPool):
            return self._value == other._value
        return NotImplemented

    def __hash__(self):
        return hash(self._value)


class CUdeviceptr:
    """Device pointer value (integer wrapper)."""

    __slots__ = ("_value",)

    def __init__(self, value=0):
        self._value = int(value)

    def __int__(self):
        return self._value

    def __index__(self):
        return self._value

    def __repr__(self):
        return f"CUdeviceptr({self._value})"


_lib = None


def _get_lib():
    global _lib
    if _lib is None:
        _lib = ctypes.CDLL("libcuda.so")
    return _lib


def cuGetErrorName(status):
    lib = _get_lib()
    name = ctypes.c_char_p()
    rc = lib.wcuGetErrorName(ctypes.c_int(int(status)), ctypes.byref(name))
    return CUresult(int(rc)), (name.value if name.value else b"")


def cuGetErrorString(status):
    lib = _get_lib()
    msg = ctypes.c_char_p()
    rc = lib.wcuGetErrorString(ctypes.c_int(int(status)), ctypes.byref(msg))
    return CUresult(int(rc)), (msg.value if msg.value else b"")


def cuDeviceGetName(length, device):
    lib = _get_lib()
    buf = ctypes.create_string_buffer(int(length))
    rc = lib.wcuDeviceGetName(buf, ctypes.c_int(int(length)), ctypes.c_int(int(device)))
    return CUresult(int(rc)), buf.value


def cuDeviceGetCount():
    lib = _get_lib()
    count = ctypes.c_int(0)
    rc = lib.wcuDeviceGetCount(ctypes.byref(count))
    return CUresult(int(rc)), int(count.value)


def cuIpcGetMemHandle(handle, devptr):
    """Export an IPC handle for a device allocation.

    ``handle`` is a 64-byte writable buffer; ``devptr`` an int/CUdeviceptr.
    """
    lib = _get_lib()
    ipc_handle = (ctypes.c_ubyte * 64)()
    rc = lib.wcuIpcGetMemHandle(
        ctypes.byref(ipc_handle), ctypes.c_ulonglong(int(devptr))
    )
    return CUresult(int(rc)), bytes(ipc_handle)