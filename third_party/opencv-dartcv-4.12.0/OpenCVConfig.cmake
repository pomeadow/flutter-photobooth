# Picks the prebuilt OpenCV 4.12.0 (core + imgproc, built by dartcv4 2.3.3)
# for the architecture dartcv4's hook is building. Used through
# pubspec.yaml → hooks.user_defines.dartcv4.macos.opencv_dir.
if(CMAKE_OSX_ARCHITECTURES MATCHES "arm64")
  include("${CMAKE_CURRENT_LIST_DIR}/macos-arm64/lib/cmake/opencv4/OpenCVConfig.cmake")
else()
  include("${CMAKE_CURRENT_LIST_DIR}/macos-x64/lib/cmake/opencv4/OpenCVConfig.cmake")
endif()
