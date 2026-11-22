cmake_minimum_required(VERSION 3.5.0)
project(wifiheatmapper)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# The heat map renderer: the web app's WebGL pipeline on the CPU.
add_library(heatmap SHARED
    napi/heatmap_render.cpp
)

target_include_directories(heatmap PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/napi
)

target_link_libraries(heatmap PUBLIC
    libace_napi.z.so
    libc++.a
    libc++_shared.so
)

# The iperf3 client: HarmonyOS has no iperf3 binary, so the app speaks the
# iperf3 control protocol itself (native/iperf, re-used from the iperf3 app).
add_library(iperf_napi SHARED
    napi/iperf/iperf_json.cpp
    napi/iperf/iperf_core.cpp
    napi/iperf/iperf_napi.cpp
)

target_include_directories(iperf_napi PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/napi/iperf
)

target_link_libraries(iperf_napi PUBLIC
    libace_napi.z.so
    libc++.a
    libc++_shared.so
)
