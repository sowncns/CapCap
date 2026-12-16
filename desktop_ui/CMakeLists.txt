cmake_minimum_required(VERSION 3.21)
project(capcap_desktop_ui LANGUAGES CXX)
find_program(RUSTC rustc REQUIRED)
set(edit_object "${CMAKE_CURRENT_BINARY_DIR}/studio_edits.dll")
add_custom_command(OUTPUT "${edit_object}"
    COMMAND "${RUSTC}" --target x86_64-pc-windows-gnu -C linker=gcc --crate-type cdylib -C panic=abort -O
        "${CMAKE_CURRENT_SOURCE_DIR}/timeline.rs" -o "${edit_object}"
    DEPENDS timeline.rs VERBATIM)
add_custom_target(build_edits DEPENDS "${edit_object}")
add_library(studio_edits SHARED IMPORTED)
set_target_properties(studio_edits PROPERTIES IMPORTED_IMPLIB "${edit_object}" IMPORTED_LOCATION "${edit_object}")
add_dependencies(studio_edits build_edits)

find_package(Qt6 6.5 REQUIRED COMPONENTS Quick Concurrent Multimedia)

qt_standard_project_setup(REQUIRES 6.5)
qt_add_executable(capcap_ui main.cpp projects.cpp projects.h)
target_compile_definitions(capcap_ui PRIVATE MEDIA_BIN="${CMAKE_CURRENT_SOURCE_DIR}/../bin/ffmpeg/")
set(ui_files
        qml/Main.qml
        qml/components/Pipeline.qml
        qml/components/LogBox.qml
        qml/components/SubtitleMemory.qml
        qml/components/TranslationStyle.qml
        qml/components/ProjectHome.qml
        qml/theme/Theme.qml
        qml/components/ProjectBar.qml
        qml/components/ToolRail.qml
        qml/components/PreviewCanvas.qml
        qml/components/Inspector.qml
        qml/components/LayerPanel.qml
        qml/components/LayerCanvas.qml
        qml/components/ContextEditor.qml
        qml/components/Jobs.qml
        qml/components/ApiFields.qml
        qml/components/Timeline.qml
)
foreach(file IN LISTS ui_files)
    get_filename_component(name "${file}" NAME)
    set_source_files_properties("${file}" PROPERTIES QT_RESOURCE_ALIAS "${name}")
endforeach()
set_source_files_properties(qml/theme/Theme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_qml_module(capcap_ui URI CapCap VERSION 1.0 QML_FILES ${ui_files})

set_target_properties(capcap_ui PROPERTIES WIN32_EXECUTABLE TRUE)
target_link_libraries(capcap_ui PRIVATE Qt6::Quick Qt6::Concurrent Qt6::Multimedia studio_edits)
add_executable(check_projects EXCLUDE_FROM_ALL check_projects.cpp projects.cpp projects.h)
target_compile_definitions(check_projects PRIVATE PROJECT_TEST MEDIA_BIN="${CMAKE_CURRENT_SOURCE_DIR}/../bin/ffmpeg/")
target_link_libraries(check_projects PRIVATE Qt6::Gui Qt6::Concurrent studio_edits)

