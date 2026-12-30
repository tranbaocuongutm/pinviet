// Điểm vào COM và đăng ký bộ gõ với Text Services Framework.
#include "common.h"
#include <new>
#include <olectl.h>

HINSTANCE g_module;
LONG g_refs;
const CLSID CLSID_PinViet = {0x6b1c3c0e, 0x7c1b, 0x4e0b, {0x9a, 0x55, 0x2d, 0x9c, 0x5d, 0x0b, 0x7a, 0x11}};
const GUID GUID_PinVietProfile = {0xa3f0b6a4, 0x52c8, 0x4b7e, {0x8e, 0x3b, 0x90, 0xc2, 0xb5, 0xd9, 0xe4, 0xf2}};
#ifndef __ITfTextInputProcessorEx_INTERFACE_DEFINED__
const IID IID_ITfTextInputProcessorEx = {0x6e4e2102, 0xf9cd, 0x433d, {0xb4, 0x96, 0x30, 0x3c, 0xe0, 0x3a, 0x65, 0x07}};
#endif
// Khai báo tại đây vì thư viện của MinGW không có đủ các GUID này.
static const GUID CAT_KEYBOARD = {0x34745c63, 0xb2f0, 0x4784, {0x8b, 0x67, 0x5e, 0x12, 0xc8, 0x70, 0x1a, 0x31}};
static const GUID CAT_IMMERSIVE = {0x13a016df, 0x560b, 0x46cd, {0x94, 0x7a, 0x4c, 0x3a, 0xf1, 0xe0, 0xe3, 0x5d}};
static const GUID CAT_SYSTRAY = {0x25504fb4, 0x7bab, 0x4bc1, {0x9c, 0x69, 0xcf, 0x81, 0x89, 0x0f, 0x0e, 0xf5}};
static const LANGID LANG_ZH_CN = MAKELANGID(LANG_CHINESE, SUBLANG_CHINESE_SIMPLIFIED);

std::wstring widen(const char *s) {
    if (!s || !*s) return {};
    int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, nullptr, 0);
    std::wstring w(n, 0);
    MultiByteToWideChar(CP_UTF8, 0, s, -1, &w[0], n);
    w.resize(n - 1);
    return w;
}
std::string narrow(const std::wstring &w) {
    if (w.empty()) return {};
    int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), nullptr, 0, nullptr, nullptr);
    std::string s(n, 0);
    WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), &s[0], n, nullptr, nullptr);
    return s;
}
std::wstring take(char *s) {
    std::wstring w = widen(s);
    pv_string_free(s);
    return w;
}

class Factory : public IClassFactory {
public:
    STDMETHODIMP QueryInterface(REFIID iid, void **out) override {
        if (!out) return E_POINTER;
        if (IsEqualIID(iid, IID_IUnknown) || IsEqualIID(iid, IID_IClassFactory)) {
            *out = static_cast<IClassFactory *>(this);
            AddRef();
            return S_OK;
        }
        *out = nullptr;
        return E_NOINTERFACE;
    }
    // Đối tượng tĩnh, chỉ giữ DLL khỏi bị gỡ.
    STDMETHODIMP_(ULONG) AddRef() override { return InterlockedIncrement(&g_refs) + 1; }
    STDMETHODIMP_(ULONG) Release() override { return InterlockedDecrement(&g_refs) + 1; }
    STDMETHODIMP CreateInstance(IUnknown *outer, REFIID iid, void **out) override {
        if (!out) return E_POINTER;
        *out = nullptr;
        return outer ? CLASS_E_NOAGGREGATION : create_service(iid, out);
    }
    STDMETHODIMP LockServer(BOOL lock) override {
        lock ? InterlockedIncrement(&g_refs) : InterlockedDecrement(&g_refs);
        return S_OK;
    }
};

static std::wstring clsid_key() {
    wchar_t id[64];
    StringFromGUID2(CLSID_PinViet, id, 64);
    return std::wstring(L"CLSID\\") + id;
}

static HRESULT set_value(HKEY root, const std::wstring &key, const wchar_t *name, const wchar_t *value) {
    DWORD bytes = (DWORD)((wcslen(value) + 1) * sizeof(wchar_t));
    return HRESULT_FROM_WIN32(RegSetKeyValueW(root, key.c_str(), name, REG_SZ, value, bytes));
}

HRESULT register_server() {
    wchar_t path[MAX_PATH];
    DWORD n = GetModuleFileNameW(g_module, path, MAX_PATH);
    if (!n || n >= MAX_PATH) return E_FAIL;
    std::wstring key = clsid_key(), server = key + L"\\InprocServer32";
    HRESULT hr = set_value(HKEY_CLASSES_ROOT, key, nullptr, L"PinViet");
    if (SUCCEEDED(hr)) hr = set_value(HKEY_CLASSES_ROOT, server, nullptr, path);
    if (SUCCEEDED(hr)) hr = set_value(HKEY_CLASSES_ROOT, server, L"ThreadingModel", L"Apartment");
    if (FAILED(hr)) return hr;

    ITfInputProcessorProfileMgr *profiles = nullptr;
    hr = CoCreateInstance(CLSID_TF_InputProcessorProfiles, nullptr, CLSCTX_INPROC_SERVER,
                          IID_ITfInputProcessorProfileMgr, (void **)&profiles);
    if (FAILED(hr)) return hr;
    const wchar_t *name = L"PinViet 拼音";
    hr = profiles->RegisterProfile(CLSID_PinViet, LANG_ZH_CN, GUID_PinVietProfile, name, (ULONG)wcslen(name),
                                   path, (ULONG)wcslen(path), 0 /* icon đầu tiên trong DLL */, nullptr, 0, TRUE, 0);
    profiles->Release();
    if (FAILED(hr)) return hr;

    ITfCategoryMgr *categories = nullptr;
    hr = CoCreateInstance(CLSID_TF_CategoryMgr, nullptr, CLSCTX_INPROC_SERVER, IID_ITfCategoryMgr, (void **)&categories);
    if (FAILED(hr)) return hr;
    for (const GUID &g : {CAT_KEYBOARD, CAT_IMMERSIVE, CAT_SYSTRAY}) {
        HRESULT one = categories->RegisterCategory(CLSID_PinViet, g, CLSID_PinViet);
        if (FAILED(one)) hr = one;
    }
    categories->Release();
    return hr;
}

void unregister_server() {
    ITfCategoryMgr *categories = nullptr;
    if (SUCCEEDED(CoCreateInstance(CLSID_TF_CategoryMgr, nullptr, CLSCTX_INPROC_SERVER, IID_ITfCategoryMgr, (void **)&categories))) {
        for (const GUID &g : {CAT_KEYBOARD, CAT_IMMERSIVE, CAT_SYSTRAY})
            categories->UnregisterCategory(CLSID_PinViet, g, CLSID_PinViet);
        categories->Release();
    }
    ITfInputProcessorProfileMgr *profiles = nullptr;
    if (SUCCEEDED(CoCreateInstance(CLSID_TF_InputProcessorProfiles, nullptr, CLSCTX_INPROC_SERVER,
                                   IID_ITfInputProcessorProfileMgr, (void **)&profiles))) {
        profiles->UnregisterProfile(CLSID_PinViet, LANG_ZH_CN, GUID_PinVietProfile, 0);
        profiles->Release();
    }
    RegDeleteTreeW(HKEY_CLASSES_ROOT, clsid_key().c_str());
}

extern "C" BOOL WINAPI DllMain(HINSTANCE h, DWORD why, LPVOID) {
    if (why == DLL_PROCESS_ATTACH) {
        g_module = h;
        DisableThreadLibraryCalls(h);
    }
    return TRUE;
}
STDAPI DllCanUnloadNow() { return g_refs == 0 ? S_OK : S_FALSE; }
STDAPI DllGetClassObject(REFCLSID clsid, REFIID iid, void **out) {
    static Factory factory;
    if (!out) return E_POINTER;
    *out = nullptr;
    return IsEqualCLSID(clsid, CLSID_PinViet) ? factory.QueryInterface(iid, out) : CLASS_E_CLASSNOTAVAILABLE;
}
STDAPI DllRegisterServer() {
    HRESULT hr = register_server();
    if (FAILED(hr)) unregister_server();
    return hr;
}
STDAPI DllUnregisterServer() {
    unregister_server();
    return S_OK;
}
