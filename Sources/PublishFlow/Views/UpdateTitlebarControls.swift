import PublishKit

@MainActor
func updateReminderTitle(_ state: UpdateModel) -> String? {
    guard state.hasReminder else { return nil }
    if state.phase == .available { return "有更新" }
    if state.phase == .downloading {
        return state.progress.map { "下载中 \(Int($0 * 100))%" } ?? "下载中"
    }
    return "查看更新"
}
