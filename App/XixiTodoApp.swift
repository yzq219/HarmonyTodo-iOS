import SwiftUI

@main
struct XixiTodoApp: App {
    var body: some Scene {
        WindowGroup {
            ZStack {
                PhotoBackground(name: "todo_background")
                Text("汐汐Todo").font(.largeTitle.bold()).foregroundStyle(Palette.textPrimary)
            }
        }
    }
}
