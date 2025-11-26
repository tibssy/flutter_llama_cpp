cmake_minimum_required(VERSION 3.10)

project(flutter_llama_cpp)

set(LLAMA_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../src")

# Optimization Flags
add_compile_options(-O3 -pthread -fPIC)

# Definitions
add_definitions(-DGGML_USE_CPU)
add_definitions(-DGGML_SCHED_MAX_COPIES=4)
add_definitions(-DGGML_VERSION="custom")
add_definitions(-DGGML_COMMIT="custom")

# Include Directories
include_directories(
    ${LLAMA_ROOT}/include
    ${LLAMA_ROOT}/src
    ${LLAMA_ROOT}/common
    ${LLAMA_ROOT}/ggml/include
    ${LLAMA_ROOT}/ggml/src
    ${LLAMA_ROOT}/ggml/src/ggml-cpu
)

# 1. CORE SOURCES
file(GLOB LLAMA_SOURCES 
    "${LLAMA_ROOT}/src/*.cpp"
    "${LLAMA_ROOT}/src/models/*.cpp"
)

file(GLOB COMMON_SOURCES "${LLAMA_ROOT}/common/*.cpp")

# 2. GGML CORE
set(GGML_SOURCES
    "${LLAMA_ROOT}/ggml/src/ggml.c"
    "${LLAMA_ROOT}/ggml/src/ggml-alloc.c"
    "${LLAMA_ROOT}/ggml/src/ggml-backend.cpp"
    "${LLAMA_ROOT}/ggml/src/ggml-opt.cpp"
    "${LLAMA_ROOT}/ggml/src/ggml-quants.c"
    "${LLAMA_ROOT}/ggml/src/ggml-threading.cpp"
    "${LLAMA_ROOT}/ggml/src/ggml-backend-reg.cpp"
    "${LLAMA_ROOT}/ggml/src/gguf.cpp"
)

# 3. GGML CPU BACKEND (Generic)
file(GLOB GGML_CPU_SOURCES 
    "${LLAMA_ROOT}/ggml/src/ggml-cpu/*.cpp"
    "${LLAMA_ROOT}/ggml/src/ggml-cpu/*.c"
)

# 3.1 SPEED FIX: Include Math Accelerator (sgemm)
# This file contains the AVX/NEON matrix multiplication logic.
file(GLOB GGML_LLAMAFILE_SOURCES
    "${LLAMA_ROOT}/ggml/src/ggml-cpu/llamafile/*.cpp"
    "${LLAMA_ROOT}/ggml/src/ggml-cpu/llamafile/*.c"
)
list(APPEND GGML_CPU_SOURCES ${GGML_LLAMAFILE_SOURCES})

# 4. ARCHITECTURE SPECIFIC
if(${ANDROID_ABI} MATCHES "^arm")
    message(STATUS "Building for ARM64: ${ANDROID_ABI}")
    file(GLOB GGML_ARCH_SOURCES
        "${LLAMA_ROOT}/ggml/src/ggml-cpu/arch/arm/*.cpp"
        "${LLAMA_ROOT}/ggml/src/ggml-cpu/arch/arm/*.c"
    )
elseif(${ANDROID_ABI} MATCHES "^x86")
    message(STATUS "Building for X86_64: ${ANDROID_ABI}")
    file(GLOB GGML_ARCH_SOURCES
        "${LLAMA_ROOT}/ggml/src/ggml-cpu/arch/x86/*.cpp"
        "${LLAMA_ROOT}/ggml/src/ggml-cpu/arch/x86/*.c"
    )
    # EMULATOR SPEED FIX: Force AVX2 instructions
    if(${ANDROID_ABI} STREQUAL "x86_64")
        add_compile_options(-mavx -mavx2 -mfma -mf16c -msse3)
    endif()
endif()

list(APPEND GGML_CPU_SOURCES ${GGML_ARCH_SOURCES})

# 5. Define Library
add_library(native_llama SHARED
    ${LLAMA_ROOT}/native_llama.cpp
    ${LLAMA_SOURCES}
    ${COMMON_SOURCES}
    ${GGML_SOURCES}
    ${GGML_CPU_SOURCES}
)

find_library(log-lib log)
target_link_libraries(native_llama ${log-lib})