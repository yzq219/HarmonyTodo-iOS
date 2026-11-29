import SwiftUI
import UIKit

extension UIColor {
    /// "#RRGGBB" or "#AARRGGBB", as in the HarmonyOS resources.
    convenience init(hex: String) {
        let text = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt64(text, radix: 16) ?? 0
        let a, r, g, b: UInt64
        if text.count == 8 { a = value >> 24 & 0xFF; r = value >> 16 & 0xFF; g = value >> 8 & 0xFF; b = value & 0xFF }
        else { a = 0xFF; r = value >> 16 & 0xFF; g = value >> 8 & 0xFF; b = value & 0xFF }
        self.init(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: CGFloat(a) / 255)
    }
}

extension Color {
    init(hex: String) { self.init(uiColor: UIColor(hex: hex)) }

    init(light: String, dark: String) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

/// The palette of the HarmonyOS version, light and dark.
enum Palette {
    static let pageBackground = Color(light: "#F5F7FA", dark: "#101828")
    static let surface = Color(light: "#FFFFFF", dark: "#1D2939")
    static let dateControl = Color(light: "#E3F0FF", dark: "#263D55")
    static let dateText = Color(light: "#285681", dark: "#CDE6FF")
    static let pageOverlay = Color(light: "#73FFFFFF", dark: "#A6101828")
    static let widgetOverlay = Color(light: "#8CFFFFFF", dark: "#A6101828")
    static let photoSurface = Color(light: "#E0FFFFFF", dark: "#E61D2939")
    static let calendarSurface = Color(light: "#BFFFFFFF", dark: "#BF1D2939")
    static let textPrimary = Color(light: "#182230", dark: "#F2F4F7")
    static let textSecondary = Color(light: "#667085", dark: "#CDD5DF")
    static let textTertiary = Color(light: "#98A2B3", dark: "#98A2B3")
    static let accent = Color(light: "#285681", dark: "#CDE6FF")
    static let tint = Color(light: "#E3F0FF", dark: "#263D55")
    static let danger = Color(light: "#B42318", dark: "#FDA29B")
    static let dangerBackground = Color(light: "#FEE4E2", dark: "#551E24")
    static let warning = Color(light: "#B54708", dark: "#FEC84B")
    static let warningBackground = Color(light: "#FEF0C7", dark: "#513A12")
    static let undoOverlay = Color(light: "#70304462", dark: "#99304462")
    static let pickerPanel = Color(light: "#C7FFFFFF", dark: "#C71D2939")
    static let pickerInput = Color(light: "#E0E3F0FF", dark: "#E0263D55")
    static let noteInput = Color(light: "#BFE9EBEF", dark: "#BF283545")
    static let memoCardBackground = Color(light: "#EDF1ECE6", dark: "#ED302E2E")
    static let memoCardText = Color(light: "#332E2B", dark: "#F3EBE4")
    static let memoCardSecondary = Color(light: "#6D625C", dark: "#C8B9AE")
    static let memoCardSeal = Color(light: "#AA5147", dark: "#E9A298")
    static let ledgerIncome = Color(light: "#237B76", dark: "#7CD6C9")
    static let ledgerSheet = Color(light: "#F4F8FC", dark: "#172536")
    static let timetableBlurOverlay = Color(light: "#4FFFFFFF", dark: "#66000000")
}

/// A photo that fills its container without affecting layout.
struct PhotoBackground: View {
    let name: String
    var overlay: Color = Palette.pageOverlay

    var body: some View {
        GeometryReader { geometry in
            Image(name)
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .overlay(overlay)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
