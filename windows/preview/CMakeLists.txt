# Build a small out-of-process renderer with the system .NET Framework compiler.
# Pin the WebView2 SDK independently of the user's Evergreen runtime.
set(version 1.0.3537.50)
set(package "${CMAKE_CURRENT_BINARY_DIR}/webview2-${version}.zip")
set(sdk "${CMAKE_CURRENT_BINARY_DIR}/sdk-${version}")
set(core "${sdk}/lib/net462/Microsoft.Web.WebView2.Core.dll")
if(NOT EXISTS "${core}")
  file(DOWNLOAD
    "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/${version}/microsoft.web.webview2.${version}.nupkg"
    "${package}" TLS_VERIFY ON
    EXPECTED_HASH SHA256=5ea526bbd728adda0da4d31219267e96460494a427e4894c4e09d9f320f4b9aa)
  file(MAKE_DIRECTORY "${sdk}")
  execute_process(COMMAND "${CMAKE_COMMAND}" -E tar xf "${package}"
    WORKING_DIRECTORY "${sdk}" RESULT_VARIABLE extract_status)
  if(NOT extract_status EQUAL 0)
    message(FATAL_ERROR "Could not extract WebView2 SDK")
  endif()
endif()
set(helper "${CMAKE_CURRENT_BINARY_DIR}/BlogPreview.exe")
configure_file(Renderer.cs Renderer.cs COPYONLY)
add_custom_command(OUTPUT "${helper}"
  COMMAND "$ENV{WINDIR}/Microsoft.NET/Framework64/v4.0.30319/csc.exe"
    /nologo /target:winexe /platform:x64 /optimize+ /codepage:65001
    /reference:System.Web.Extensions.dll "/reference:${core}" "/out:${helper}"
    Renderer.cs
  WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
  DEPENDS "${CMAKE_CURRENT_BINARY_DIR}/Renderer.cs" "${core}" VERBATIM)
add_custom_target(blog_preview DEPENDS "${helper}")
add_dependencies(${BINARY_NAME} blog_preview)
install(FILES "${helper}" "${core}" "${sdk}/runtimes/win-x64/native/WebView2Loader.dll"
  "${sdk}/LICENSE.txt" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}/preview" COMPONENT Runtime)
