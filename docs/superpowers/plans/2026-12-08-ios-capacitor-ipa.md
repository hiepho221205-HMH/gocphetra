# GÓC Coffee POS iOS `.ipa` (Capacitor + Native BLE + Unsigned `.ipa`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Đóng gói GÓC Coffee POS thành ứng dụng iOS hoàn chỉnh (`GOC-POS-unsigned.ipa`) dùng Capacitor, hỗ trợ in nhiệt Bluetooth BLE native, rung Haptics, chia sẻ ảnh hóa đơn qua iOS Share Sheet, dọn sạch phần PWA/Web dư thừa, và tự động build trên GitHub Actions `macos-latest` để ký bằng `.p12` qua ESign.

**Architecture:** Giữ nguyên toàn bộ React 18, Tailwind CSS, Dexie IndexedDB và Supabase Realtime/HTTPS. Bọc ứng dụng bằng Capacitor iOS (`vn.gocpos.app`), bổ sung nhánh native trong `bluetoothPrinter.js` (`@capacitor-community/bluetooth-le`), `haptics.js` (`@capacitor/haptics`) và `onlineBillCanvasRenderer.js` (`@capacitor/filesystem` + `@capacitor/share`) khi `Capacitor.isNativePlatform()` là `true`, đồng thời giữ nguyên mock/web fallback để toàn bộ test Node (`npm test`) chạy bình thường trên Windows.

**Tech Stack:** React 18, Vite 6, Capacitor 6 (`@capacitor/core`, `@capacitor/ios`, `@capacitor-community/bluetooth-le`, `@capacitor/haptics`, `@capacitor/share`, `@capacitor/filesystem`), Node.js `node:test`, GitHub Actions (`macos-latest`, Xcode).

**Spec:** [docs/superpowers/specs/2026-12-08-ios-capacitor-ipa-design.md](file:///d:/IOS%20POS/docs/superpowers/specs/2026-12-08-ios-capacitor-ipa-design.md)

## Global Constraints
- `appId`: `vn.gocpos.app`, `appName`: `GÓC POS`, `webDir`: `dist`.
- Không sử dụng `vite-plugin-pwa`, Service Worker, AirPrint (`window.print()` bridge), hoặc GitHub Pages deploy.
- Bắt buộc giữ nguyên `mockBluetoothAdapter` và toàn bộ logic tạo ESC/POS bytes / `printQueue` / `autoRelease` trong `src/utils/bluetoothPrinter.js`.
- Quyền Bluetooth bắt buộc trong `ios/App/App/Info.plist`: `NSBluetoothAlwaysUsageDescription` và `NSBluetoothPeripheralUsageDescription`.
- CI xuất `GOC-POS-unsigned.ipa` với `CODE_SIGNING_ALLOWED=NO` (không lưu `.p12` vào GitHub Secrets).
- Toàn bộ `npm test` (bao gồm các suite kiểm thử mới) và `npm run build` phải pass 100%.

## Review Focus
1. **BLE Write Without Response vs Write With Response:** Nhiều máy in nhiệt BLE giá rẻ chỉ hỗ trợ `writeWithoutResponse` (hoặc ngược lại) trên characteristic; adapter BLE native phải kiểm tra `properties.writeWithoutResponse` / `properties.write` thay vì hardcode một kiểu ghi.
2. **BLE MTU / Chunk Size trên iOS:** CoreBluetooth giới hạn gói ghi (~20–182 bytes tùy thiết bị); phải chia nhỏ `Uint8Array` (chunk 20 bytes an toàn hoặc đọc MTU nếu cần) và ghi tuần tự qua `DataView` để tránh mất byte khi in bill dài/ảnh raster.
3. **Silent Reconnect & `autoRelease` trên iOS:** `localStorage` lưu `deviceId` (UUID CoreBluetooth trên iOS) riêng hoặc cùng key; nếu thiết bị chưa được quét lại sau khi app khởi động lại, `reconnectSavedPrinter()` cần xử lý lỗi gọn và trả `{ success: false, needPairing: true }` thay vì crash.
4. **Chia sẻ ảnh bill trên iPhone (`Share.share`):** Trên iOS, `Filesystem.writeFile` ghi base64 vào `Directory.Cache` không có prefix `data:image/png;base64,`; nếu truyền nhầm data URL có header sẽ làm hỏng file PNG.
5. **Clean `dist/` khi build iOS:** `vite.config.js` vẫn giữ `base: './'` và không còn `sw.js` / `manifest.webmanifest` trong `dist/`, tránh `WKWebView` load nhầm tài nguyên hoặc lỗi 404.

---

### Task 1: Cài đặt Capacitor & Dọn dẹp cấu hình PWA / File dư thừa

**Files:**
- Modify: `package.json`, `vite.config.js`, `index.html`
- Create: `capacitor.config.json`
- Delete: `public/manifest.webmanifest`, `public/404.html`, `public/robots.txt`, `public/llms.txt`, `public/screenshots/`, `public/new_receipt_preview.png`, `public/images/login/*.png`, `public/images/login-success/*.png`, `.github/workflows/deploy.yml`, `scripts/`, `backups/`, và các file báo cáo audit `.md` ở thư mục gốc (giữ `README.md`, `GEMINI.md`, `docs/`).

**Interfaces:**
- Produces: `capacitor.config.json` (`appId: "vn.gocpos.app"`, `appName: "GÓC POS"`, `webDir: "dist"`), `package.json` có `@capacitor/core`, `@capacitor/cli`, `@capacitor/ios`, `@capacitor-community/bluetooth-le`, `@capacitor/haptics`, `@capacitor/share`, `@capacitor/filesystem` và đã gỡ `vite-plugin-pwa`.

- [ ] **Step 1: Cài đặt các gói Capacitor và gỡ `vite-plugin-pwa`**

Run:
```bash
npm uninstall vite-plugin-pwa
npm install @capacitor/core @capacitor/ios @capacitor-community/bluetooth-le @capacitor/haptics @capacitor/share @capacitor/filesystem
npm install -D @capacitor/cli
```
Expected: `package.json` cập nhật dependencies mới, không còn `vite-plugin-pwa`.

- [ ] **Step 2: Tạo `capacitor.config.json`**

Tạo `capacitor.config.json` ở root với `appId: "vn.gocpos.app"`, `appName: "GÓC POS"`, `webDir: "dist"`, `ios: { contentInset: "automatic" }`.

- [ ] **Step 3: Cập nhật `vite.config.js` và `index.html` bỏ PWA**

- Trong `vite.config.js`: xóa import `VitePWA` và plugin `VitePWA({...})`, giữ nguyên `base: './'`, `optimizeCssDeliveryPlugin()`, và `rollupOptions.output.manualChunks`.
- Trong `index.html`: xóa `<link rel="manifest" href="./manifest.webmanifest" />`, giữ nguyên `viewport-fit=cover` và các meta iOS.

- [ ] **Step 4: Xóa các file/thư mục dư thừa**

Xóa:
- `public/manifest.webmanifest`, `public/404.html`, `public/robots.txt`, `public/llms.txt`, `public/new_receipt_preview.png`
- `public/screenshots/`
- `public/images/login/*.png`, `public/images/login-success/*.png` (giữ `.webp` và `public/images/goc-logo.png`, `public/default-logo.png`, `public/icon-*.png`)
- `.github/workflows/deploy.yml`, `scripts/`, `backups/`
- Các file `*_REPORT.md`, `*_AUDIT*.md`, `*_CHANGELOG.md`, `ORIGINAL_REQUEST.md`, `TEST_INFRA.md`, `TEST_READY.md`, `SYSTEM_AND_PROCESS_OPTIMIZATION_PROPOSAL.md`, `PREPARATION_TICKET_IMPLEMENTATION.md`, `RECEIPT_ENGINE_DESIGN.md`, `STORE_CONFIGURATION_IMPLEMENTATION.md`, `THERMAL_LOGO_PROCESSING.md` (giữ `README.md`, `GEMINI.md`, `docs/`).

- [ ] **Step 5: Kiểm tra build & test hiện tại**

Run: `npm run build && npm test`
Expected: `dist/` build thành công (không có `sw.js`), toàn bộ test trong `tests/` pass.

---

### Task 2: Khởi tạo iOS Project (`ios/`) & Cấu hình `Info.plist`, Icon, LaunchScreen

**Files:**
- Create: `ios/` (sinh từ `npx cap add ios`)
- Modify: `ios/App/App/Info.plist`

**Interfaces:**
- Consumes: `capacitor.config.json`, `dist/` (từ Task 1).
- Produces: Thư mục `ios/App/` sẵn sàng build bằng `xcodebuild`, có `NSBluetoothAlwaysUsageDescription` và `NSBluetoothPeripheralUsageDescription` trong `Info.plist`.

- [ ] **Step 1: Sinh thư mục `ios/` và sync**

Run: `npx cap add ios && npx cap sync ios`
Expected: Thư mục `ios/App/App.xcworkspace` được tạo và đồng bộ plugin (`@capacitor-community/bluetooth-le`, `@capacitor/haptics`, `@capacitor/share`, `@capacitor/filesystem`).

- [ ] **Step 2: Cấu hình quyền Bluetooth trong `ios/App/App/Info.plist`**

Thêm vào `<dict>` chính của `ios/App/App/Info.plist`:
- `NSBluetoothAlwaysUsageDescription`: `GÓC POS cần quyền Bluetooth để kết nối và in hóa đơn, phiếu pha chế qua máy in nhiệt.`
- `NSBluetoothPeripheralUsageDescription`: `GÓC POS cần quyền Bluetooth để giao tiếp với máy in nhiệt.`

- [ ] **Step 3: Kiểm tra lại `npx cap sync ios`**

Run: `npx cap sync ios`
Expected: Hoàn tất không lỗi, `Info.plist` hợp lệ XML.

---

### Task 3: Tích hợp Native BLE Adapter vào `src/utils/bluetoothPrinter.js`

**Files:**
- Create: `src/utils/iosBleBridge.js` (tách adapter BLE cho gọn, dễ test độc lập)
- Modify: `src/utils/bluetoothPrinter.js`
- Test: `tests/ios_native_adapters.test.js` (register trong `tests/test_runner.js`)

**Interfaces:**
- Consumes: `@capacitor/core` (`Capacitor.isNativePlatform()`), `@capacitor-community/bluetooth-le` (`BleClient`).
- Produces: `src/utils/iosBleBridge.js` export `createCapacitorBleAdapter({ Capacitor, BleClient })` tạo đối tượng adapter tương thích `mockBluetoothAdapter` / Web Bluetooth flow (hoặc hook trực tiếp vào `bluetoothPrinter.js`: `isSupported`, `connect()`, `reconnect()`, `disconnect()`, `writeChunk(bytes)`).

- [ ] **Step 1: Viết failing test trong `tests/ios_native_adapters.test.js`**

Kiểm tra các hành vi:
- Khi `isNativePlatform()` là `true`:
  - `isBluetoothSupported()` trả về `true` ngay cả khi `navigator.bluetooth` không tồn tại.
  - `connect()` gọi `BleClient.initialize()`, `BleClient.requestDevice()` với đúng 5 `optionalServices`, `BleClient.connect(deviceId)`, `BleClient.getServices(deviceId)` và chọn characteristic có `writeWithoutResponse` hoặc `write`.
  - `writeChunk(bytes)` tự chọn `BleClient.writeWithoutResponse` hoặc `BleClient.write` tùy thuộc tính characteristic, truyền `DataView`.
  - `disconnect()` gọi `BleClient.disconnect(deviceId)`.
  - Nếu thiết bị chưa pair trước đó hoặc `BleClient.connect` lỗi khi reconnect, trả về `{ success: false, needPairing: true }` không ném unhandled rejection.

- [ ] **Step 2: Run test để xác nhận fail**

Run: `node --test tests/ios_native_adapters.test.js`
Expected: FAIL vì `src/utils/iosBleBridge.js` chưa tồn tại.

- [ ] **Step 3: Implement `src/utils/iosBleBridge.js` và nối vào `src/utils/bluetoothPrinter.js`**

- Tạo `src/utils/iosBleBridge.js` với `createCapacitorBleAdapter` và `BT_SERVICE_UUIDS` dùng chung 5 UUID chuẩn từ `bluetoothPrinter.js`.
- Trong `src/utils/bluetoothPrinter.js`:
  - Kiểm tra `Capacitor.isNativePlatform()` khi `mockBluetoothAdapter` chưa được inject.
  - Nếu đang chạy native iOS, ủy quyền `isBluetoothSupported`, `connectBluetoothPrinter`, `reconnectSavedPrinter`, `disconnectBluetoothPrinter`, `scheduleAutoRelease`, và ghi chunk ESC/POS sang Capacitor BLE adapter; giữ nguyên toàn bộ `printQueue`, `buildReceipt57mmBytes`, `buildKitchenTicketThermalBytes`, `mockBluetoothAdapter`.

- [ ] **Step 4: Run test và xác nhận pass**

Run: `node --test tests/ios_native_adapters.test.js && npm test`
Expected: PASS 100%.

---

### Task 4: Tích hợp Haptics & iOS Share Sheet cho ảnh hóa đơn

**Files:**
- Modify: `src/utils/haptics.js`
- Modify: `src/utils/onlineBillCanvasRenderer.js`
- Test: `tests/ios_native_adapters.test.js`

**Interfaces:**
- Consumes: `@capacitor/core`, `@capacitor/haptics`, `@capacitor/filesystem`, `@capacitor/share`.
- Produces:
  - `triggerHaptic(type, deps?)` hỗ trợ native iOS Haptics và fallback `navigator.vibrate`.
  - `downloadOnlineBillImage(model, deps?)` ghi PNG (base64 sạch không có prefix `data:`) vào `Directory.Cache` và gọi `Share.share` khi chạy native iOS; giữ `<a download>` trên web.

- [ ] **Step 1: Thêm failing tests vào `tests/ios_native_adapters.test.js`**

- Test `triggerHaptic('success')` và `triggerHaptic('light')` trên môi trường native mock gọi `Haptics.notification` / `Haptics.impact`.
- Test `downloadOnlineBillImage` trên môi trường native mock chuyển `Blob` thành base64 thuần (không chứa `data:image/png;base64,`), gọi `Filesystem.writeFile({ path: fileName, data, directory: Directory.Cache })` rồi `Share.share({ title, files: [uri] })`.

- [ ] **Step 2: Run test để xác nhận fail**

Run: `node --test tests/ios_native_adapters.test.js`
Expected: FAIL trên các test case mới của Haptics & Share.

- [ ] **Step 3: Implement nâng cấp trong `src/utils/haptics.js` và `src/utils/onlineBillCanvasRenderer.js`**

- Cập nhật `src/utils/haptics.js` gọi `@capacitor/haptics` khi `Capacitor.isNativePlatform()` là `true`.
- Cập nhật `downloadOnlineBillImage` trong `src/utils/onlineBillCanvasRenderer.js` gọi `Filesystem.writeFile` + `Share.share` khi `Capacitor.isNativePlatform()` là `true`, giữ nguyên return `fileName`.

- [ ] **Step 4: Đăng ký `tests/ios_native_adapters.test.js` vào `tests/test_runner.js` và chạy toàn bộ test + build**

Run: `npm test && npm run build`
Expected: Tất cả test suite PASS 100%, `npm run build` thành công.

---

### Task 5: Tạo GitHub Actions Workflow xuất `GOC-POS-unsigned.ipa`

**Files:**
- Create: `.github/workflows/ios-ipa.yml`

**Interfaces:**
- Consumes: `package.json`, `capacitor.config.json`, `ios/App/App.xcworkspace`.
- Produces: Workflow `.github/workflows/ios-ipa.yml` chạy trên `macos-latest`, xuất artifact `GOC-POS-unsigned.ipa`.

- [ ] **Step 1: Tạo `.github/workflows/ios-ipa.yml`**

Cấu hình:
- `on`: `workflow_dispatch` và `push` (`branches: ['main']`, `tags: ['v*']`).
- `runs-on: macos-latest`.
- Steps:
  1. `actions/checkout@v4`
  2. `actions/setup-node@v4` (`node-version: 20`, `cache: 'npm'`)
  3. `npm ci`
  4. `npm test`
  5. `npm run build`
  6. `npx cap sync ios`
  7. `xcodebuild -workspace ios/App/App.xcworkspace -scheme App -configuration Release -sdk iphoneos -archivePath "$RUNNER_TEMP/App.xcarchive" archive CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO`
  8. Tạo thư mục `Payload`, copy `$RUNNER_TEMP/App.xcarchive/Products/Applications/App.app` vào `Payload/`, nén `zip -qr GOC-POS-unsigned.ipa Payload`.
  9. `actions/upload-artifact@v4` (`name: GOC-POS-unsigned`, `path: GOC-POS-unsigned.ipa`).

- [ ] **Step 2: Kiểm tra cú pháp YAML và `npx cap sync ios` lần cuối**

Run: `npx cap sync ios && npm test && npm run build`
Expected: Đồng bộ sạch, mọi test pass, build không lỗi.

---

## Self-Review
1. **Spec coverage:** Đủ 100% các mục trong spec: Capacitor iOS (`Task 1`, `Task 2`), BLE native (`Task 3`), Haptics & Share Sheet (`Task 4`), dọn PWA/file dư thừa (`Task 1`), CI xuất `GOC-POS-unsigned.ipa` cho ESign (`Task 5`).
2. **Type/Signature consistency:** `createCapacitorBleAdapter`, `triggerHaptic`, `downloadOnlineBillImage` giữ nhất quán chữ ký giữa implementation và `tests/ios_native_adapters.test.js`.
3. **Review Focus coverage:** Đủ test cho `writeWithoutResponse` vs `write`, chunking `DataView`, reconnect thất bại an toàn, base64 thuần cho `Filesystem.writeFile`, và build `dist/` không còn `sw.js`.
