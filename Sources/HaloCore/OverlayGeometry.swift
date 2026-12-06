import CoreGraphics

public enum OverlayGeometry {
    /// 전역 AppKit 좌표(주 모니터 좌하단 원점)의 중심 `center`, 반지름 `radius` 원이 걸치는 화면마다
    /// [화면 index: 그 화면 창 기준 로컬 좌표]. 경계에 걸친 원은 양쪽 화면 모두에 그려야 잘리지 않는다.
    public static func placements(center: CGPoint, radius: CGFloat, screens: [CGRect]) -> [Int: CGPoint] {
        let box = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        var out: [Int: CGPoint] = [:]
        for (i, frame) in screens.enumerated() where frame.intersects(box) {
            out[i] = CGPoint(x: center.x - frame.minX, y: center.y - frame.minY)
        }
        return out
    }
}
