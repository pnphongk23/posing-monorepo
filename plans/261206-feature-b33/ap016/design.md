# AP-016 Saved hiện catalogue sau khi back từ detail

## Nguyên nhân (đọc code; chưa đo trên main)
`APSavedList.swift`: `.onDisappear { scheduleFilterRestore() }` → `APSavedFilterRestore.schedule` (grace 0.35 s). Push `NavigationLink` từ dòng Saved làm list `onDisappear`; timer chạy sau 0.35 s dù detail còn mở, chỉ `onAppear` (pop) mới cancel. Detail xem >0.35 s → `model.filter = entryFilter` (community) → `scheduleSearch` → load catalogue. `.task` có `didPrepare` nên khi back không ai chọn lại `.saved`. Test cũ (40168c93) mô phỏng cancel trước grace nên không bắt được.
Bằng chứng tĩnh: `git diff main..HEAD -- APSavedList.swift` chỉ thêm seam test, phần onDisappear/schedule/grace không đổi → lỗi có từ trước AP-014.

## Phương án sửa (deployment target iOS 15; điều hướng qua AIPoseNavigation.swift:88 = NavigationStack iOS16+/NavigationView iOS15; toàn app dùng NavigationLink(destination:), không có navigationDestination)
A. `NavigationLink(tag:selection:)` trên dòng Saved với `@State openedPoseID: String?`. `onDisappear` gọi `surfaceDisappeared(coveredByDetail: openedPoseID != nil)`; bị che thì không schedule. API dùng được iOS 15, deprecated từ 16 nhưng vẫn chạy trong NavigationStack; chỉ đổi 1 file (APSavedList.swift), 1 dòng-view.
B. Detail tự báo "đang mở" qua onAppear/onDisappear của `PoseDetailScreen` (cờ dùng chung). Không phụ thuộc API deprecated, nhưng sửa PoseDetailScreen dùng chung nhiều nơi và phụ thuộc thứ tự onDisappear(list)/onAppear(detail).
`navigationDestination`/path: loại (iOS 16+).
Chọn A: ít chạm nhất, đúng API đang chạy ở target hiện tại.
