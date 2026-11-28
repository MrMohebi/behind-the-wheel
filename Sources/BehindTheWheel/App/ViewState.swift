import SwiftUI

/// SwiftUI's `@State` is a macro in the macOS 27 SDK, and its plugin ships only with Xcode.
/// Building with the Command Line Tools alone, use the property wrapper through this alias.
typealias ViewState<Value> = SwiftUICore.State<Value>
