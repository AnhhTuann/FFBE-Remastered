# Yêu cầu chủ sở hữu — FFBE Remastered V2

**Mốc:** V2.00 — Project Reboot and Git Workflow  
**Ngôn ngữ:** Tiếng Việt (thuật ngữ kỹ thuật bằng tiếng Anh)

---

## 1. Mục đích

Tài liệu này tách biệt **yêu cầu chủ sở hữu đã xác nhận** (không được thay đổi mà không có sự xem xét của chủ sở hữu) và **quyết định kỹ thuật được đề xuất** (cần xem xét chủ sở hữu trong tương lai).

---

## 2. Hệ thống sự kiện (Event System)

### 2.1 Yêu cầu chủ sở hữu (đã xác nhận)

Dưới đây là các yêu cầu Event System phải được bảo toàn trong V2:

| ID | Yêu cầu | Ghi chú |
|----|---------|---------|
| EV01 | Lịch sử sự kiện với ngày bắt đầu/kết thúc gốc, vùng, lần tái diễn, phiên bản | Phân biệt bản tái diễn và bản gốc |
| EV02 | Đơn vị hợp tác, hình thể, kỹ năng, trang bị, Vision Card, banner | Tách biệt trạng thái quyền cho mỗi va chéo |
| EV03 | Sự kiện thám hiểm (Raid), triệu hồi thám hiểm, phần thưởng và trao đổi | Tiến độ thám hiểm ngoại tuyến và toàn vẹn phần thưởng |
| EV04 | King Mog / nông사와event currency | Rơi hợp lệ, kho trao đổi, không nhận hai lần |
| EV05 | Sự kiện câu chuyện, trận sóng, sự kiện thử thách, nhiệm vụ | Luồng sự kiện có thể chơi lại khi đã khôi phục |
| EV06 | Sự kiện theo mùa: Halloween, mùa đông/Noël, Tết Nguyên Đán và các lễ hội khác | By per-region evidence, exclusivity và phần thưởng |
| EV07 | Lễ anni, chiến dịch đăng nhập, nhiệm vụ đặc biệt, triệu hồi giới hạn | Metadata lịch sử và thích ứng ngoại tuyến |
| EV08 | Event Center với mở khóa và chơi lại thủ công | Duyệt/tìm kiếm theo vùng, ngày, loại, chuỗi; không phụ thuộc server trực tuyến |
| EV09 | Kiểm tra đầy đủ sự kiện hợp tác | Kiểm kê mọi sự kiện hợp tác có bằng chứng, không chỉ ví dụ phổ biến |
| EV10 | Nhân vật và sự kiện gốc/tùy chỉnh trong tương lai | Namespace CUSTOM riêng biệt; gói nhập khẩu được xác thực |

**Danh mục sự kiện phải hỗ trợ:**
- Sự kiện câu chuyện (Story Events)
- Sự kiện thám hiểm (Raid Events)
- Sự kiện King Mog (King Mog Events)
- Sự kiện nông (Farming Events)
- Sự kiện thử thách (Challenge Events)
- Sự kiện khám phá (Exploration Events)
- Sự kiện hợp tác (Collaboration Events)
- Sự kiện theo mùa (Seasonal Events)
- Sự kiện lễ anni (Anniversary Events)
- Chiến dịch đăng nhập (Login Campaigns)

**Yếu tố sự kiện phải hỗ trợ:**
- Tiền tệ sự kiện (Event Currency)
- Cửa hàng trao đổi sự kiện (Event Exchange Shops)
- Nhiệm vụ sự kiện (Event Missions)
- Boss sự kiện (Event Bosses)
- Lưu trữ sự kiện (Event Archive)
- Chơi lại sự kiện lịch sử (Historical event replay)
- Sự kiện tùy chỉnh và hợp tác (Custom events and collaborations)

### 2.2 Quyết định kỹ thuật được đề xuất (chưa xác nhận)

- Sử dụng gói sự kiện `game/data/events/events.json` với định dạng composite ID `event:REGION:native_id@form`.
- Tái dùng `EventRepository`, `EventSchedule`, `EventStateService` từ V1 (nếu có thể thích ứng).
- Tất cả nội dung sự kiện trong V2 phải là `SYNTHETIC_FIXTURE` hoặc `REMASTERED_DESIGN` cho đến khi cổng quyền chuyển trạng thái.
- Không thay đổi yêu cầu Event của chủ sở hữu bằng các quyết định thiết kế của Exvius Offline.

---

## 3. Hệ thống triệu hồi (Gacha System)

### 3.1 Yêu cầu chủ sở hữu (đã xác nhận)

Dưới đây là các yêu cầu Gacha System phải được bảo toàn trong V2:

| ID | Yêu cầu | Ghi chú |
|----|---------|---------|
| SM01 | Chuẩn, vé, EX, điểm bạn bè và các nhóm triệu hồi khác | Phiên bản nhóm, đơn vị thỏa mãn và tỷ lệ đã ghi lại |
| SM02 | Giới hạn, bước lên, đảm bảo/chi Historical banner rules | Tỷ lệ, bước và đảm bảo rõ ràng; tỷ lệ chưa xác thực được gắn cờ |
| SM03 | Lapis, gil, vé, năng lượng và tài nguyên theo chế độ | Không số dư âm, đã ghi lại lời gọi/chi tiêu ngoại tuyến |
| SM04 | Xử lý trùng lặp, trao đổi đơn vị, cửa hàng đồng xu/token | Giao dịch đúng và trao đổi idempotent |

**Nhóm triệu hồi phải hỗ trợ:**
- Triệu hồi chuẩn (Standard Summon)
- Triệu hồi hiếm (Rare Summon)
- Triệu hồi vé (Ticket Summon)
- Triệu hồi EX (EX Summon)
- Triệu hồi điểm bạn bè (Friend Point Summon)
- Triệu hồi giới hạn (Limited Summon)
- Banner nổi bật (Featured Banners)
- Bước lên (Step-up Summon)
- Đảm bảo (Guaranteed Summon)
- Hệ thống hại (Pity System)
- Banner lịch sử (Historical Banners)
- Banner hợp tác (Collaboration Banners)
- Lịch sử triệu hồi (Summon History)

**Xử lý sau triệu hồi phải hỗ trợ:**
- Xử lý trùng lặp (Duplicate Handling)
- Trao đổi đơn vị (Unit Exchange)
- Trao đổi đồng xu và token (Coin and Token Exchange)
- T kinh tế Lapis ngoại tuyến (Offline Lapis economy)

### 3.2 Quyết định kỹ thuật được đề xuất (chưa xác nhận)

- Tái dùng `summon_system.gd` từ V1 (nếu có thể thích ứng).
- Tất cả tỷ lệ triệu hồi phải được gắn nhãn `UNVERIFIED` trừ khi có bằng chứng độc lập.
- Không có thanh toán thực hoặc mua hàng bằng tiền thật.
- T kinh tế Lapis ngoại tuyến không phụ thuộc đồng hồ server.

---

## 4. SM01–SM04 và EV01–EV10 (tham chiếu FEATURE_MASTER_LIST)

Các ID sau từ `FEATURE_MASTER_LIST.md` là yêu cầu chủ sở hữu và phải được bảo toàn:

- **SM01:** Standard, ticket, EX, friend point and other summon pools
- **SM02:** Limited, step-up, guaranteed/pity and historical banner rules
- **SM03:** Lapis, gil, tickets, energy and mode-specific resources
- **SM04:** Duplicate handling, unit exchange, coin/token shops
- **EV01–EV10:** Xem phần 2.1 ở trên.

---

## 5. Các yêu cầu không phải là mục tiêu V2.00

- Khôi phục đầy đủ nội dung gốc FFBE (chờ quyền phân phối).
- Nhập khối lớn dữ liệu gốc vào runtime.
- Thay đổi yêu cầu Event hoặc Gacha của chủ sở hữu bằng thiết kế Exvius Offline.

---

## Yêu cầu chủ sở hữu — PC Landscape (V2.08, bắt buộc vĩnh viễn)

FFBE Remastered là game desktop native cho **Windows và Linux**. Đây KHÔNG phải game mobile portrait. Elvlin/exvius-offline chỉ là tài liệu tham khảo nội dung/cơ chế, không phải tham chiếu layout UI.

| ID | Yêu cầu |
|----|---------|
| UI-PL01 | Giao diện PC-first, landscape, tỉ lệ 16:9 chính |
| UI-PL02 | Độ phân giải tham chiếu 1920×1080; tối thiểu hỗ trợ 1280×720 |
| UI-PL03 | Layout desktop ngang responsive; không panel rỗng quá lớn, không clip text, không lộ technical ID trong UI thường |
| UI-PL04 | Hỗ trợ keyboard + mouse; controller-ready navigation |
| UI-PL05 | Hỗ trợ windowed và fullscreen |
| UI-PL06 | Render sprite pixel-perfect nearest-neighbor |
| UI-PL07 | Không UI mobile bị kéo giãn; không cấu trúc màn hình portrait-only |

Áp dụng cho mọi màn hình game trong các milestone tương lai, kể cả Asset Viewer.

---

## Yêu cầu chủ sở hữu — CRIMSON ECLIPSE visual identity (V2.09, chính thức)

Chủ sở hữu đã chọn **palette option 2: CRIMSON ECLIPSE** — định danh hình ảnh chính thức của FFBE Remastered.

| Token | Giá trị |
|-------|---------|
| Main background | `#160F13` |
| Panel background | `#291A21` |
| Primary burgundy | `#572735` |
| Copper accent | `#CD8E6C` |
| Primary text | `#F4E5DF` |

Design direction: Premium Dark Fantasy JRPG — charcoal/burgundy surfaces, copper metallic accents, warm ivory typography; ~70% dark neutrals / 20% burgundy / 10% copper; ornamental fantasy motifs, crystal-inspired decorations, elegant borders, restrained gradients, smooth menu animations.

Ràng buộc: KHÔNG dùng xanh dương/navy làm theme chính; KHÔNG sao chép UI mobile FFBE gốc; giữ nguyên màu sprite khi được phép (UI không được tô lại artwork); dùng semantic colors (success/warning/error/element) phù hợp.
