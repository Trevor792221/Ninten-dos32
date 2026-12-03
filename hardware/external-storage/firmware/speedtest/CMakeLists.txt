cmake_minimum_required(VERSION 3.13)

# Pico SDK: set PICO_SDK_PATH, or let pico_sdk_import.cmake fetch it with
# -DPICO_SDK_FETCH_FROM_GIT=on.  Board: Raspberry Pi Pico (pico) by default.
include(pico_sdk_import.cmake)

project(xs1_speedtest C CXX ASM)
set(CMAKE_C_STANDARD 11)
pico_sdk_init()

add_executable(xs1_speedtest main.c xsp.c)
pico_generate_pio_header(xs1_speedtest ${CMAKE_CURRENT_LIST_DIR}/edges.pio)
target_link_libraries(xs1_speedtest pico_stdlib pico_multicore hardware_pio hardware_clocks)
target_compile_options(xs1_speedtest PRIVATE -Wall -Wextra)

# The command line is on USB serial.
pico_enable_stdio_usb(xs1_speedtest 1)
pico_enable_stdio_uart(xs1_speedtest 0)
pico_add_extra_outputs(xs1_speedtest)
