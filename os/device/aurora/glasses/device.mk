# Aurora OS: everything that is the same on the dev kit and the glasses.

# --- The OS layer ------------------------------------------------------------------------
# AuroraAgent: the LLM + agent loop as a persistent privileged system app.
# AuroraShell: the agent-first home screen; replaces Launcher3.
PRODUCT_PACKAGES += \
    AuroraAgent \
    AuroraShell

PRODUCT_COPY_FILES += \
    device/aurora/glasses/permissions/privapp-permissions-aurora.xml:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/permissions/privapp-permissions-aurora.xml \
    device/aurora/glasses/init/init.aurora.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/init.aurora.rc

PRODUCT_PACKAGE_OVERLAYS += device/aurora/glasses/overlay

# --- On-device models --------------------------------------------------------------------
# GGUF files are large (0.5-2 GB) and licensed separately (Qwen2.5: Apache-2.0; Llama 3.2: Llama
# community licence), so they are not in git. scripts/fetch-models.sh downloads them into models/.
PRODUCT_COPY_FILES += \
    $(call find-copy-subdir-files,*.gguf,device/aurora/glasses/models,$(TARGET_COPY_OUT_PRODUCT)/aurora/models)

PRODUCT_PRODUCT_PROPERTIES += \
    ro.aurora.llm.large=/product/aurora/models/qwen2.5-3b-instruct-q4_k_m.gguf \
    ro.aurora.llm.small=/product/aurora/models/qwen2.5-0.5b-instruct-q8_0.gguf \
    ro.aurora.llm.gpu_layers=0 \
    ro.aurora.store.url=https://store.aurora.example

# --- Glasses-appropriate Android -----------------------------------------------------------
# No lock-screen PIN pad on a touchpad: unlock comes from the paired phone (companion app).
PRODUCT_PRODUCT_PROPERTIES += \
    ro.lockscreen.disable.default=true \
    ro.config.low_ram=false \
    dalvik.vm.heapgrowthlimit=256m \
    ro.aurora.version=0.1.0

# Phone apps that make no sense on glasses (Dialer, Contacts UI, Gallery) are left out by not
# inheriting the BSP's phone app list; AuroraShell overrides Launcher3 (see AuroraShell/Android.bp).
