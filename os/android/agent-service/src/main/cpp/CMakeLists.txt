# Aurora on-device LLM (llama.cpp). Built by the Android Gradle plugin for arm64-v8a,
# or on a computer (host_cli) to try models.
cmake_minimum_required(VERSION 3.22)
project(aurora_llm CXX C)
set(CMAKE_CXX_STANDARD 17)

# llama.cpp pinned to a release tag; pass -DLLAMA_CPP_DIR=... to use a local checkout instead.
set(LLAMA_CPP_TAG b13250)
set(LLAMA_BUILD_COMMON OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TOOLS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(LLAMA_CURL OFF CACHE BOOL "" FORCE)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
if(ANDROID)
  # Adreno 740: llama.cpp's OpenCL backend is tuned for Adreno. Needs the OpenCL ICD on the
  # device (/vendor/lib64/libOpenCL.so, part of the Qualcomm/dev-kit graphics BSP).
  option(AURORA_ADRENO_OPENCL "Build the Adreno OpenCL backend" OFF)
  set(GGML_OPENCL ${AURORA_ADRENO_OPENCL} CACHE BOOL "" FORCE)
  set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
endif()

if(LLAMA_CPP_DIR)
  add_subdirectory(${LLAMA_CPP_DIR} llama.cpp)
else()
  include(FetchContent)
  FetchContent_Declare(llama_cpp GIT_REPOSITORY https://github.com/ggml-org/llama.cpp.git GIT_TAG ${LLAMA_CPP_TAG} GIT_SHALLOW TRUE)
  FetchContent_MakeAvailable(llama_cpp)
endif()

add_library(aurora_llm_core STATIC aurora_llm.cpp)
target_link_libraries(aurora_llm_core PUBLIC llama)

if(ANDROID)
  add_library(aurora_llm SHARED aurora_llm_jni.cpp)
  target_link_libraries(aurora_llm aurora_llm_core log)
else()
  add_executable(aurora-llm-cli host_cli.cpp)
  target_link_libraries(aurora-llm-cli aurora_llm_core)
endif()
