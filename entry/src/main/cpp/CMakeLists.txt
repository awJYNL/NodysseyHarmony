cmake_minimum_required(VERSION 3.5.0)
project(nodyssey_net)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

add_library(nodyssey_net SHARED
    nodyssey_napi.cpp
)

target_include_directories(nodyssey_net PRIVATE
    ${NATIVERENDER_ROOT_PATH}
    ${NATIVERENDER_ROOT_PATH}/include
)

set(RUST_STATIC_LIB "${NATIVERENDER_ROOT_PATH}/prebuilt/${OHOS_ARCH}/libnodyssey_network.a")

target_link_libraries(nodyssey_net PUBLIC
    libace_napi.z.so
    ${RUST_STATIC_LIB}
)
