cmake_minimum_required(VERSION 3.16)
project(simorgh-welcome VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Qml Quick)

qt_add_executable(simorgh-welcome
    main.cpp
)

qt_add_resources(simorgh-welcome "qml"
    PREFIX "/"
    FILES
        qml/Main.qml
)

target_link_libraries(simorgh-welcome PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
)

install(TARGETS simorgh-welcome RUNTIME DESTINATION bin)
install(FILES org.simorgh.welcome.desktop
        DESTINATION share/applications)
install(FILES simorgh-welcome-autostart.desktop
        DESTINATION share/simorgh)
