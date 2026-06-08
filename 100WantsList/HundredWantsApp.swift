import SwiftUI

@main
struct HundredWantsApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView(store: WishStore())
        }
    }
}
