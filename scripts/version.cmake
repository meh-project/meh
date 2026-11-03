set(version "dev-dirty")
set(root "${CMAKE_CURRENT_LIST_DIR}/..")
execute_process(COMMAND git -C "${root}" tag --sort=v:refname
	OUTPUT_VARIABLE tags
	OUTPUT_STRIP_TRAILING_WHITESPACE
	ERROR_QUIET)
string(REPLACE "\n" ";" tags "${tags}")
list(LENGTH tags tag_count)
set(latest "")
if(tag_count GREATER 0)
	list(GET tags -1 latest)
endif()
execute_process(COMMAND git -C "${root}" describe --tags --exact-match HEAD
	OUTPUT_VARIABLE tag
	OUTPUT_STRIP_TRAILING_WHITESPACE
	ERROR_QUIET)
execute_process(COMMAND git -C "${root}" status --porcelain --untracked-files=no
	OUTPUT_VARIABLE dirty
	OUTPUT_STRIP_TRAILING_WHITESPACE
	ERROR_QUIET)
if(latest MATCHES "^v[0-9]" AND tag STREQUAL latest AND dirty STREQUAL "")
	set(version "${latest}")
elseif(latest MATCHES "^v[0-9]")
	set(version "${latest}-dirty")
endif()
set(content "#pragma once\n#define MEH_VERSION \"${version}\"\n")
if(EXISTS "${MEH_VERSION_OUTPUT}")
	file(READ "${MEH_VERSION_OUTPUT}" old)
else()
	set(old "")
endif()
if(NOT old STREQUAL content)
	file(WRITE "${MEH_VERSION_OUTPUT}" "${content}")
endif()
