cmake_minimum_required(VERSION 3.22.1)
project(qdone_voice LANGUAGES CXX)

# On other architectures QDone and its keyboard path still work. No Rust
# toolchain is required for those ABIs, and no ABI filter changes Flutter.
add_library(qdone_voice SHARED voice_jni.cpp)
target_compile_features(qdone_voice PRIVATE cxx_std_17)
target_compile_options(qdone_voice PRIVATE -fvisibility=hidden)
target_link_options(qdone_voice PRIVATE "-Wl,-z,max-page-size=16384")
if(ANDROID_ABI STREQUAL "arm64-v8a")
  find_program(CARGO_BIN cargo HINTS "$ENV{HOME}/.cargo/bin" "$ENV{USERPROFILE}/.cargo/bin" REQUIRED NO_CMAKE_FIND_ROOT_PATH)
  set(VENDOR "${CMAKE_CURRENT_SOURCE_DIR}/vendor")
  set(CARGO_OUT "${CMAKE_CURRENT_BINARY_DIR}/cargo")
  set(ENGINE "${CARGO_OUT}/aarch64-linux-android/release/libtinyasr.a")
  file(GLOB_RECURSE RUST_SRC CONFIGURE_DEPENDS "${VENDOR}/src/*.rs")
  add_custom_command(OUTPUT "${ENGINE}"
    COMMAND "${CMAKE_COMMAND}" -E env
      "CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER=${CMAKE_CXX_COMPILER}"
      "${CARGO_BIN}" build --lib --release --offline --locked --features c-api
      --target aarch64-linux-android --manifest-path "${VENDOR}/Cargo.toml"
      --target-dir "${CARGO_OUT}"
    DEPENDS ${RUST_SRC} "${VENDOR}/Cargo.toml" "${VENDOR}/Cargo.lock"
    COMMENT "Compiling pinned TinyASR for Android arm64 (rustup target: aarch64-linux-android)"
    VERBATIM)
  add_custom_target(qdone_voice_engine DEPENDS "${ENGINE}")
  add_dependencies(qdone_voice qdone_voice_engine)
  target_compile_definitions(qdone_voice PRIVATE QDONE_TINYASR_ARM64=1)
  target_include_directories(qdone_voice PRIVATE "${VENDOR}/include")
  target_link_libraries(qdone_voice PRIVATE "${ENGINE}" android log dl m)
  target_link_options(qdone_voice PRIVATE "-Wl,--exclude-libs,ALL")
endif()
