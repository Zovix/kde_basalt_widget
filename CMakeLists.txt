cmake_minimum_required(VERSION 3.20)

# Single source of truth for the version: package/metadata.json. That manifest is
# what Plasma (and the store) read, so the build follows it instead of carrying a
# second copy that can drift. string(JSON) is available since CMake 3.19.
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/package/metadata.json" _plasmoid_metadata)
string(JSON _plasmoid_version ERROR_VARIABLE _plasmoid_version_error GET
       "${_plasmoid_metadata}" KPlugin Version)
if(_plasmoid_version_error)
    message(FATAL_ERROR "package/metadata.json: ${_plasmoid_version_error}")
endif()
if(NOT _plasmoid_version MATCHES "^[0-9]+\\.[0-9]+\\.[0-9]+$")
    message(FATAL_ERROR
            "package/metadata.json: KPlugin.Version is missing or malformed "
            "(got '${_plasmoid_version}', expected e.g. 1.2.3)")
endif()

project(plasma-basalt-widget VERSION ${_plasmoid_version} LANGUAGES CXX)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Qml)

qt_standard_project_setup(REQUIRES 6.5)

qt_add_qml_module(basalttoggle
    URI org.kde.basaltwidget
    VERSION 1.0
    OUTPUT_DIRECTORY org/kde/basaltwidget
    SOURCES
        src/basalttoggle.cpp
        src/basalttoggle.h
)

# The generated *_qmltyperegistrations.cpp includes the type headers by
# basename only (<basalttoggle.h>), so the sources dir must be an include dir.
target_include_directories(basalttoggle PRIVATE src)

target_link_libraries(basalttoggle PRIVATE Qt6::Qml Qt6::Core)

qt_query_qml_module(basalttoggle QMLDIR plugin_qmldir
                                     TYPEINFO plugin_typeinfo
                                     PLUGIN_TARGET plugin_target
                                     TARGET_PATH plugin_targetpath)

install(TARGETS ${plugin_target} basalttoggle
        DESTINATION lib64/qml/${plugin_targetpath})
install(FILES ${plugin_qmldir} ${plugin_typeinfo}
        DESTINATION lib64/qml/${plugin_targetpath}
        BUILD_DEPENDS basalttoggle)
