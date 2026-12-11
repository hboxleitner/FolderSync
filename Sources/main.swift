import AppKit
import SwiftUI
import Foundation
import CoreServices
import ServiceManagement
import Darwin

let app = NSApplication.shared
let delegate = App(); app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
