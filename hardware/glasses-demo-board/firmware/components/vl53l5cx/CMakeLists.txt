idf_component_register(SRCS vl53l5cx_api.c platform.c INCLUDE_DIRS . PRIV_REQUIRES freertos)
target_compile_options(${COMPONENT_LIB} PRIVATE -Wno-unused-variable -Wno-maybe-uninitialized)
