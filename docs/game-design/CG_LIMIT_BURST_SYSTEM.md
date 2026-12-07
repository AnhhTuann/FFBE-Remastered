# CG Limit Burst System — Yêu cầu khôi phục cinematic

**Mốc đề xuất:** V2.13 — Battle Effects, Limit Burst & CG Cinematic System
**Trạng thái:** TÀI LIỆU YÊU CẦU — chưa triển khai runtime
**Ngày:** 2026-12-07 (V2.11.1d §11)

---

## 1. Bối cảnh

Một số nhân vật FFBE gốc sử dụng **phim CGI dựng sẵn (pre-rendered movie)** khi kích hoạt Limit Burst, thay vì chỉ phát animation sprite. Pipeline tái cấu trúc sprite hiện tại (CGG/CGS → ffbe-strip) **không** khôi phục được các cinematic này — chúng là tài sản trình bày riêng (presentation asset), không phải nguồn cơ chế chiến đấu.

Tài liệu này định nghĩa yêu cầu hệ thống cho milestone tương lai. **Không** implement runtime trong V2.11.1d.

## 2. Phạm vi

### 2.1 Hai loại Limit Burst presentation

| Loại | Mô tả | Nguồn |
|---|---|---|
| **CG Limit Burst (cinematic)** | Phim USM full-screen có voice/audio đồng bộ, thường chia `full`/`zenhan`/`kouhan` | CPK `LBMovie*` (xem §6 inventory) |
| **Sprite Limit Burst** | Animation sprite thường (`limit_atk`, `limit_move`...) trong combat | CGG/CGS hiện có — đã reconstruct |

### 2.2 Mapping cần có

- **Character-specific**: unit nào dùng CG LB, unit nào dùng sprite LB.
- **Form-specific**: cùng một nhân vật có thể khác nhau theo form (vd Rain base vs Rain form mới — LBMovie id gắn với unit id cụ thể).
- **Regional**: khác biệt GL/JP (nội dung, độ dài, voice) — cần bằng chứng nguồn; hiện chỉ có `common_lang` packs.
- **Variant `b`**: một số CPK có hậu tố `b` (voice thêm — `*_add_voice`) → cần mapping phần voice phụ.

## 3. Yêu cầu runtime (đề xuất)

1. **Playback full-screen**: video USM (CRI Middleware) phát full-screen trong battle, letterbox/pillarbox theo aspect gốc.
2. **Skip cinematic**: nút skip hiển thị rõ; bỏ qua phần còn lại của phim.
3. **Settings**: tùy chọn "Disable CG cinematics" — khi bật, nhảy thẳng tới sprite fallback.
4. **Input**: keyboard (Space/Enter/Esc) + controller (A/B) hỗ trợ skip; điều hướng Settings bằng controller.
5. **Audio sync**: voice WAV/ACB trong CPK phải đồng bộ với video; volume/mute theo audio settings.
6. **Offline**: phát hoàn toàn offline, không network.
7. **Windows + Linux**: codec USM/CRI phải hoạt động trên cả hai; nếu decoder native không khả thi → transcode offline sang định dạng mở (WebM/VP9 hoặc OGV) **tại thời điểm build asset**, ghi rõ trong provenance.
8. **Exactly-once battle semantics**: damage, effect, gauge consumption, turn flow áp dụng **đúng một lần** bất kể cinematic phát hết, bị skip, hay bị tắt — cinematic chỉ là presentation layer; battle state machine không phụ thuộc tiến trình video.
9. **Fallback an toàn**: cinematic thiếu/hỏng/không decode được → tự động phát sprite `limit_atk` và log diagnostic; không crash battle.
10. **Asset Viewer preview**: viewer cần tab/preview cinematic (thumbnail + play/skip) để owner kiểm tra mapping — dữ liệu local-only như sprite cache.

## 4. Ràng buộc kiến trúc

- Cinematic là **presentation asset riêng**, tách khỏi `ffbe-strip` sprite cache và khỏi battle simulation input (giữ nguyên nguyên tắc V2.11: animation data không phải sim input).
- Manifest/viewer: cinematic entries phải có status riêng (`cinematic_available`, `cinematic_missing`, `cinematic_unsupported`), không trộn vào `anims` sprite.
- Rights: USM/WAV/CPK là nội dung gốc giới hạn — giữ local, không commit, không backup remote; mọi bản transcode cũng là derivative giới hạn.
- Không suy diễn mapping cinematic↔unit nếu không có bằng chứng (tên file `LBMovie<unitid>` là bằng chứng mạnh nhưng cần verify thêm qua metadata skill/LB trong data gốc).

## 5. Quyết định thiết kế còn mở (chờ owner)

- Có transcode USM→WebM khi build không, hay decode USM native (CRI middleware license)?
- CG LB có được skip hoàn toàn không tốn turn-time penalty như bản gốc?
- Chính sách khi cinematic chỉ có ở một region (GL-only/JP-only).
- Voice phụ (`*_add_voice` variant b) phát khi nào — luôn kèm, hay tùy option.

## 6. Inventory nguồn hiện có (V2.11.1d §12 — bằng chứng ban đầu)

Quét `content-local/extracted/elvlin/` (provider Elvlin, các pack `data-006/007/008`, `trust-reward-ids-r39`...):

- **118 file `*LBMovie*.cpk`** trong `native/common_lang/sd/unit/` — mỗi file ~0.5–74 MB.
- **112 unit id duy nhất** trong tên file; **111/112 khớp** `master_id` trong manifest hiện tại (10,692 subjects); 1 id chưa khớp (`100000225`).
- **Strings-level verification trên mẫu + quét toàn bộ**: cả 118 CPK đều chứa tham chiếu `.usm` và `.wav`.
  - Ví dụ `Ver1_LBMovie100041207_common.cpk` (Rain form): `rain_full.usm`, `rain_kouhan.usm`, `rain_zenhan.usm`, `Lapis_SLB_Rain_NewForm_v02.wav`, TGA master.
  - `Ver1_LBMovie100023005_common.cpk` (Lasswell): `SLB_LBQ.usm` + `Lapis_SLB_Lasswell.wav`.
- **7 file `.usm` rời** (CRI USM, magic `CRID`) trong `sd/unit/` — story/event movies (`Ver0_6th_story*`, `Ver0_OD_ODA_lapis4`), KHÔNG phải LB.
- **757 `.acb`** (CRI ADX audio) rải trong `sound/bgm|se|voice` — một phần có thể là audio của cinematic; mapping chưa giải.
- `sd/movie/*.cpk` (7 file: `movie1..6`, `LCB3`) — story/pre-tutorial movies, cần phân loại riêng.

### Phân loại bằng chứng

| Nhóm | Số lượng | Bằng chứng |
|---|---|---|
| Confirmed cinematic container | 118 CPK | Tên `LBMovie<unitid>` + chứa `.usm` + `.wav` (strings-verified 118/118) |
| USM video bên trong CPK | chưa giải nén | CPK TOC (`@UTF`/`CRIUSF_DIR_STREAM`) đã thấy filename table; chưa extract |
| Metadata reference | một phần | `sd/skill/`, unit CSV — mapping LB→movie id chưa decode |
| Unavailable/unknown | — | JP-only variants, một số unit không có LBMovie (dùng sprite LB hoặc chưa acquire) |

### Gap còn lại

- CPK/USM/ACB **semantic decode chưa hoàn thành** — mới ở mức filename-table strings.
- Chưa biết 118 CPK phủ bao nhiêu % tổng LB cinematics gốc (GL+JP); có thể thiếu pack theo version/event.
- Chưa verify audio: WAV trong CPK vs ACB bank — cần research ACB cue mapping.
- Không bulk extract trong milestone này; mọi extraction sau phải qua quyền hạn và provenance.
