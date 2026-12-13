# PS5_Vulkan-dist

Automated prebuilt distribution of **RADV (Mesa 26.2 with PS5 winsys & VideoOut WSI)** and **`libps5platform.a`** for PlayStation 5 homebrew projects, built periodically from upstream:

- [mihawk-99/PS5_Vulkan](https://github.com/mihawk-99/PS5_Vulkan) (GPL-3.0-or-later)
- [mihawk-99/PS5_Mesa](https://github.com/mihawk-99/PS5_Mesa) (MIT)
- [mihawk-99/PS5_PayloadSDK](https://github.com/mihawk-99/PS5_PayloadSDK) (GPL-3.0)

Build conventions and linking layout follow [mihawk-99/PS5_VulkanTemplate](https://github.com/mihawk-99/PS5_VulkanTemplate).

## Release Naming

Each release tag and name uses `<YYYYMMDD>-<short_sha>`, where `<YYYYMMDD>` is the UTC build date and `<short_sha>` is the 7-character commit hash of `mihawk-99/PS5_Vulkan` `main`.

## Archive Contents (`ps5-vulkan-radv-<tag>.tar.xz`)

- `lib/libvulkan_radeon.ps5.a` — static RADV + ACO + NIR + Mesa Vulkan runtime (`release` build, `-Db_ndebug=true`)
- `lib/radv-local.o` — localized relocatable object (unresolved weak symbols nulled; only `vk_icdGetInstanceProcAddr`, `vk_icdNegotiateLoaderICDInterfaceVersion`, and `vk_icdGetPhysicalDeviceProcAddr` exported)
- `lib/libps5platform.a` — PS5 platform layer from `mihawk-99/PS5_PayloadSDK`
- `include/vulkan/`, `include/vk_video/`, `include/ps5platform/` — matching headers
- `PROVENANCE.txt` — exact upstream commit hashes (`PS5_Vulkan`, `PS5_Mesa`, `PS5_PayloadSDK`) and SHA-256 checksums of every shipped binary
- `LICENSE` (`PS5_Vulkan` GPL-3.0) and `LICENSE.Mesa` (`PS5_Mesa` MIT)
