// C ABI của PinViet. Giải thích từng hàm: crates/ffi/src/lib.rs
#ifndef PINVIET_H
#define PINVIET_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct PvEngine PvEngine;

PvEngine *pv_new(const char *dict, const char *extra); // NULL: dùng bộ từ có sẵn
PvEngine *pv_open(const char *path, const char *extra); // tệp từ điển, dạng chữ hoặc đã `pack`; NULL nếu lỗi
void pv_free(PvEngine *);
void pv_string_free(char *);

bool pv_input(PvEngine *, uint32_t ch);
bool pv_backspace(PvEngine *);
void pv_clear(PvEngine *);
bool pv_is_composing(const PvEngine *);
void pv_set_context(PvEngine *, const char *text_before_cursor);

char *pv_state(PvEngine *, size_t limit);
char *pv_starters(PvEngine *, size_t limit);
size_t pv_update(PvEngine *, size_t limit);
char *pv_preedit(const PvEngine *);
char *pv_candidate(const PvEngine *, size_t index, uint32_t field);
char *pv_tip_text(const PvEngine *, size_t index);

char *pv_lookup(PvEngine *, const char *vietnamese, size_t limit);
char *pv_from_vietnamese(const PvEngine *, const char *line, size_t limit); // {used, candidates}
char *pv_annotate(PvEngine *, const char *chinese, const char *variant, const char *query, size_t limit);
char *pv_restyle(const char *text, size_t style);
bool pv_keeps_meaning(const char *source, const char *rewrite);
char *pv_draft(const PvEngine *, const char *vietnamese);
void pv_learn(PvEngine *, const char *text);
char *pv_check(const PvEngine *, const char *text);
char *pv_changes(const PvEngine *, const char *old_text, const char *new_text);
char *pv_tips(const PvEngine *, size_t index, size_t limit);
char *pv_select(PvEngine *, size_t index); // NULL: còn phần chưa chọn
char *pv_commit_raw(PvEngine *);

void pv_set_extend(PvEngine *, bool on); // xen thêm từ đoán tiếp vào danh sách
char *pv_live(const PvEngine *, size_t index); // chữ Hán hiện thẳng tại con trỏ
char *pv_commit_live(PvEngine *, size_t index);

void pv_set_options(PvEngine *, bool traditional, bool fuzzy);
char *pv_review(const PvEngine *, size_t limit);
char *pv_export_learned(const PvEngine *);
void pv_import_learned(PvEngine *, const char *);
void pv_open_memory(PvEngine *, const char *folder);
void pv_set_private(PvEngine *, bool);
void pv_forget(PvEngine *);

typedef struct PvTelex PvTelex; // gõ tiếng Việt, độc lập với PvEngine
PvTelex *pv_telex_new(void);
void pv_telex_free(PvTelex *);
bool pv_telex_input(PvTelex *, uint32_t ch); // false: không phải chữ cái
bool pv_telex_backspace(PvTelex *);
void pv_telex_clear(PvTelex *);
char *pv_telex_text(const PvTelex *);
char *pv_telex_raw(const PvTelex *);
char *pv_telex_commit(PvTelex *);

// Nghe giọng nói, cần dựng với `--features speech`. Mở lúc bấm micro, nói xong thì free ngay
// để trả bộ nhớ. Trọng số được đọc thẳng từ tệp, nên giữ nguyên tệp trong lúc nghe.
// Đường dẫn nhận cả dạng "tệp|vị trí|độ dài" cho tệp nằm không nén trong APK. Mỗi PvEar chỉ dùng trên một luồng tại một thời điểm.
typedef struct PvEar PvEar;
PvEar *pv_ear_open(const char *model, const char *vad, const char *lang); // NULL: thiếu tệp hoặc tệp hỏng
bool pv_ear_push(PvEar *, const float *pcm, size_t n); // 16 kHz, một kênh; true: chữ vừa đổi
char *pv_ear_text(const PvEar *);
char *pv_ear_finish(PvEar *); // chốt cả câu
void pv_ear_free(PvEar *);

#ifdef __cplusplus
}
#endif

#endif
