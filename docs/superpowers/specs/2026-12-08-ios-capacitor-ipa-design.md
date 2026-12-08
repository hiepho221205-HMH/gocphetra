# Thiết kế đóng gói GÓC Coffee POS thành iOS `.ipa` (Capacitor + Unsigned `.ipa` cho ESign)

**Ngày:** 2026-12-08  
**Trạng thái:** Chờ duyệt

---

## 1. Mục tiêu & Bối cảnh

Chuyển đổi **GÓC Coffee POS** từ PWA Web App thành ứng dụng iOS hoàn chỉnh đóng gói dưới dạng **`GOC-POS-unsigned.ipa`** (build tự động qua GitHub Actions `macos-latest` trên repo GitHub Private, sau đó người dùng tải về iPhone và ký bằng chứng chỉ `.p12` qua **ESign**).

### Yêu cầu cốt lõi
- **Giữ nguyên 100% nghiệp vụ POS**: Order, bàn, KDS pha chế, báo cáo, phân quyền RBAC, lưu offline Dexie (IndexedDB) + outbox, và đồng bộ Realtime/HTTPS với Supabase.
- **In bill & phiếu pha chế Bluetooth BLE bình thường trên iPhone**: Tái sử dụng toàn bộ bộ tạo ESC/POS 57mm/80mm & đồ họa canvas hiện có, thay lớp kết nối `navigator.bluetooth` bằng **Capacitor BLE native** (`@capacitor-community/bluetooth-le`).
- **Tải/chia sẻ ảnh hóa đơn mượt trên iOS**: Hỗ trợ iOS Share Sheet (`@capacitor/share` + `@capacitor/filesystem`) cho hóa đơn online (`onlineBillCanvasRenderer.js`). Không cần AirPrint (`window.print()`).
- **Phản hồi rung thật trên iPhone**: Nối `triggerHaptic()` sang `@capacitor/haptics`.
- **Chỉ giữ bản iOS, dọn dẹp phần dư thừa**: Loại bỏ cấu hình PWA/GitHub Pages và các tài liệu/script/asset audit thừa để repo gọn nhẹ và CI build nhanh.

### Ngoài phạm vi (Non-goals)
- Không phát hành lên App Store công khai (không xử lý App Store Review).
- Không hỗ trợ máy in Bluetooth Classic (SPP/MFi) hoặc AirPrint.
- Không giữ bản deploy Web/GitHub Pages song song.

---

## 2. Phương án kiến trúc đã chọn

- **Phương án A (Đã chọn): Capacitor iOS + Native BLE Adapter + GitHub Actions `macos-latest` xuất Unsigned `.ipa`**
  - *Ưu điểm:* Giữ nguyên toàn bộ React 18 + Tailwind + Dexie + Supabase; in nhiệt BLE hoạt động thật trên iOS `WKWebView`; quy trình build từ Windows hoàn toàn tự động qua GitHub Actions mà không cần lưu `.p12` lên GitHub Secrets.
  - *Đánh đổi:* Cần duy trì thêm thư mục `ios/` và adapter BLE native; phụ thuộc vào máy in hỗ trợ BLE (GATT).
- **Các phương án khác đã loại:**
  - *Bọc WebView thuần (không BLE native):* Mất in nhiệt Bluetooth trên iOS.
  - *Viết lại Swift/SwiftUI:* Chi phí quá lớn, không cần thiết khi web app hiện tại đã hoàn chỉnh.

---

## 3. Thiết kế chi tiết

### 3.1. Capacitor & Cấu hình iOS (`ios/`)
- Cài đặt dependencies:
  - `@capacitor/core`, `@capacitor/cli`, `@capacitor/ios`
  - `@capacitor-community/bluetooth-le`
  - `@capacitor/haptics`, `@capacitor/share`, `@capacitor/filesystem`
- Cấu hình `capacitor.config.json` (hoặc `.ts`):
  - `appId`: `vn.gocpos.app`
  - `appName`: `GÓC POS`
  - `webDir`: `dist`
  - `ios.contentInset`: `'automatic'` (kết hợp `viewport-fit=cover` và CSS `env(safe-area-inset-*)` trong `index.html` / `src/index.css` cho tai thỏ / Dynamic Island).
- Sinh project `ios/` (`npx cap add ios`) và cấu hình:
  - `ios/App/App/Info.plist`:
    - `NSBluetoothAlwaysUsageDescription`: `"GÓC POS cần quyền Bluetooth để kết nối và in hóa đơn, phiếu pha chế qua máy in nhiệt."`
    - `NSBluetoothPeripheralUsageDescription`: (tương thích iOS cũ).
  - `AppIcon` (tạo từ `public/icon-512.png`) và `LaunchScreen` (nền `#214E34`).

### 3.2. Tầng in nhiệt Bluetooth BLE (`src/utils/bluetoothPrinter.js`)
- Giữ nguyên toàn bộ phần tạo ESC/POS bytes, graphic canvas (`thermalCanvasRenderer.js`), hàng đợi in (`printQueue`), `autoRelease`, và `mockBluetoothAdapter` (để không làm hỏng unit test).
- Bổ sung nhánh **Capacitor Native BLE** (nhận diện qua `Capacitor.isNativePlatform()`):
  1. `isBluetoothSupported()`: trả về `true` trên native iOS (khi có `BleClient`).
  2. `connectBluetoothPrinter()`: gọi `BleClient.initialize()`, `BleClient.requestDevice({ optionalServices: [...] })` với đúng 5 Service UUIDs hiện có (`000018f0-...`, `e7810a0a-...`, `49535343-...`, `0000af30-...`, `0000ff00-...`), rồi `BleClient.connect(deviceId)` và `BleClient.getServices(deviceId)` để tìm characteristic có thuộc tính `write` hoặc `writeWithoutResponse`.
  3. Lưu `deviceId` vào `localStorage` để hỗ trợ silent reconnect (`reconnectSavedPrinter()`).
  4. Gửi dữ liệu theo chunk (`BleClient.write` / `BleClient.writeWithoutResponse` với `DataView`) và hỗ trợ `BleClient.disconnect(deviceId)` cho `autoRelease`.

### 3.3. Haptics & Chia sẻ ảnh hóa đơn
- **`src/utils/haptics.js`**: Nếu `Capacitor.isNativePlatform()`, map `light`/`medium`/`heavy` sang `Haptics.impact(...)` và `success`/`warning`/`error` sang `Haptics.notification(...)`; giữ `navigator.vibrate` làm fallback.
- **`src/utils/onlineBillCanvasRenderer.js`**: Trong `downloadOnlineBillImage()`, nếu chạy trên native iOS, ghi ảnh PNG vào `Directory.Cache` qua `Filesystem.writeFile()` rồi mở iOS Share Sheet bằng `Share.share({ files: [uri] })`; giữ `<a download>` cho môi trường non-native.

### 3.4. Supabase Sync trên iOS
- [src/lib/supabase.js](file:///d:/IOS%20POS/src/lib/supabase.js) giữ nguyên: kết nối HTTPS + WebSocket Realtime, `persistSession: true`, Dexie IndexedDB offline outbox, và cơ chế visibility re-sync khi mở lại app từ nền.

### 3.5. Dọn dẹp phần dư thừa (iOS-only)
- **Cấu hình Vite (`vite.config.js` & `package.json`)**: Gỡ `vite-plugin-pwa` (Service Worker), bỏ `optimizeCssDeliveryPlugin` nếu không cần hoặc giữ gọn, giữ `base: './'`.
- **`index.html`**: Gỡ thẻ `<link rel="manifest" ...>`, thêm `viewport-fit=cover` nếu chưa có; giữ font/CSS local/preload hợp lý.
- **Xóa các file/thư mục dư thừa không dùng cho iOS**:
  - PWA & Web-only: `public/manifest.webmanifest`, `public/404.html`, `public/robots.txt`, `public/llms.txt`
  - Ảnh báo cáo & PNG trùng với WebP: `public/screenshots/`, `public/new_receipt_preview.png`, các file `public/images/**/*.png` (giữ `.webp` và giữ `public/icon-*.png`, `public/default-logo.png`, `public/images/goc-logo.png`)
  - Tài liệu & script audit nội bộ: các file `*_REPORT.md`, `*_AUDIT*.md`, `*_CHANGELOG.md`, `ORIGINAL_REQUEST.md`, `TEST_INFRA.md`, `TEST_READY.md`, `SYSTEM_AND_PROCESS_OPTIMIZATION_PROPOSAL.md`, `PREPARATION_TICKET_IMPLEMENTATION.md`, `RECEIPT_ENGINE_DESIGN.md`, `STORE_CONFIGURATION_IMPLEMENTATION.md`, `THERMAL_LOGO_PROCESSING.md` (giữ `README.md` và `GEMINI.md`), thư mục `scripts/`, `backups/`, và `.github/workflows/deploy.yml`.
  - **Giữ lại `tests/`** và `npm test` để đảm bảo kiểm thử logic POS/RBAC/BLE mock luôn pass sau khi sửa.

### 3.6. GitHub Actions CI xuất Unsigned `.ipa` (`.github/workflows/ios-ipa.yml`)
- Trigger: `workflow_dispatch` (thủ công) + `push` trên `main` (hoặc tag `v*`).
- Runner: `macos-latest`.
- Các bước chính:
  1. `actions/checkout@v4` & `actions/setup-node@v4` (Node 20).
  2. `npm ci` → `npm test` → `npm run build`.
  3. `npx cap sync ios`.
  4. `xcodebuild -workspace ios/App/App.xcworkspace -scheme App -configuration Release -sdk iphoneos -archivePath $RUNNER_TEMP/App.xcarchive archive CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO`.
  5. Đóng gói `$RUNNER_TEMP/App.xcarchive/Products/Applications/App.app` vào thư mục `Payload/`, nén thành `GOC-POS-unsigned.ipa`.
  6. `actions/upload-artifact@v4` upload `GOC-POS-unsigned.ipa` để bạn tải về iPhone và ký bằng **ESign** với `.p12`.

---

## 4. Kiểm thử & Nghiệm thu
1. `npm test` pass 100% trên Windows (logic POS, mock Bluetooth, RBAC, v.v.).
2. `npm run build` thành công, không còn Service Worker / `sw.js` trong `dist/`.
3. Workflow `.github/workflows/ios-ipa.yml` chạy xanh trên `macos-latest` và xuất ra artifact `GOC-POS-unsigned.ipa`.
4. Cài đặt trên iPhone qua ESign: mở app, đăng nhập Supabase, đồng bộ đơn/bàn, in thử bill & phiếu pha chế qua máy in nhiệt BLE, lưu/chia sẻ ảnh hóa đơn.
