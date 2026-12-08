import SwiftUI

/// `@State` is a compiler macro in the current SDK whose plugin ships only with Xcode.
/// Referring to the underlying property wrapper through an alias keeps the project buildable
/// with the Command Line Tools alone.
typealias ViewState = SwiftUI.State
