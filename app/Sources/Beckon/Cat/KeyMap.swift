import CoreGraphics

enum KeyKind { case alpha, mod, accent }

/// A key in PHYSICAL layout units (row 0 = number row ... row 4 = space row, x from the physical left).
struct MiniKey {
    let code: Int        // macOS virtual key code
    let row: Int
    let x: CGFloat       // left edge, units
    let w: CGFloat       // width, units
    let kind: KeyKind
}

/// 60 % board rotated 180° so it faces the cat (spec 2.4). All geometry is in the
/// 1060 × 1114 design space. Space-bar row on top (nearest the cat), number row at the
/// bottom, Enter on the viewer's left, Esc bottom-right.
enum KeyMap {
    static let pitch: CGFloat = 30.6
    /// Design x of the physical left edge of the board (A centre = 767).
    static let x0: CGFloat = 835.85

    // per physical row: drawn centre y, face height, label y, x shift that matches the measured centres
    static let rowY: [CGFloat] = [595, 572, 558, 543, 530]
    /// Key face bands (top, bottom). Rows butt together, so the case only shows as dots at key corners;
    /// the number row is taller because its front faces show.
    static let rowBand: [(CGFloat, CGFloat)] = [(579.5, 608), (565, 579.5), (550.5, 565), (536.5, 550.5), (523.5, 536.5)]
    static let labelY: [CGFloat] = [485, 461, 449, 437, 422]
    static let rowShift: [CGFloat] = [3, 3.4, 0, -1.7, 0]

    /// Case: trapezoid, wider at the bottom (spec: top edge 372–845, bottom 361–858, y 520–631).
    static let caseTop: (x0: CGFloat, x1: CGFloat, y: CGFloat) = (372, 845, 520)
    static let caseBottom: (x0: CGFloat, x1: CGFloat, y: CGFloat) = (361, 858, 631)

    static let keys: [MiniKey] = {
        var out: [MiniKey] = []
        func row(_ r: Int, _ items: [(Int, CGFloat, KeyKind)]) {
            var x: CGFloat = 0
            for (code, w, kind) in items { out.append(MiniKey(code: code, row: r, x: x, w: w, kind: kind)); x += w }
        }
        let a = KeyKind.alpha, m = KeyKind.mod, o = KeyKind.accent
        row(0, [(53, 1, o)] + [18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24].map { ($0, 1, a) } + [(51, 2, m)])
        row(1, [(48, 1.5, m)] + [12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30].map { ($0, 1, a) } + [(42, 1.5, m)])
        row(2, [(57, 1.75, m)] + [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39].map { ($0, 1, a) } + [(36, 2.25, o)])
        row(3, [(56, 2.25, m)] + [6, 7, 8, 9, 11, 45, 46, 43, 47, 44].map { ($0, 1, a) } + [(60, 2.75, m)])
        // space bar spans design x 500–712; three mods each side
        let left = (x0 - 712) / pitch, sp = (712 - 500) / pitch, right = (15 - left - sp)
        row(4, [(59, left / 3, m), (58, left / 3, m), (55, left / 3, m), (49, sp, a),
                (54, right / 3, m), (61, right / 3, m), (124, right / 3, m)])
        return out
    }()

    /// Codes that light up an existing key.
    static let aliases: [Int: Int] = {
        var a: [Int: Int] = [
            50: 53,                           // ` -> esc
            123: 124, 125: 124, 126: 124,     // arrows -> the arrow key
            117: 51, 115: 51, 119: 51,        // fwd delete / home / end -> backspace
            116: 42, 121: 42,                 // page up/down -> \
            62: 61,                           // right ctrl -> right opt
            76: 36,                           // keypad enter -> return
            63: 59, 179: 59,                  // fn / globe -> ctrl
        ]
        let fkeys = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        let numRow = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24]
        for (f, n) in zip(fkeys, numRow) { a[f] = n }
        return a
    }()

    static let byCode: [Int: MiniKey] = Dictionary(keys.map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })

    static func key(for code: Int) -> MiniKey? { byCode[code] ?? aliases[code].flatMap { byCode[$0] } }

    /// Measured centres that override the layout (spec JSON keyboard.keys).
    private static let measuredX: [Int: CGFloat] = [56: 798, 49: 604]

    /// Key centre: where the paw lands, the tint sits and the label is centred.
    static func center(of k: MiniKey) -> CGPoint {
        let x = measuredX[k.code] ?? (x0 - (k.x + k.w / 2) * pitch + rowShift[k.row])
        return CGPoint(x: x, y: rowY[k.row])
    }

    /// Key face rect (drawn).
    static func rect(of k: MiniKey) -> CGRect {
        let w = k.w * pitch, band = rowBand[k.row]
        let cx = k.code == 49 ? 606 : center(of: k).x
        return CGRect(x: cx - w / 2 - 0.2, y: band.0 - 0.2, width: w + 0.4, height: band.1 - band.0 + 0.4)
    }

    static func labelAnchor(of k: MiniKey) -> CGPoint { CGPoint(x: center(of: k).x, y: labelY[k.row]) }

    /// Touch-typing hand for each key. The board is mirrored, so these keys sit on the
    /// viewer's right and are pressed by the viewer-right paw.
    static let leftHand: Set<Int> = [
        50, 18, 19, 20, 21, 23,
        48, 12, 13, 14, 15, 17,
        57, 0, 1, 2, 3, 5,
        56, 6, 7, 8, 9, 11,
        63, 59, 58, 55, 179,
        53, 122, 120, 99, 118, 96, 97,
    ]
    static let modifierCodes: Set<Int> = [56, 60, 59, 62, 58, 61, 55, 54, 63, 179]

    /// Label shown in the floating keycap (US layout names; never stored).
    static let labels: [Int: String] = {
        var d: [Int: String] = [
            0:"A",11:"B",8:"C",2:"D",14:"E",3:"F",5:"G",4:"H",34:"I",38:"J",40:"K",37:"L",46:"M",45:"N",31:"O",35:"P",
            12:"Q",15:"R",1:"S",17:"T",32:"U",9:"V",13:"W",7:"X",16:"Y",6:"Z",
            18:"1",19:"2",20:"3",21:"4",23:"5",22:"6",26:"7",28:"8",25:"9",29:"0",
            50:"`",27:"-",24:"=",33:"[",30:"]",42:"\\",41:";",39:"'",43:",",47:".",44:"/",
            51:"⌫",117:"⌦",36:"↩",76:"↩",48:"⇥",57:"⇪",56:"⇧",60:"⇧",59:"⌃",62:"⌃",58:"⌥",61:"⌥",55:"⌘",54:"⌘",
            63:"fn",179:"🌐",49:"space",53:"esc",123:"←",124:"→",125:"↓",126:"↑",
            115:"home",119:"end",116:"pg↑",121:"pg↓",
        ]
        for (i, c) in [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].enumerated() { d[c] = "F\(i + 1)" }
        return d
    }()
}
