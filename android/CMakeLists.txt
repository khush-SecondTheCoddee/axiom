cmake_minimum_required(VERSION 3.22)
project(axiom_fm_jni C)

# Prebuilt zero-libc ARM64 ET_DYN engine emitted by:
#   ./axiom build examples/axfm_gui.ax --target arm64 --shared \
#     -o android/jniLibs/arm64-v8a/libaxfm.so
add_library(axfm SHARED IMPORTED)
set_target_properties(axfm PROPERTIES
    IMPORTED_LOCATION "${CMAKE_CURRENT_SOURCE_DIR}/jniLibs/${ANDROID_ABI}/libaxfm.so"
)

add_library(axfm_jni SHARED
    "${CMAKE_CURRENT_SOURCE_DIR}/../ffi/ui_stub_android_jni.c"
)
target_include_directories(axfm_jni PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../ffi")
target_link_libraries(axfm_jni axfm jnigraphics android log)
