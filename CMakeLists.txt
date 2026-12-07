cmake_minimum_required(VERSION 3.25)

set(CMAKE_SYSTEM_NAME iOS)
set(CMAKE_OSX_DEPLOYMENT_TARGET "17.0" CACHE STRING "Minimum iOS version")
set(CMAKE_OSX_ARCHITECTURES "arm64" CACHE STRING "Target architecture")
set(CMAKE_Swift_LANGUAGE_VERSION 5)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

project(NearbyChess LANGUAGES Swift C CXX)

if(NOT CMAKE_GENERATOR STREQUAL "Xcode")
    message(FATAL_ERROR "Generate this iOS app with CMake's Xcode generator")
endif()

set(IOS_BUNDLE_ID "com.younhj.nearbychess" CACHE STRING "App Store Connect bundle ID")
set(IOS_DEVELOPMENT_TEAM "" CACHE STRING "Apple Developer Program team ID")
# Bump APP_BUILD for every TestFlight upload.
set(APP_VERSION "1.0")
set(APP_BUILD "19")

file(GLOB APP_SOURCES CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/Sources/*.swift")
# Recorded move sounds: lichess "standard" set (AGPLv3+).
file(GLOB APP_SOUNDS CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/Resources/Sounds/*.caf")

# Stockfish (GPLv3). Fetched on the Mac by scripts/mac-side/fetch-stockfish.sh; not committed.
set(SF_DIR "${CMAKE_CURRENT_SOURCE_DIR}/third_party/stockfish/src")
set(SF_NETS
    "${CMAKE_CURRENT_SOURCE_DIR}/third_party/nets/nn-1c0000000000.nnue"
    "${CMAKE_CURRENT_SOURCE_DIR}/third_party/nets/nn-37f18f62d772.nnue")
if(NOT EXISTS "${SF_DIR}/uci.cpp")
    message(FATAL_ERROR "Stockfish sources missing: run scripts/mac-side/fetch-stockfish.sh")
endif()
file(GLOB SF_SOURCES
    "${SF_DIR}/*.cpp" "${SF_DIR}/nnue/*.cpp" "${SF_DIR}/nnue/features/*.cpp" "${SF_DIR}/syzygy/*.cpp")
list(FILTER SF_SOURCES EXCLUDE REGEX ".*/main\\.cpp$")
set(ENGINE_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/Engine/StockfishBridge.cpp" ${SF_SOURCES})
# Always optimise the engine, even in Debug simulator builds.
set_source_files_properties(${ENGINE_SOURCES} PROPERTIES COMPILE_OPTIONS
    "-O3;-DNDEBUG;-DIS_64BIT;-DUSE_POPCNT;-DUSE_NEON=8;-DUSE_PTHREADS;-DNNUE_EMBEDDING_OFF;-w")

add_executable(NearbyChess MACOSX_BUNDLE
    ${APP_SOURCES}
    ${ENGINE_SOURCES}
    Resources/Assets.xcassets
    Resources/PrivacyInfo.xcprivacy
    ${APP_SOUNDS}
    ${SF_NETS}
)

set_source_files_properties(Resources/Assets.xcassets Resources/PrivacyInfo.xcprivacy ${APP_SOUNDS} ${SF_NETS}
    PROPERTIES MACOSX_PACKAGE_LOCATION Resources)

set_target_properties(NearbyChess PROPERTIES
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Resources/Info.plist.in"
    XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "${IOS_BUNDLE_ID}"
    XCODE_ATTRIBUTE_MARKETING_VERSION "${APP_VERSION}"
    XCODE_ATTRIBUTE_CURRENT_PROJECT_VERSION "${APP_BUILD}"
    XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2"
    XCODE_ATTRIBUTE_SWIFT_VERSION "5"
    XCODE_ATTRIBUTE_SWIFT_OBJC_BRIDGING_HEADER "${CMAKE_CURRENT_SOURCE_DIR}/Engine/NearbyChess-Bridging-Header.h"
    XCODE_ATTRIBUTE_CLANG_CXX_LANGUAGE_STANDARD "c++17"
    XCODE_ATTRIBUTE_CODE_SIGN_STYLE "Automatic"
    XCODE_ATTRIBUTE_DEVELOPMENT_TEAM "${IOS_DEVELOPMENT_TEAM}"
    XCODE_ATTRIBUTE_SKIP_INSTALL "NO"
    XCODE_ATTRIBUTE_INSTALL_PATH "/Applications"
    XCODE_ATTRIBUTE_LD_RUNPATH_SEARCH_PATHS "@executable_path/Frameworks"
    XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_APPICON_NAME "AppIcon"
    XCODE_ATTRIBUTE_DEBUG_INFORMATION_FORMAT "dwarf-with-dsym"
    # Simulator automation (LaunchFlags) is compiled only into Debug builds.
    XCODE_ATTRIBUTE_SWIFT_ACTIVE_COMPILATION_CONDITIONS[variant=Debug] "DEBUG"
)
