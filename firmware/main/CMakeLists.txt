set(srcs    app_main.cpp warning.cpp alert_output.cpp mpu6050.cpp s4_outputs.c ble_server.c protocol.c)

set(requires    esp-dl esp32-camera esp_timer esp_rom esp_driver_tsens esp_driver_gpio esp_driver_i2c esp_driver_rmt esp_driver_pcnt esp_driver_usb_serial_jtag bt nvs_flash)


# Embed the ESP-DL model in flash.
idf_build_get_property(component_targets __COMPONENT_TARGETS)
if ("___idf_espressif__esp-dl" IN_LIST component_targets)
   idf_component_get_property(espdl_dir espressif__esp-dl COMPONENT_DIR)
elseif("___idf_esp-dl" IN_LIST component_targets)
   idf_component_get_property(espdl_dir esp-dl COMPONENT_DIR)
endif()
set(cmake_dir ${espdl_dir}/fbs_loader/cmake)
include(${cmake_dir}/utilities.cmake)

# Model filename and linker symbol must match.
set(embed_files models/hipper_s3_224x288_final_D.espdl)

idf_component_register(SRCS ${srcs}
                       INCLUDE_DIRS "."
                       REQUIRES ${requires}
                       PRIV_REQUIRES esp_wifi esp_netif esp_event esp_http_server)


target_add_aligned_binary_data(${COMPONENT_LIB} ${embed_files} BINARY)


