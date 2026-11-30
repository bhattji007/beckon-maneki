import AppKit

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

/// Scene colours that never change with the coat (spec 2.4, 6, 15.5).
enum CatPalette {
    static let kbCase = NSColor(hex: 0x1E1D1E)
    static let keyAlpha = NSColor(hex: 0xFBFCF3)
    static let keyMod = NSColor(hex: 0xDEDBC7)
    static let keyAccent = NSColor(hex: 0xEAA75A)
    static let labelFill = NSColor(hex: 0xFFFDF0)
    static let labelInk = NSColor(hex: 0x1A1A1A)
    static let mouseFill = NSColor(hex: 0xFBFCF3)
    static let mouseInk = NSColor(hex: 0x161516)
    static let pupil = NSColor(hex: 0x000000)
    static let zColor = NSColor(hex: 0x6E6A80)
}

/// One marking layer, drawn clipped to the part it belongs to.
enum Marking {
    case foreheadMarks(NSColor)          // three tilted ovals between the eyes
    case flankStripes(NSColor)           // curved strokes on both flanks
    case headPatchLeft(NSColor)          // patch over the viewer-left half of the face
    case headPatchRight(NSColor)         // patch over the viewer-right side / above the right eye
    case flankPatch(NSColor)             // patch on the viewer-right flank
}

/// Every colour the cat uses. The rig never reads anything else, so swapping a coat
/// is just swapping this record (spec 8).
struct Coat {
    let id: String
    let name: String
    let body: NSColor
    let crease: NSColor        // leg crease lines (a darker, or on black coats lighter, tone)
    let paws: NSColor          // front paws + hind feet
    let footShadow: NSColor    // crescent along the bottom of paws and feet
    let earInner: NSColor?     // nil = not visible on this coat
    let iris: NSColor          // also the key-tint accent
    let whiskers: NSColor
    let tail: NSColor
    let markings: [Marking]
    /// Viewer-left iris (and its closed-eye arc) when it sits on a patch that hides the normal iris.
    var leftIris: NSColor? = nil

    static let all: [Coat] = [
        Coat(id: "tuxedo", name: "Tuxedo",
             body: NSColor(hex: 0x141414), crease: NSColor(hex: 0x7A7A78), paws: NSColor(hex: 0xF4F4EC),
             footShadow: NSColor(hex: 0x2E2E2C), earInner: nil, iris: NSColor(hex: 0xDCB43C),
             whiskers: NSColor(hex: 0xC8C8C4), tail: NSColor(hex: 0x141414), markings: []),
        Coat(id: "orangeTabby", name: "Orange tabby",
             body: NSColor(hex: 0xDC8C3C), crease: NSColor(hex: 0x8A4A16), paws: NSColor(hex: 0xFBE6D2),
             footShadow: NSColor(hex: 0x8A4A16), earInner: nil, iris: NSColor(hex: 0x548C34),
             whiskers: NSColor(hex: 0xFFF2E0), tail: NSColor(hex: 0xDC8C3C),
             markings: [.foreheadMarks(NSColor(hex: 0xB0601E)), .flankStripes(NSColor(hex: 0xA8581C))]),
        Coat(id: "brownTabby", name: "Brown tabby",
             body: NSColor(hex: 0x947C64), crease: NSColor(hex: 0x443424), paws: NSColor(hex: 0x947C64),
             footShadow: NSColor(hex: 0x443424), earInner: NSColor(hex: 0xCC9C94), iris: NSColor(hex: 0x86B83A),
             whiskers: NSColor(hex: 0xF2ECE4), tail: NSColor(hex: 0x947C64),
             markings: [.foreheadMarks(NSColor(hex: 0x443424)), .flankStripes(NSColor(hex: 0x443424))]),
        Coat(id: "calico", name: "Calico",
             body: NSColor(hex: 0xF4F4EC), crease: NSColor(hex: 0xB8B4A8), paws: NSColor(hex: 0xF4F4EC),
             footShadow: NSColor(hex: 0xA8A498), earInner: NSColor(hex: 0xECACA4), iris: NSColor(hex: 0xBC942C),
             whiskers: NSColor(hex: 0x9C9C98), tail: NSColor(hex: 0x1C1C1C),
             markings: [.headPatchLeft(NSColor(hex: 0xDC8C3C)), .headPatchRight(NSColor(hex: 0x1C1C1C)),
                        .flankPatch(NSColor(hex: 0xDC8C3C))],
             leftIris: NSColor(hex: 0x8A7A1E)),
        Coat(id: "siamese", name: "Siamese",
             body: NSColor(hex: 0xEFE2C8), crease: NSColor(hex: 0xB49C78), paws: NSColor(hex: 0x5A3E2E),
             footShadow: NSColor(hex: 0x3A2618), earInner: NSColor(hex: 0x5A3E2E), iris: NSColor(hex: 0x6AA6DC),
             whiskers: NSColor(hex: 0x8A7460), tail: NSColor(hex: 0x5A3E2E), markings: []),
        Coat(id: "black", name: "Black",
             body: NSColor(hex: 0x1A1A1A), crease: NSColor(hex: 0x6E6E6C), paws: NSColor(hex: 0x1A1A1A),
             footShadow: NSColor(hex: 0x050505), earInner: nil, iris: NSColor(hex: 0xD8B032),
             whiskers: NSColor(hex: 0xBDBDB8), tail: NSColor(hex: 0x1A1A1A), markings: []),
        Coat(id: "white", name: "White",
             body: NSColor(hex: 0xF7F6EF), crease: NSColor(hex: 0xBDBAB0), paws: NSColor(hex: 0xF7F6EF),
             footShadow: NSColor(hex: 0xB4B0A6), earInner: NSColor(hex: 0xEDB0B0), iris: NSColor(hex: 0x6EA8D8),
             whiskers: NSColor(hex: 0xA8A8A4), tail: NSColor(hex: 0xF7F6EF), markings: []),
        Coat(id: "blueGray", name: "Blue-gray",
             body: NSColor(hex: 0x7C8C9C), crease: NSColor(hex: 0x46525E), paws: NSColor(hex: 0x7C8C9C),
             footShadow: NSColor(hex: 0x46525E), earInner: NSColor(hex: 0xC09AA4), iris: NSColor(hex: 0xD49C38),
             whiskers: NSColor(hex: 0xDDE2E8), tail: NSColor(hex: 0x7C8C9C), markings: []),
        Coat(id: "grayWhite", name: "Gray & white",
             body: NSColor(hex: 0x6C747C), crease: NSColor(hex: 0x3C4248), paws: NSColor(hex: 0xF4F4EC),
             footShadow: NSColor(hex: 0x3C4248), earInner: NSColor(hex: 0xB88A96), iris: NSColor(hex: 0xD49C38),
             whiskers: NSColor(hex: 0xD8DCE0), tail: NSColor(hex: 0x6C747C), markings: []),
        Coat(id: "orangeWhite", name: "Orange & white",
             body: NSColor(hex: 0xDC8C3C), crease: NSColor(hex: 0x8A4A16), paws: NSColor(hex: 0xFCF4E4),
             footShadow: NSColor(hex: 0x8A4A16), earInner: NSColor(hex: 0xE4A494), iris: NSColor(hex: 0x549C34),
             whiskers: NSColor(hex: 0xFFF2E0), tail: NSColor(hex: 0xDC8C3C), markings: []),
        Coat(id: "tortoiseshell", name: "Tortoiseshell",
             body: NSColor(hex: 0x1C1C1C), crease: NSColor(hex: 0x6E6A68), paws: NSColor(hex: 0x1C1C1C),
             footShadow: NSColor(hex: 0x050505), earInner: NSColor(hex: 0xAC7C74), iris: NSColor(hex: 0xD8A830),
             whiskers: NSColor(hex: 0xE8E8E4), tail: NSColor(hex: 0x1C1C1C),
             markings: [.headPatchLeft(NSColor(hex: 0xBC542C)), .headPatchRight(NSColor(hex: 0x7C4424)),
                        .flankPatch(NSColor(hex: 0xBC542C))]),
        Coat(id: "cream", name: "Cream",
             body: NSColor(hex: 0xECDCAC), crease: NSColor(hex: 0xB89C68), paws: NSColor(hex: 0xFCECDC),
             footShadow: NSColor(hex: 0xB89C68), earInner: NSColor(hex: 0xE49C94), iris: NSColor(hex: 0xB4642C),
             whiskers: NSColor(hex: 0xFFF8EC), tail: NSColor(hex: 0xECDCAC),
             markings: [.foreheadMarks(NSColor(hex: 0xD4B47C)), .flankStripes(NSColor(hex: 0xD4B47C))]),
        Coat(id: "silver", name: "Silver",
             body: NSColor(hex: 0xD4D4DC), crease: NSColor(hex: 0x9494A0), paws: NSColor(hex: 0xF4F4F4),
             footShadow: NSColor(hex: 0x9494A0), earInner: NSColor(hex: 0xDCA4AC), iris: NSColor(hex: 0x4CAC5C),
             whiskers: NSColor(hex: 0x8C8C96), tail: NSColor(hex: 0xD4D4DC), markings: []),
    ]

    static func byId(_ id: String) -> Coat { all.first { $0.id == id } ?? all[0] }
}
