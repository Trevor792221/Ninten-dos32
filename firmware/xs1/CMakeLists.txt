cmake_minimum_required(VERSION 3.14)

# Pico SDK: set PICO_SDK_PATH, or let pico_sdk_import.cmake fetch it with
# -DPICO_SDK_FETCH_FROM_GIT=on.  Board: Raspberry Pi Pico (pico) by default.
include(pico_sdk_import.cmake)

project(xs1 C CXX ASM)
set(CMAKE_C_STANDARD 11)
pico_sdk_init()

# FatFs and an SD card driver over SPI: carlk3's no-OS-FatFS-SD-SDIO-SPI-
# RPi-Pico (Apache 2.0; FatFs itself is elm-chan's, BSD-style).  Fetched at
# the pinned tag, or from a copy you have: -DFATFS_PICO_PATH=/path/to/it
set(FATFS_PICO_PATH "" CACHE PATH "a copy of no-OS-FatFS-SD-SDIO-SPI-RPi-Pico")
if (FATFS_PICO_PATH)
    add_subdirectory(${FATFS_PICO_PATH}/src ${CMAKE_BINARY_DIR}/fatfs_pico)
else()
    include(FetchContent)
    FetchContent_Declare(fatfs_pico
        GIT_REPOSITORY https://github.com/carlk3/no-OS-FatFS-SD-SDIO-SPI-RPi-Pico
        GIT_TAG v3.6.2
        GIT_SHALLOW TRUE
        SOURCE_SUBDIR src)
    FetchContent_MakeAvailable(fatfs_pico)
endif()

add_executable(xs1 main.c xsp.c card.c hw_config.c)
pico_generate_pio_header(xs1 ${CMAKE_CURRENT_LIST_DIR}/edges.pio)
target_link_libraries(xs1 pico_stdlib pico_multicore hardware_pio hardware_dma
                      hardware_clocks no-OS-FatFS-SD-SDIO-SPI-RPi-Pico)
set_source_files_properties(main.c xsp.c card.c PROPERTIES COMPILE_OPTIONS "-Wall;-Wextra")

# The command line is on USB serial.
pico_enable_stdio_usb(xs1 1)
pico_enable_stdio_uart(xs1 0)
pico_set_program_name(xs1 "XS-1")
pico_set_program_version(xs1 "0.3")
pico_add_extra_outputs(xs1)
