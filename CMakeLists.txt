cmake_minimum_required(VERSION 3.21)
project(interval-timer LANGUAGES CXX)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Qml)
set(CMAKE_AUTOMOC ON)

set(QML_DIR "${CMAKE_INSTALL_PREFIX}/share/interval-timer")

add_executable(interval-timer src/main.cpp src/voice.cpp src/voice.h)
target_compile_definitions(interval-timer PRIVATE QML_DIR="${QML_DIR}")
target_link_libraries(interval-timer PRIVATE Qt6::Core Qt6::Gui Qt6::Qml)

install(TARGETS interval-timer DESTINATION bin)
install(DIRECTORY qml/ DESTINATION share/interval-timer)
install(FILES ${CMAKE_BINARY_DIR}/work.wav ${CMAKE_BINARY_DIR}/rest.wav ${CMAKE_BINARY_DIR}/trans.wav
              ${CMAKE_BINARY_DIR}/done.wav
        DESTINATION share/interval-timer)
install(FILES icon.svg DESTINATION share/icons/hicolor/scalable/apps
        RENAME interval-timer.svg)
