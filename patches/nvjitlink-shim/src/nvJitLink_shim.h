/* nvJitLink_shim.h — shim 族转发头（历史名保留，探针源兼容）
 *
 * 单一事实源已统一到桩头升级形态：patches/mars-compat-headers/nvJitLink.h
 * （纯声明面 + 官方 nvJitLinkInputType 枚举，与 libnvJitLink.so shim 配套）。
 * 本文件仅转发（相对路径解析，不依赖 -I），使既有探针源
 * （e2e_minimal.c / ltoir_gate_test.c 等 #include "nvJitLink_shim.h"）零改动。
 *
 * 新消费方请直接 #include <nvJitLink.h>（安装态 /opt/hpcc-patches/include）。
 */
#ifndef MARS_NVJITLINK_SHIM_H
#define MARS_NVJITLINK_SHIM_H

#include "../../mars-compat-headers/nvJitLink.h"

#endif /* MARS_NVJITLINK_SHIM_H */