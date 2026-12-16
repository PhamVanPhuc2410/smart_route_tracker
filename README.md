# Smart Route Tracker

Ứng dụng Flutter bản đồ, định vị và lưu vết hành trình.

## Ngôn ngữ của dự án

Giao diện và logic Flutter dùng Dart trong `lib/`. Phần Activity Android
của ứng dụng dùng Java tại
`android/app/src/main/java/com/smartroute/smart_route_tracker/MainActivity.java`.
Khi thêm mã Android native của ứng dụng, đặt mã Java trong thư mục `java/`.

Gradle vẫn là công cụ build. Các file `.gradle.kts` dùng Kotlin DSL để cấu
hình build; chúng không yêu cầu Activity phải viết bằng Kotlin. Các plugin
Flutter bên thứ ba vẫn có thể dùng Kotlin và cần cấu hình Kotlin tương ứng.

## Chạy bằng Android Studio

Môi trường đã kiểm tra: Flutter 3.50.0, Dart 3.14.0.

Máy phát triển cần cài Flutter SDK, Android SDK và plugin Flutter/Dart của
Android Studio. Android SDK cần có platform và build tools mà dự án yêu cầu;
chấp nhận license bằng `flutter doctor --android-licenses` nếu công cụ yêu cầu.

1. Clone hoặc giải nén source, mở thư mục gốc chứa `pubspec.yaml` trong Android
   Studio. Không mở riêng thư mục `android`.
2. Nếu IDE hỏi Flutter SDK, chọn thư mục Flutter trên máy của bạn một lần.
   Có thể đặt tại Settings > Languages & Frameworks > Flutter.
3. Cho phép IDE tải dependencies; nếu IDE hiển thị nút **Pub get**, bấm nút đó.
4. Mở máy ảo hoặc kết nối điện thoại, chọn cấu hình **Smart Route Tracker**
   rồi bấm **Run** hoặc **Debug**.

Cấu hình dùng `$PROJECT_DIR$/lib/main.dart`, không chứa đường dẫn Flutter hay
ID thiết bị của người viết. Flutter tạo lại cấu hình sinh tự động trên máy
người nhận khi chuẩn bị/chạy dự án. Việc nhận diện Flutter SDK của IDE vẫn
phụ thuộc thiết lập trên máy đó; source không tự cài SDK hoặc sửa thiết lập
Android Studio.

## Chạy bằng terminal

Với Flutter đã có trong PATH và thiết bị đã sẵn sàng:

```powershell
flutter pub get
flutter run
```

Dùng `flutter doctor -v` để kiểm tra môi trường, `flutter devices` để kiểm tra
thiết bị. Không cần sửa đường dẫn SDK của người viết trong source.

## Chia sẻ source

Giữ `pubspec.lock` và `.run/` trong Git. Không commit hoặc chép cache
`.dart_tool/`, `build/`, `android/.gradle/`, `.idea/` hay
`android/local.properties` từ máy khác. Các mục này đã được bỏ qua trong
`.gitignore`. Khi gửi ZIP, dùng bản tải từ GitHub để tránh mang theo cache
trong thư mục làm việc.

Nếu đã nhận một bản ZIP cũ có cache của máy khác, chạy tại thư mục gốc:

```powershell
flutter clean
flutter pub get
flutter run
```

Không sửa file sinh tự động `.dart_tool/package_config.json` bằng tay.
