cmake_minimum_required(VERSION 3.16)
# 消费方 find_library/find_path 集成验证载体（族 README「消费方接入指南」同口径）：
#   cmake -S . -B build -DCMAKE_PREFIX_PATH=$HPCC_PATCHES_HOME
#   （find_library 搜 <prefix>/lib、find_path 搜 <prefix>/include——安装态布局直连；
#    或 -DCMAKE_LIBRARY_PATH=<prefix>/lib 单注库路径）
project(nvjitlink_findlib_probe C)

find_path(NVJITLINK_INCLUDE_DIR nvJitLink.h)
# NAMES（复数）为规范关键字——单数 NAME 在 CMAKE_PREFIX_PATH 默认搜索下不命中
# （真机实测：NAMES+prefix=FOUND / NAME+prefix=NOTFOUND / NAME+PATHS=FOUND）；
# 上游 cuda-samples jitLto CMakeLists 用单数 NAME + PATHS 形态（PATHS 可命中）。
find_library(NVJITLINK_LIB NAMES nvJitLink)
message(STATUS "NVJITLINK_INCLUDE_DIR=${NVJITLINK_INCLUDE_DIR}")
message(STATUS "NVJITLINK_LIB=${NVJITLINK_LIB}")
if(NOT NVJITLINK_LIB)
  message(FATAL_ERROR "find_library(NVJITLINK nvJitLink) MISS——shim 未安装或路径未注入")
endif()
if(NOT NVJITLINK_INCLUDE_DIR)
  message(FATAL_ERROR "find_path(nvJitLink.h) MISS——统一声明头未安装或路径未注入")
endif()

add_executable(findlib_probe main.c)
target_include_directories(findlib_probe PRIVATE "${NVJITLINK_INCLUDE_DIR}")
target_link_libraries(findlib_probe PRIVATE ${NVJITLINK_LIB})