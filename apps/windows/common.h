#pragma once
#ifndef UNICODE
#define UNICODE
#endif
#include <windows.h>
#include <msctf.h>
#include <string>
#include <vector>
#include "pinviet.h"

extern HINSTANCE g_module;
extern LONG g_refs;
// {6B1C3C0E-7C1B-4E0B-9A55-2D9C5D0B7A11}
extern const CLSID CLSID_PinViet;
// {A3F0B6A4-52C8-4B7E-8E3B-90C2B5D9E4F2}
extern const GUID GUID_PinVietProfile;

// MinGW chưa khai báo giao diện này; Windows SDK thì có sẵn.
#ifndef __ITfTextInputProcessorEx_INTERFACE_DEFINED__
struct ITfTextInputProcessorEx : public ITfTextInputProcessor {
    virtual HRESULT STDMETHODCALLTYPE ActivateEx(ITfThreadMgr *mgr, TfClientId id, DWORD flags) = 0;
};
extern const IID IID_ITfTextInputProcessorEx;
#endif

std::wstring widen(const char *utf8);
std::string narrow(const std::wstring &s);
/// Đổi và giải phóng một chuỗi do lõi Rust trả về.
std::wstring take(char *s);

HRESULT register_server();
void unregister_server();
HRESULT create_service(REFIID iid, void **out);
