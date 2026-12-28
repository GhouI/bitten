/* The host's Vulkan driver: finding it, handing work to its queue, and
 * freeing things once the work that may use them is over.
 *
 * All queues of the program share one of the driver's, whose submissions
 * begin in order. Each ends by raising `timeline` to a number of its own. */
#define _GNU_SOURCE
#include "vk.h"
#include <dlfcn.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

#include "dx.h"

struct vk vk = {.lock = PTHREAD_RECURSIVE_MUTEX_INITIALIZER_NP, .submitted_one = PTHREAD_COND_INITIALIZER};
static bool usable;
static VkExtensionProperties *extensions;
static uint32_t extension_count;

bool bn_vk_check(VkResult r, const char *what) {
    if (r == VK_SUCCESS) return true;
    if (r == VK_ERROR_DEVICE_LOST) vk.lost = true;
    fprintf(stderr, "bitten: Vulkan: %.60s: error %d\n", what, r);
    return false;
}
bool bn_vk_extension(const char *name) {
    for (uint32_t i = 0; i < extension_count; i++)
        if (!strcmp(extensions[i].extensionName, name)) return true;
    return false;
}

/* What a device has to have, by the names of its features. */
#define NEED10(X) \
    X(shaderInt64) X(shaderInt16) X(imageCubeArray) X(independentBlend) X(sampleRateShading) X(shaderClipDistance) X(geometryShader) \
    X(fragmentStoresAndAtomics) X(vertexPipelineStoresAndAtomics) X(fullDrawIndexUint32) X(drawIndirectFirstInstance) X(depthBiasClamp) \
    X(shaderImageGatherExtended) X(shaderStorageImageReadWithoutFormat) X(shaderStorageImageWriteWithoutFormat) \
    X(shaderSampledImageArrayDynamicIndexing) X(shaderStorageImageArrayDynamicIndexing)
#define NEED11(X) X(storageBuffer16BitAccess) X(shaderDrawParameters)
#define NEED12(X) \
    X(bufferDeviceAddress) X(timelineSemaphore) X(hostQueryReset) X(scalarBlockLayout) X(shaderInt8) X(storageBuffer8BitAccess) X(shaderFloat16) \
    X(runtimeDescriptorArray) X(descriptorBindingPartiallyBound) X(descriptorBindingUpdateUnusedWhilePending) \
    X(descriptorBindingSampledImageUpdateAfterBind) X(descriptorBindingStorageImageUpdateAfterBind) \
    X(descriptorBindingUniformTexelBufferUpdateAfterBind) X(descriptorBindingStorageTexelBufferUpdateAfterBind) \
    X(shaderUniformTexelBufferArrayDynamicIndexing) X(shaderStorageTexelBufferArrayDynamicIndexing) \
    X(shaderSampledImageArrayNonUniformIndexing) X(shaderStorageImageArrayNonUniformIndexing) \
    X(shaderUniformTexelBufferArrayNonUniformIndexing) X(shaderStorageTexelBufferArrayNonUniformIndexing) \
    X(shaderOutputViewportIndex) X(shaderOutputLayer)
#define NEED13(X) X(dynamicRendering) X(synchronization2) X(shaderDemoteToHelperInvocation) X(maintenance4)
/* And what it may have. */
#define LIKE10(X) \
    X(samplerAnisotropy) X(depthClamp) X(fillModeNonSolid) X(largePoints) X(multiViewport) X(dualSrcBlend) X(alphaToOne) X(shaderResourceMinLod) \
    X(occlusionQueryPrecise) X(robustBufferAccess) X(textureCompressionBC) X(shaderStorageImageMultisample)

struct features {
    VkPhysicalDeviceFeatures2 f10;
    VkPhysicalDeviceVulkan11Features f11;
    VkPhysicalDeviceVulkan12Features f12;
    VkPhysicalDeviceVulkan13Features f13;
    VkPhysicalDeviceVertexAttributeDivisorFeaturesEXT divisor;
    VkPhysicalDeviceRobustness2FeaturesEXT robust;
    VkPhysicalDeviceFragmentShaderBarycentricFeaturesKHR barycentric;
    VkPhysicalDeviceMaintenance5FeaturesKHR five;
};
/* The chain of features, with those of extensions the device has. */
static void chain(struct features *f) {
    memset(f, 0, sizeof *f);
    f->f10.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2;
    f->f11.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_1_FEATURES;
    f->f12.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES;
    f->f13.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES;
    f->divisor.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VERTEX_ATTRIBUTE_DIVISOR_FEATURES_EXT;
    f->robust.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_ROBUSTNESS_2_FEATURES_EXT;
    f->barycentric.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FRAGMENT_SHADER_BARYCENTRIC_FEATURES_KHR;
    f->five.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MAINTENANCE_5_FEATURES_KHR;
    f->f10.pNext = &f->f11;
    f->f11.pNext = &f->f12;
    f->f12.pNext = &f->f13;
    void **end = &f->f13.pNext;
    if (bn_vk_extension(VK_EXT_VERTEX_ATTRIBUTE_DIVISOR_EXTENSION_NAME)) *end = &f->divisor, end = &f->divisor.pNext;
    if (bn_vk_extension(VK_EXT_ROBUSTNESS_2_EXTENSION_NAME)) *end = &f->robust, end = &f->robust.pNext;
    if (bn_vk_extension(VK_KHR_FRAGMENT_SHADER_BARYCENTRIC_EXTENSION_NAME)) *end = &f->barycentric, end = &f->barycentric.pNext;
    if (bn_vk_extension(VK_KHR_MAINTENANCE_5_EXTENSION_NAME)) *end = &f->five;
}

static void find_extensions(VkPhysicalDevice d) {
    extension_count = 0;
    vk.EnumerateDeviceExtensionProperties(d, NULL, &extension_count, NULL);
    free(extensions);
    extensions = calloc(extension_count + 1, sizeof *extensions);
    vk.EnumerateDeviceExtensionProperties(d, NULL, &extension_count, extensions);
}
static bool has_queue(VkPhysicalDevice d, uint32_t *family) {
    uint32_t n = 0;
    vk.GetPhysicalDeviceQueueFamilyProperties(d, &n, NULL);
    VkQueueFamilyProperties q[n ? n : 1];
    vk.GetPhysicalDeviceQueueFamilyProperties(d, &n, q);
    for (uint32_t i = 0; i < n; i++)
        if ((q[i].queueFlags & (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT)) == (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT)) {
            *family = i;
            return true;
        }
    return false;
}
/* The features to ask for; false, with the name, when one that is needed is missing. */
static bool features(VkPhysicalDevice d, struct features *want, const char **missing) {
    struct features have;
    chain(&have);
    chain(want);
    vk.GetPhysicalDeviceFeatures2(d, &have.f10);
#define NEED(part, name) if (!have.part name) { *missing = #name; return false; } want->part name = VK_TRUE;
#define X(name) NEED(f10.features., name)
    NEED10(X)
#undef X
#define X(name) NEED(f11., name)
    NEED11(X)
#undef X
#define X(name) NEED(f12., name)
    NEED12(X)
#undef X
#define X(name) NEED(f13., name)
    NEED13(X)
#undef X
#define X(name) want->f10.features.name = have.f10.features.name;
    LIKE10(X)
#undef X
    want->f12.samplerMirrorClampToEdge = have.f12.samplerMirrorClampToEdge;
    want->f12.shaderBufferInt64Atomics = have.f12.shaderBufferInt64Atomics;
    want->divisor.vertexAttributeInstanceRateDivisor = have.divisor.vertexAttributeInstanceRateDivisor;
    want->divisor.vertexAttributeInstanceRateZeroDivisor = have.divisor.vertexAttributeInstanceRateZeroDivisor;
    want->robust.nullDescriptor = have.robust.nullDescriptor;
    want->barycentric.fragmentShaderBarycentric = have.barycentric.fragmentShaderBarycentric;
    want->five.maintenance5 = have.five.maintenance5;
    return true;
}
static bool properties(VkPhysicalDevice d, VkPhysicalDeviceProperties2 *p) {
    static VkPhysicalDeviceVulkan12Properties p12;
    static VkPhysicalDeviceExternalMemoryHostPropertiesEXT host;
    p12 = (VkPhysicalDeviceVulkan12Properties){.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_PROPERTIES};
    host = (VkPhysicalDeviceExternalMemoryHostPropertiesEXT){.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_EXTERNAL_MEMORY_HOST_PROPERTIES_EXT};
    *p = (VkPhysicalDeviceProperties2){.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &p12};
    if (bn_vk_extension(VK_EXT_EXTERNAL_MEMORY_HOST_EXTENSION_NAME)) p12.pNext = &host;
    vk.GetPhysicalDeviceProperties2(d, p);
    vk.host_alignment = (uint32_t)host.minImportedHostPointerAlignment;
    return p12.shaderSignedZeroInfNanPreserveFloat32 && p12.maxPerStageDescriptorUpdateAfterBindSampledImages >= VK_TEXTURES &&
           p12.maxPerStageDescriptorUpdateAfterBindStorageImages >= VK_TEXTURES && p12.maxPerStageDescriptorUpdateAfterBindSamplers >= VK_SAMPLERS;
}

/* The best of the devices: a graphics card before one in the processor before the processor itself, which is only for
 * tests, when BITTEN_METAL is "vulkan" or a part of its name: bitten has a renderer of its own for that. */
static bool choose(const char *how) {
    const char *named = how && strcmp(how, "vulkan") ? how : NULL;
    VkPhysicalDevice all[16];
    uint32_t n = 16;
    VkResult r = vk.EnumeratePhysicalDevices(vk.instance, &n, all);
    if (r != VK_SUCCESS && r != VK_INCOMPLETE) return false;
    int best = -1;
    bool talk = getenv("BITTEN_METAL_DEBUG") != NULL;
    for (uint32_t i = 0; i < n; i++) {
        VkPhysicalDeviceProperties2 p;
        struct features f;
        uint32_t family = 0;
        const char *missing = NULL;
        find_extensions(all[i]);
        bool limits = properties(all[i], &p);
        int score = p.properties.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU ? 3
                  : p.properties.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU ? 2 : p.properties.deviceType == VK_PHYSICAL_DEVICE_TYPE_CPU ? 0 : 1;
        if (p.properties.apiVersion < VK_API_VERSION_1_3) missing = "Vulkan 1.3";
        else if (!has_queue(all[i], &family)) missing = "a queue for drawing and computing";
        else if (!limits) missing = "tables large enough";
        else if (!features(all[i], &f, &missing)) (void)0;
        else if (named && !strstr(p.properties.deviceName, named)) missing = "the name asked for";
        else if (!score && !how) missing = "a graphics card";
        if (talk) fprintf(stderr, "metal: Vulkan device %s: %s%s\n", p.properties.deviceName, missing ? "lacks " : "usable", missing ? missing : "");
        if (missing || score <= best) continue;
        best = score;
        vk.physical = all[i];
        vk.family = family;
    }
    return best >= 0;
}

static VkBool32 VKAPI_PTR complain(VkDebugUtilsMessageSeverityFlagBitsEXT s, VkDebugUtilsMessageTypeFlagsEXT t,
                                   const VkDebugUtilsMessengerCallbackDataEXT *d, void *context) {
    (void)s, (void)t, (void)context;
    /* a colour the pass has nothing for is dropped, in Metal as in Vulkan */
    if (d->pMessageIdName && !strcmp(d->pMessageIdName, "Undefined-Value-ShaderFragmentOutputMismatch") &&
        strstr(d->pMessage, "`VK_FORMAT_UNDEFINED`"))
        return VK_FALSE;
    fprintf(stderr, "vulkan: %s\n", d->pMessage);
    return VK_FALSE;
}

static bool make_instance(PFN_vkGetInstanceProcAddr get, PFN_vkCreateInstance create) {
    /* the validation layers, when asked for */
    const char *layer = "VK_LAYER_KHRONOS_validation", *more[] = {VK_EXT_DEBUG_UTILS_EXTENSION_NAME};
    bool checks = getenv("BITTEN_VULKAN_VALIDATE") != NULL;
    VkApplicationInfo app = {.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .pEngineName = "bitten", .apiVersion = VK_API_VERSION_1_3};
    VkValidationFeatureEnableEXT sync = VK_VALIDATION_FEATURE_ENABLE_SYNCHRONIZATION_VALIDATION_EXT;
    VkValidationFeaturesEXT validation = {.sType = VK_STRUCTURE_TYPE_VALIDATION_FEATURES_EXT, .enabledValidationFeatureCount = 1, .pEnabledValidationFeatures = &sync};
    VkDebugUtilsMessengerCreateInfoEXT messages = {
        .sType = VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
        .pNext = &validation,
        .messageSeverity = VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT | VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT,
        .messageType = VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT,
        .pfnUserCallback = complain,
    };
    VkInstanceCreateInfo i = {.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app};
    if (checks) {
        i.pNext = &messages;
        i.enabledLayerCount = i.enabledExtensionCount = 1;
        i.ppEnabledLayerNames = &layer;
        i.ppEnabledExtensionNames = more;
    }
    VkResult r = create(&i, NULL, &vk.instance);
    if (r != VK_SUCCESS) return false;
    if (checks) {
        PFN_vkCreateDebugUtilsMessengerEXT listen = (PFN_vkCreateDebugUtilsMessengerEXT)get(vk.instance, "vkCreateDebugUtilsMessengerEXT");
        VkDebugUtilsMessengerEXT m;
        messages.pNext = NULL;
        if (listen) listen(vk.instance, &messages, NULL, &m);
    }
    return true;
}

static bool make_device(void) {
    struct features f;
    const char *missing, *names[16];
    uint32_t n = 0;
    find_extensions(vk.physical);
    features(vk.physical, &f, &missing);
    if (f.divisor.vertexAttributeInstanceRateDivisor) names[n++] = VK_EXT_VERTEX_ATTRIBUTE_DIVISOR_EXTENSION_NAME;
    if (f.robust.nullDescriptor) names[n++] = VK_EXT_ROBUSTNESS_2_EXTENSION_NAME;
    if (f.barycentric.fragmentShaderBarycentric) names[n++] = VK_KHR_FRAGMENT_SHADER_BARYCENTRIC_EXTENSION_NAME;
    if (f.five.maintenance5) names[n++] = VK_KHR_MAINTENANCE_5_EXTENSION_NAME;
    const char *plain[] = {VK_EXT_EXTERNAL_MEMORY_HOST_EXTENSION_NAME, VK_EXT_SHADER_STENCIL_EXPORT_EXTENSION_NAME};
    for (size_t i = 0; i < sizeof plain / sizeof plain[0]; i++)
        if (bn_vk_extension(plain[i])) names[n++] = plain[i];
    /* a chain with only the extensions asked for */
    f.f13.pNext = NULL;
    void **end = &f.f13.pNext;
    f.divisor.pNext = f.robust.pNext = f.barycentric.pNext = f.five.pNext = NULL;
    if (f.divisor.vertexAttributeInstanceRateDivisor) *end = &f.divisor, end = &f.divisor.pNext;
    if (f.robust.nullDescriptor) *end = &f.robust, end = &f.robust.pNext;
    if (f.barycentric.fragmentShaderBarycentric) *end = &f.barycentric, end = &f.barycentric.pNext;
    if (f.five.maintenance5) *end = &f.five;
    float priority = 1;
    VkDeviceQueueCreateInfo q = {.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueFamilyIndex = vk.family, .queueCount = 1, .pQueuePriorities = &priority};
    VkDeviceCreateInfo i = {
        .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .pNext = &f.f10, .queueCreateInfoCount = 1, .pQueueCreateInfos = &q,
        .enabledExtensionCount = n, .ppEnabledExtensionNames = names,
    };
    if (!VK_CHECK(vk.CreateDevice(vk.physical, &i, NULL, &vk.device))) return false;
    vk.divisor = f.divisor.vertexAttributeInstanceRateDivisor;
    vk.zero_divisor = f.divisor.vertexAttributeInstanceRateZeroDivisor;
    vk.null_descriptor = f.robust.nullDescriptor;
    vk.clamp = f.f10.features.depthClamp;
    vk.lines = f.f10.features.fillModeNonSolid;
    vk.wide_points = f.f10.features.largePoints;
    vk.min_lod = f.f10.features.shaderResourceMinLod;
    vk.multi_viewport = f.f10.features.multiViewport;
    vk.dual_source = f.f10.features.dualSrcBlend;
    vk.alpha_to_one = f.f10.features.alphaToOne;
    vk.anisotropy = f.f10.features.samplerAnisotropy;
    vk.precise = f.f10.features.occlusionQueryPrecise;
    vk.a8 = f.five.maintenance5;
    vk.mirror_clamp = f.f12.samplerMirrorClampToEdge;
    vk.barycentric = f.barycentric.fragmentShaderBarycentric;
    vk.info.bc = f.f10.features.textureCompressionBC;
    vk.info.stencil_export = bn_vk_extension(VK_EXT_SHADER_STENCIL_EXPORT_EXTENSION_NAME);
    return true;
}

static void describe(void) {
    VkPhysicalDeviceProperties2 p;
    properties(vk.physical, &p);
    struct bn_vk_info *i = &vk.info;
    vk.limits = p.properties.limits;
    vk.GetPhysicalDeviceMemoryProperties(vk.physical, &vk.memory);
    snprintf(i->name, sizeof i->name, "%s", p.properties.deviceName);
    i->id = (uint64_t)p.properties.vendorID << 32 | p.properties.deviceID;
    i->low_power = p.properties.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU;
    i->unified = true;
    for (uint32_t h = 0; h < vk.memory.memoryHeapCount; h++) {
        if (vk.memory.memoryHeaps[h].flags & VK_MEMORY_HEAP_DEVICE_LOCAL_BIT) {
            if (vk.memory.memoryHeaps[h].size > i->working_set) i->working_set = vk.memory.memoryHeaps[h].size;
        } else {
            i->unified = false;
        }
    }
    i->working_set -= i->working_set / 4;
    VkPhysicalDeviceVulkan11Properties p11 = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_1_PROPERTIES};
    VkPhysicalDeviceVulkan13Properties p13 = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_PROPERTIES, .pNext = &p11};
    VkPhysicalDeviceProperties2 q = {.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &p13};
    vk.GetPhysicalDeviceProperties2(vk.physical, &q);
    i->max_buffer = p11.maxMemoryAllocationSize < p13.maxBufferSize ? p11.maxMemoryAllocationSize : p13.maxBufferSize;
    for (int a = 0; a < 3; a++) i->max_group[a] = vk.limits.maxComputeWorkGroupSize[a];
    i->max_group_threads = vk.limits.maxComputeWorkGroupInvocations;
    i->max_threadgroup_bytes = vk.limits.maxComputeSharedMemorySize;
    i->samples = vk.limits.framebufferColorSampleCounts & vk.limits.framebufferDepthSampleCounts & vk.limits.framebufferStencilSampleCounts;
    VkFormatProperties fp;
    vk.GetPhysicalDeviceFormatProperties(vk.physical, VK_FORMAT_D24_UNORM_S8_UINT, &fp);
    i->depth24 = fp.optimalTilingFeatures & VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT;
    vk.GetPhysicalDeviceFormatProperties(vk.physical, VK_FORMAT_R32G32B32A32_SFLOAT, &fp);
    i->float_filter = fp.optimalTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT;
    VkImageFormatProperties ip;
    i->float_samples = vk.GetPhysicalDeviceImageFormatProperties(vk.physical, VK_FORMAT_R32G32B32A32_SFLOAT, VK_IMAGE_TYPE_2D, VK_IMAGE_TILING_OPTIMAL,
                                                                 VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT, 0, &ip) == VK_SUCCESS && (ip.sampleCounts & VK_SAMPLE_COUNT_4_BIT);
}

/* The tables of set 0, and the layout every pipeline has. */
static bool make_tables(void) {
    static const VkDescriptorType types[BN_TABLES] = {
        [BN_TABLE_SAMPLED] = VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, [BN_TABLE_STORED] = VK_DESCRIPTOR_TYPE_STORAGE_IMAGE,
        [BN_TABLE_SAMPLERS] = VK_DESCRIPTOR_TYPE_SAMPLER, [BN_TABLE_TEXELS] = VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER,
        [BN_TABLE_STORED_TEXELS] = VK_DESCRIPTOR_TYPE_STORAGE_TEXEL_BUFFER,
    };
    VkDescriptorSetLayoutBinding b[BN_TABLES];
    VkDescriptorBindingFlags flags[BN_TABLES];
    VkDescriptorPoolSize sizes[BN_TABLES];
    for (uint32_t i = 0; i < BN_TABLES; i++) {
        uint32_t n = i == BN_TABLE_SAMPLERS ? VK_SAMPLERS : VK_TEXTURES;
        b[i] = (VkDescriptorSetLayoutBinding){.binding = i, .descriptorType = types[i], .descriptorCount = n, .stageFlags = VK_SHADER_STAGE_ALL};
        sizes[i] = (VkDescriptorPoolSize){types[i], n};
        flags[i] = VK_DESCRIPTOR_BINDING_PARTIALLY_BOUND_BIT | VK_DESCRIPTOR_BINDING_UPDATE_AFTER_BIND_BIT | VK_DESCRIPTOR_BINDING_UPDATE_UNUSED_WHILE_PENDING_BIT;
    }
    VkDescriptorSetLayoutBindingFlagsCreateInfo bf = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_BINDING_FLAGS_CREATE_INFO, .bindingCount = BN_TABLES, .pBindingFlags = flags};
    VkDescriptorSetLayoutCreateInfo l = {
        .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .pNext = &bf, .flags = VK_DESCRIPTOR_SET_LAYOUT_CREATE_UPDATE_AFTER_BIND_POOL_BIT,
        .bindingCount = BN_TABLES, .pBindings = b,
    };
    VkDescriptorPoolCreateInfo p = {
        .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .flags = VK_DESCRIPTOR_POOL_CREATE_UPDATE_AFTER_BIND_BIT, .maxSets = 1,
        .poolSizeCount = BN_TABLES, .pPoolSizes = sizes,
    };
    VkDescriptorPool pool;
    if (!VK_CHECK(vk.CreateDescriptorSetLayout(vk.device, &l, NULL, &vk.set_layout)) || !VK_CHECK(vk.CreateDescriptorPool(vk.device, &p, NULL, &pool))) return false;
    VkDescriptorSetAllocateInfo a = {.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = pool, .descriptorSetCount = 1, .pSetLayouts = &vk.set_layout};
    VkPushConstantRange push = {VK_SHADER_STAGE_ALL, 0, 4 * BN_PUSH_WORDS};
    VkPipelineLayoutCreateInfo pl = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &vk.set_layout, .pushConstantRangeCount = 1, .pPushConstantRanges = &push,
    };
    vk.used = calloc(VK_TEXTURES, 1);
    return vk.used && VK_CHECK(vk.AllocateDescriptorSets(vk.device, &a, &vk.set)) && VK_CHECK(vk.CreatePipelineLayout(vk.device, &pl, NULL, &vk.layout));
}

static void start(void) {
    const char *how = getenv("BITTEN_METAL");
    if (how && !*how) how = NULL;
    if (how && !strcmp(how, "software")) return;
    void *lib = dlopen("libvulkan.so.1", RTLD_NOW | RTLD_LOCAL);
    PFN_vkGetInstanceProcAddr get = lib ? (PFN_vkGetInstanceProcAddr)dlsym(lib, "vkGetInstanceProcAddr") : NULL;
    if (!get) return;
#define X(name) vk.name = (PFN_vk##name)get(NULL, "vk" #name);
    VK_GLOBAL(X)
#undef X
    if (!vk.EnumerateInstanceVersion || !make_instance(get, vk.CreateInstance)) return;
#define X(name) vk.name = (PFN_vk##name)get(vk.instance, "vk" #name);
    VK_INSTANCE(X)
#undef X
    if (!choose(how) || !make_device()) return;
#define X(name) vk.name = (PFN_vk##name)vk.GetDeviceProcAddr(vk.device, "vk" #name); if (!vk.name) { fprintf(stderr, "bitten: Vulkan has no vk" #name "\n"); return; }
    VK_DEVICE(X)
#undef X
    vk.GetMemoryHostPointerPropertiesEXT = (PFN_vkGetMemoryHostPointerPropertiesEXT)vk.GetDeviceProcAddr(vk.device, "vkGetMemoryHostPointerPropertiesEXT");
    vk.GetDeviceQueue(vk.device, vk.family, 0, &vk.queue);
    describe();
    VkSemaphoreTypeCreateInfo t = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_TYPE_CREATE_INFO, .semaphoreType = VK_SEMAPHORE_TYPE_TIMELINE};
    VkSemaphoreCreateInfo s = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO, .pNext = &t};
    vk.retired_end = &vk.retired;
    VkPipelineCacheCreateInfo cache = {.sType = VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO};
    VK_CHECK(vk.CreatePipelineCache(vk.device, &cache, NULL, &vk.cache));
    if (!VK_CHECK(vk.CreateSemaphore(vk.device, &s, NULL, &vk.timeline)) || !make_tables()) return;
    vk.nowhere = bitten_vulkan_buffer(1 << 16, true, NULL);
    if (!vk.nowhere) return;
    bitten_vulkan_sampler(BN_SAMP_DEFAULT);                    /* the first, for what is not set */
    usable = true;
    if (getenv("BITTEN_METAL_DEBUG")) fprintf(stderr, "metal: drawing with Vulkan on %s\n", vk.info.name);
}
const struct bn_vk_info *bitten_vulkan(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, start);
    return usable ? &vk.info : NULL;
}

/* ---- what is under way ---- */

uint64_t bn_vk_now(void) {
    uint64_t v = 0;
    if (vk.lost || vk.GetSemaphoreCounterValue(vk.device, vk.timeline, &v) != VK_SUCCESS) return UINT64_MAX;
    return v;
}
void bn_vk_retire(void (*destroy)(void *), void *what) {
    struct vk_retired *r = malloc(sizeof *r);
    if (!r) return;
    *r = (struct vk_retired){vk.serial, destroy, what, NULL};
    *vk.retired_end = r;
    vk.retired_end = &r->next;
}
/* Take in what has finished, and free what waited for it. With the lock held. */
void bn_vk_collect(void) {
    uint64_t now = bn_vk_now(), oldest = vk.setup ? vk.setup_serial : UINT64_MAX;
    for (struct bn_vk_commands *c = vk.first, *next; c; c = next) {
        next = c->after;
        if (c->sent && c->value <= now) bn_vk_commands_done(c);
        else if (c->serial < oldest) oldest = c->serial;
    }
    while (vk.retired && vk.retired->serial < oldest) {
        struct vk_retired *r = vk.retired;
        vk.retired = r->next;
        if (!vk.retired) vk.retired_end = &vk.retired;
        r->free(r->what);
        free(r);
    }
}
bool bn_vk_reached(uint64_t value) {
    VkSemaphoreWaitInfo w = {.sType = VK_STRUCTURE_TYPE_SEMAPHORE_WAIT_INFO, .semaphoreCount = 1, .pSemaphores = &vk.timeline, .pValues = &value};
    return !vk.lost && VK_CHECK(vk.WaitSemaphores(vk.device, &w, UINT64_MAX));
}
uint64_t bitten_vulkan_progress(uint64_t seen) {
    pthread_mutex_lock(&vk.lock);
    while (vk.submitted <= seen && !vk.lost) pthread_cond_wait(&vk.submitted_one, &vk.lock);
    pthread_mutex_unlock(&vk.lock);
    bn_vk_reached(seen + 1);
    uint64_t now = bn_vk_now();
    return now == UINT64_MAX ? seen : now;
}
DX_EXPORT("_bitten_vulkan_progress", bitten_vulkan_progress);
DX_EXPORT("_bitten_vulkan", bitten_vulkan);
