import CosmosAstronomy
import CosmosRendering
import CoreGraphics
import simd

/// Chooses the parts of the sky survey that a picture needs.
enum SkySurvey {
    /// Built in, and what the data centre has.
    static let builtInOrders = 1...3, finestOrder = 9
    /// Pixels on a point of the screen, on every Mac COSMOS is made for.
    private static let pixelsPerPoint = 2.0

    /// The order whose pixels are about as large as those on screen.
    static func order(for camera: SkyCamera, size: CGSize, finest: Int) -> Int {
        let pixel = 1 / (camera.focalLength(in: size) * pixelsPerPoint)
        let order = (SkyTile.pixelAngle(order: 0) / pixel / 1.3).logarithm2.rounded(.up)
        return min(finest, max(builtInOrders.lowerBound, Int(order)))
    }

    /// Tiles of one order that reach into the picture, those nearest its middle first. `isShown` leaves out what is below the ground.
    static func tiles(order: Int, view: SkyView, camera: SkyCamera, size: CGSize, hidesBelowHorizon: Bool) -> [SkyTile] {
        let middle = view.fromICRS.transpose * camera.direction, corner = camera.cornerAngle(in: size) + 0.02
        let frame = CGRect(origin: .zero, size: size).insetBy(dx: -4, dy: -4)
        func isNear(_ tile: SkyTile) -> Bool {
            let centre = tile.centre, corners = [(0.0, 0.0), (1, 0), (0, 1), (1, 1)].map { simd_dot(tile.direction(u: $0.0, v: $0.1), centre) }
            let radius = acos(min(1, corners.min()!)) * 1.02
            return acos(min(1, max(-1, simd_dot(centre, middle)))) < corner + radius
        }
        /// Whether its outline on screen touches the picture. Everything around the picture's corners would be twice as many tiles.
        func isInPicture(_ tile: SkyTile) -> Bool {
            var box = CGRect.null, highest = -90.0
            for v in [0, 0.5, 1] {
                for u in [0, 0.5, 1] {
                    let direction = view.fromICRS * tile.direction(u: u, v: v)
                    if hidesBelowHorizon { highest = max(highest, asin(min(1, max(-1, direction.z))) * 180 / .pi) }
                    guard let point = camera.project(view.refracted(direction), in: size) else { return true }
                    box = box.union(CGRect(origin: point, size: .zero))
                }
            }
            if hidesBelowHorizon, highest < -2 { return false }
            // Edges bend outwards between the nine points.
            return box.insetBy(dx: -box.width * 0.06, dy: -box.height * 0.06).intersects(frame)
        }
        var tiles = SkyTile.whole.filter(isNear)
        for _ in 0..<order { tiles = tiles.flatMap(\.parts).filter(isNear) }
        return tiles.filter(isInPicture).map { ($0, simd_dot($0.centre, middle)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// From 0 in very wide views, where the Milky Way made of catalogue stars looks clearer, to 1.
    static func strength(fieldOfView: Double) -> Double {
        let t = min(1, max(0, (90 / fieldOfView).logarithm2 / (90 / 40.0).logarithm2))
        return t * t * (3 - 2 * t)
    }

    static let credit = "Real sky: Digitized Sky Survey, STScI/NASA, coloured by CDS. Photographed 1975–1999"
}

private extension Double { var logarithm2: Double { CoreGraphics.log2(self) } }
