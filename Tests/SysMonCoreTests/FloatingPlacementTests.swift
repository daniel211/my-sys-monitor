import CoreGraphics
import Testing
@testable import SysMonCore

struct FloatingPlacementTests {
    let visible = CGRect(x: 0, y: 50, width: 1000, height: 800)   // Dock 50 ở dưới, mép trên y = 850

    @Test func firstOpenIsTopRight() {
        let o = FloatingPlacement.defaultOrigin(size: CGSize(width: 300, height: 400), visible: visible)
        #expect(o == CGPoint(x: 688, y: 438))
    }

    @Test func growingKeepsTopEdge() {
        let top = CGPoint(x: 100, y: 800)
        for h in [200.0, 300, 500] {
            let o = FloatingPlacement.origin(topLeft: top, size: CGSize(width: 300, height: h), visible: visible)
            #expect(o == CGPoint(x: 100, y: 800 - h))
        }
    }

    @Test func growingNearBottomMovesUp() {
        let o = FloatingPlacement.origin(topLeft: CGPoint(x: 100, y: 300),
                                         size: CGSize(width: 300, height: 400), visible: visible)
        #expect(o == CGPoint(x: 100, y: 50))
    }

    /// VD: vị trí lưu ở màn hình ngoài đã rút.
    @Test func offScreenIsPulledBack() {
        let size = CGSize(width: 300, height: 400)
        #expect(FloatingPlacement.origin(topLeft: CGPoint(x: 2500, y: 2000), size: size, visible: visible)
                == CGPoint(x: 700, y: 450))
        #expect(FloatingPlacement.origin(topLeft: CGPoint(x: -900, y: 800), size: size, visible: visible).x == 0)
    }

    @Test func tallerThanScreenShowsTop() {
        let o = FloatingPlacement.origin(topLeft: CGPoint(x: 0, y: 850),
                                         size: CGSize(width: 300, height: 1200), visible: visible)
        #expect(o.y + 1200 == visible.maxY)
    }
}
