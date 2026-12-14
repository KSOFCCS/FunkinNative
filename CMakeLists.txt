cmake_minimum_required(VERSION 3.20)

set(CMAKE_SYSTEM_NAME Generic)
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)

project(FunkinNative LANGUAGES C CXX)

if(NOT OO_PS4_TOOLCHAIN)
  message(FATAL_ERROR "Define -DOO_PS4_TOOLCHAIN=<OpenOrbis PS4Toolchain folder>")
endif()
if(NOT LLVM_BIN)
  message(FATAL_ERROR "Define -DLLVM_BIN=<LLVM bin folder>")
endif()

set(FUNKIN_MAIN "src/main.cpp" CACHE STRING "Source file with main(), relative to the project root")
if(NOT EXISTS "${CMAKE_SOURCE_DIR}/${FUNKIN_MAIN}")
  message(FATAL_ERROR "FUNKIN_MAIN not found: ${CMAKE_SOURCE_DIR}/${FUNKIN_MAIN}")
endif()
message(STATUS "Funkin' Native entry point: ${FUNKIN_MAIN}")

file(TO_CMAKE_PATH "${OO_PS4_TOOLCHAIN}" OO)
file(TO_CMAKE_PATH "${LLVM_BIN}" LLVM)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS ON)
set(CMAKE_EXECUTABLE_SUFFIX ".elf")

set(ORBIS_COMMON_FLAGS "--target=x86_64-pc-freebsd12-elf -fPIC -funwind-tables -D_GNU_SOURCE -isysroot ${OO} -isystem ${OO}/include")
set(CMAKE_C_FLAGS "${ORBIS_COMMON_FLAGS}")
set(CMAKE_CXX_FLAGS "${ORBIS_COMMON_FLAGS} -isystem ${OO}/include/c++/v1")

set(CMAKE_CXX_LINK_EXECUTABLE
  "${LLVM}/ld.lld.exe -m elf_x86_64 -pie -z nodynamic-undefined-weak --script ${OO}/link.x --eh-frame-hdr --gc-sections --error-limit=0 -L${OO}/lib ${OO}/lib/crt1.o <OBJECTS> <LINK_LIBRARIES> -lc -lkernel -lc++ -lSceSystemService -lSceSysmodule -lScePigletv2VSH -lSceVideoOut -o <TARGET>")

add_executable(FunkinNative
  ${FUNKIN_MAIN}
)

target_include_directories(FunkinNative PRIVATE
  src
  ${OO}/include
  ${OO}/include/EGL
  ${OO}/include/GLES2
)

target_compile_options(FunkinNative PRIVATE -march=btver2)

add_custom_command(TARGET FunkinNative POST_BUILD
  COMMAND "${OO}/bin/windows/create-fself.exe"
          -in=$<TARGET_FILE:FunkinNative>
          -out=${CMAKE_BINARY_DIR}/FunkinNative.oelf
          --eboot eboot.bin
          --paid 0x3800000000000011
  WORKING_DIRECTORY ${CMAKE_BINARY_DIR}
  COMMENT "Generating eboot.bin"
)
