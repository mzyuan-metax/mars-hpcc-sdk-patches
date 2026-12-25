# SPDX-License-Identifier: Apache-2.0
"""cuda.bindings stand-in for the Mars HTHPCC platform.

This package provides the ``cuda.bindings`` import surface consumed by RAPIDS
Python bindings (rmm), implemented against the platform's CUDA-compatible
runtime (hc runtime via the CUDA-compatibility bridge) instead of the NVIDIA
CUDA driver/runtime. It is a platform stand-in, not a re-implementation of
NVIDIA's cuda-bindings: only the API surface actually used by rmm is provided,
with upstream-compatible semantics (``(status, result)`` tuple returns, error
enums mirroring the runtime error codes).

The Cython-level declarations live in ``cyruntime.pxd`` (compile-time only);
the Python-level modules are ``runtime`` and ``driver``.
"""

__version__ = "0.0.0+mars"

__all__ = ["runtime", "driver", "__version__"]