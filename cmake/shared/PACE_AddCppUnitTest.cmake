#[=======================================================================[.rst:
pace_add_cpp_unit_test
--------------------

Add a C++ unit test that links to GoogleTest.

Before this function is defined, the variables `CXX_SOURCE_DIR` and
`TESTS_BIN_DIR` should be defined.

Arguments
^^^^^^^^^

``NAME``
The name to give the test executable, e.g. `combine_sqw.test`.

``SOURCES``
The source files required to compile the test executable.

``LIBRARIES`` (optional)
The libraries to link the test to.

``MEX_TEST`` (optional, flag)
Including this flag will link the test executable to the Matlab mex libraries.

Example
^^^^^^^

pace_add_unit_test(
    NAME "mytest.test"
    SOURCES "${MY_SRC_FILES}" "${MY_HDR_FILES}"
    LIBRARIES "${MY_LIB1}" "${MY_LIB2}"
    MEX_TEST
)

#]=======================================================================]
function(pace_add_cpp_unit_test)

    # Parse the arguments
    set(prefix "TEST")
    set(noValues "MEX_TEST")
    set(singleValues "NAME")
    set(multiValues "SOURCES" "LIBRARIES")
    cmake_parse_arguments(
        "${prefix}"
        "${noValues}"
        "${singleValues}"
        "${multiValues}"
        ${ARGN}
    )
    # Check we have the required arguments
    if("${TEST_NAME}" STREQUAL "")
        message(FATAL_ERROR
            "No NAME argument given to function 'horace_add_unit_test'. Please\
            specify a name for the test.")
    endif()
    if("${TEST_SOURCES}" STREQUAL "")
        message(FATAL_ERROR "No SOURCES argument given to function \
        'horace_add_unit_test'. Please specify at least one source file for \
        the test.")
    endif()

    # Create the test executable
    add_executable("${TEST_NAME}" "${TEST_SOURCES}")
    target_include_directories("${TEST_NAME}" PRIVATE "${CXX_SOURCE_DIR}")
    set_target_properties("${TEST_NAME}" PROPERTIES
        FOLDER "Tests"
        RUNTIME_OUTPUT_DIRECTORY "${TESTS_BIN_DIR}"
    )

    # Prefix test name with cpp. to give easy regex for running only C++ tests
    set(_full_test_name "cpp.${TEST_NAME}")

    # Add the test to CTest
    add_test(
        NAME "${_full_test_name}"
        COMMAND "${TESTS_BIN_DIR}/${TEST_NAME}"
        WORKING_DIRECTORY "${${PROJECT_NAME}_ROOT}"
    )
    # Add Matlab dll directory to the CTest path / Linux RPATH compatibility
    if(WIN32 AND "${TEST_MEX_TEST}")
        set_tests_properties("${_full_test_name}" PROPERTIES
            ENVIRONMENT "PATH=${Matlab_DLL_DIR}"
        )
        # Set Visual Studio debugger environment variables
        # Adding the Matlab DLL directory stops errors because of missing DLLs
        # and adding ${PROJECT_NAME}_ROOT variable helps tests find data files.
        string(TOUPPER "${PROJECT_NAME}_ROOT" _proj_root_upper)
        set_target_properties("${TEST_NAME}"
            PROPERTIES
                VS_DEBUGGER_ENVIRONMENT
                    "PATH=${Matlab_DLL_DIR};%PATH%\n${_proj_root_upper}=${${PROJECT_NAME}_ROOT}"
        )
    elseif(UNIX AND NOT APPLE)
        get_filename_component(_compiler_dir "${CMAKE_CXX_COMPILER}" DIRECTORY)
        set(_build_rpath "${_compiler_dir}/../lib64")

        if("${TEST_MEX_TEST}")
            _pace_detect_matlab_libstdcpp(_use_matlab_libstdcpp _matlab_sys_os_dir)
            if(_use_matlab_libstdcpp)
                list(PREPEND _build_rpath "${_matlab_sys_os_dir}")
                # gcc-toolset-N uses a linker script INPUT(/usr/lib64/libstdc++.so.6 -lstdc++_nonshared),
                # bypassing -rpath-link for libstdc++.so.6 during executable linking. Shared targets
                # (.mexa64) default to --allow-shlib-undefined; apply it here so ld defers MATLAB's
                # newer GLIBCXX references to runtime where BUILD_RPATH/LD_LIBRARY_PATH loads MATLAB's copy.
                target_link_options("${TEST_NAME}" PRIVATE
                    "-Wl,-rpath-link,${_matlab_sys_os_dir}"
                    "-Wl,--allow-shlib-undefined"
                )
                if(DEFINED ENV{LD_LIBRARY_PATH} AND NOT "$ENV{LD_LIBRARY_PATH}" STREQUAL "")
                    set(_test_ld_path "${_matlab_sys_os_dir}:$ENV{LD_LIBRARY_PATH}")
                else()
                    set(_test_ld_path "${_matlab_sys_os_dir}")
                endif()
                set_tests_properties("${_full_test_name}" PROPERTIES
                    ENVIRONMENT "LD_LIBRARY_PATH=${_test_ld_path}"
                )
            endif()
        endif()

        set_target_properties("${TEST_NAME}" PROPERTIES
            BUILD_RPATH "${_build_rpath}"
        )
    endif()
    # If MEX_TEST flag was passed to function, link to Matlab libraries
    MESSAGE("TEST_LIBRARIES: ${TEST_LIBRARIES}")
    if("${TEST_MEX_TEST}")
        target_link_libraries("${TEST_NAME}" PRIVATE
            gtest_main
            gtest
            "${TEST_LIBRARIES}"
            "${Matlab_LIBRARIES}"
        )
        target_include_directories(
            "${TEST_NAME}" PRIVATE "${Matlab_INCLUDE_DIRS}")
    else()
        target_link_libraries("${TEST_NAME}" PRIVATE gtest_main ${TEST_LIBRARIES})
    endif()

endfunction()

function(_pace_get_libstdcpp_minor_version lib_path out_ver)
    set(_ver -1)
    if(EXISTS "${lib_path}")
        file(REAL_PATH "${lib_path}" _real_path)
        if(_real_path MATCHES "libstdc\\+\\+\\.so\\.6\\.0\\.([0-9]+)$")
            set(_ver "${CMAKE_MATCH_1}")
        else()
            find_program(_readelf_exe NAMES readelf)
            if(_readelf_exe)
                execute_process(
                    COMMAND "${_readelf_exe}" --version-info "${_real_path}"
                    OUTPUT_VARIABLE _ver_out
                    ERROR_QUIET
                )
                string(REGEX MATCHALL "GLIBCXX_3\\.4\\.([0-9]+)" _matches "${_ver_out}")
                foreach(_m IN LISTS _matches)
                    if(_m MATCHES "GLIBCXX_3\\.4\\.([0-9]+)$" AND CMAKE_MATCH_1 GREATER _ver)
                        set(_ver "${CMAKE_MATCH_1}")
                    endif()
                endforeach()
            endif()
        endif()
    endif()
    set(${out_ver} "${_ver}" PARENT_SCOPE)
endfunction()

function(_pace_detect_matlab_libstdcpp out_use_matlab out_sys_os_dir)
    set(_sys_os_dir "${Matlab_ROOT_DIR}/sys/os/glnxa64")
    get_property(_cached_set GLOBAL PROPERTY _PACE_USE_MATLAB_LIBSTDCPP SET)
    if(_cached_set)
        get_property(_use_matlab GLOBAL PROPERTY _PACE_USE_MATLAB_LIBSTDCPP)
        set(${out_use_matlab} "${_use_matlab}" PARENT_SCOPE)
        set(${out_sys_os_dir} "${_sys_os_dir}" PARENT_SCOPE)
        return()
    endif()

    set(_use_matlab FALSE)
    set(_matlab_libstdcpp "${_sys_os_dir}/libstdc++.so.6")
    if(EXISTS "${_matlab_libstdcpp}")
        execute_process(
            COMMAND "${CMAKE_CXX_COMPILER}" -print-file-name=libstdc++.so.6
            OUTPUT_VARIABLE _sys_libstdcpp
            OUTPUT_STRIP_TRAILING_WHITESPACE
            ERROR_QUIET
        )
        if(NOT _sys_libstdcpp OR NOT IS_ABSOLUTE "${_sys_libstdcpp}" OR NOT EXISTS "${_sys_libstdcpp}")
            find_file(_sys_libstdcpp_found
                NAMES libstdc++.so.6
                PATHS /lib64 /usr/lib64 /usr/lib/x86_64-linux-gnu /lib/x86_64-linux-gnu
                NO_DEFAULT_PATH
            )
            if(_sys_libstdcpp_found)
                set(_sys_libstdcpp "${_sys_libstdcpp_found}")
            endif()
            unset(_sys_libstdcpp_found CACHE)
        endif()

        _pace_get_libstdcpp_minor_version("${_matlab_libstdcpp}" _matlab_ver)
        _pace_get_libstdcpp_minor_version("${_sys_libstdcpp}" _sys_ver)

        if(_matlab_ver GREATER -1 AND _sys_ver GREATER -1 AND _matlab_ver GREATER _sys_ver)
            set(_use_matlab TRUE)
        endif()
        message(STATUS
            "[PACE] libstdc++.so.6 compatibility check: OS=${_sys_ver} (${_sys_libstdcpp}), "
            "MATLAB=${_matlab_ver} (${_matlab_libstdcpp}) -> use MATLAB sys/os: ${_use_matlab}"
        )
    endif()

    set_property(GLOBAL PROPERTY _PACE_USE_MATLAB_LIBSTDCPP "${_use_matlab}")
    set(${out_use_matlab} "${_use_matlab}" PARENT_SCOPE)
    set(${out_sys_os_dir} "${_sys_os_dir}" PARENT_SCOPE)
endfunction()
