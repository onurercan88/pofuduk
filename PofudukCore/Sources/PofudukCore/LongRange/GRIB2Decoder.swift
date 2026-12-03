import Foundation

// Minimal GRIB2 reader for the subsets Pofuduk downloads: lat/lon grid (3.0), ensemble products
// (4.1 instantaneous, 4.11 windowed), simple packing (5.0) and optional bitmap.
// Anything else throws; nothing is guessed.

public enum GRIB2Error: Error, Equatable, Sendable {
    case notGRIB
    case truncated
    case unsupported(String)
}

public struct GRIB2Grid: Equatable, Sendable {
    public var columns: Int
    public var rows: Int
    public var firstLatitude: Double
    /// 0..<360, east positive.
    public var firstLongitude: Double
    /// Signed steps in degrees (negative when scanning west or south).
    public var longitudeStep: Double
    public var latitudeStep: Double

    public func coordinate(column: Int, row: Int) -> Coordinate {
        var longitude = (firstLongitude + Double(column) * longitudeStep).truncatingRemainder(dividingBy: 360)
        if longitude > 180 { longitude -= 360 }
        if longitude <= -180 { longitude += 360 }
        return Coordinate(latitude: firstLatitude + Double(row) * latitudeStep, longitude: longitude)
    }

    /// Index of the grid point at `target`, or nil when the grid has no point there.
    public func index(of target: Coordinate) -> Int? {
        var east = (target.longitude - firstLongitude).truncatingRemainder(dividingBy: 360)
        if east < -0.01 { east += 360 }
        if longitudeStep < 0 && east > 0.01 { east -= 360 }
        let column = longitudeStep == 0 ? 0 : Int((east / longitudeStep).rounded())
        let row = latitudeStep == 0 ? 0 : Int(((target.latitude - firstLatitude) / latitudeStep).rounded())
        guard (0..<columns).contains(column), (0..<rows).contains(row) else { return nil }
        let point = coordinate(column: column, row: row)
        let longitudeError = abs((point.longitude - target.longitude).remainder(dividingBy: 360))
        guard abs(point.latitude - target.latitude) < 0.01, longitudeError < 0.01 else { return nil }
        return row * columns + column
    }
}

public struct GRIB2Field: Equatable, Sendable {
    public var discipline: Int
    public var category: Int
    public var number: Int
    public var referenceTime: Date
    /// Hours after the reference time: the valid time, or the start of the window.
    public var forecastHour: Int
    /// Set for windowed products (4.11).
    public var windowEnd: Date?
    /// GRIB code table 4.10: 1 accumulation, 2 maximum, 3 minimum.
    public var statistic: Int?
    /// GRIB code table 4.5: 1 surface, 100 isobaric (Pa), 103 height above ground (m).
    public var surfaceType: Int
    public var surfaceValue: Double
    /// Code table 4.6: 0/1 control, 2/3 perturbed.
    public var ensembleType: Int
    public var perturbationNumber: Int
    public var ensembleSize: Int
    public var grid: GRIB2Grid
    /// One entry per grid point; nil where the bitmap marks no data.
    public var values: [Double?]
}

public enum GRIB2Decoder {
    public static func decode(_ data: Data) throws -> [GRIB2Field] {
        let bytes = [UInt8](data)
        var fields: [GRIB2Field] = []
        var offset = 0
        while offset < bytes.count {
            guard bytes.count - offset >= 20, bytes[offset..<offset + 4].elementsEqual("GRIB".utf8) else {
                throw GRIB2Error.notGRIB
            }
            guard bytes[offset + 7] == 2 else { throw GRIB2Error.unsupported("edition \(bytes[offset + 7])") }
            let total = unsigned(bytes, offset + 8, 8)
            guard total >= 20, total <= bytes.count - offset else { throw GRIB2Error.truncated }
            let end = offset + total
            guard bytes[end - 4..<end].elementsEqual("7777".utf8) else { throw GRIB2Error.truncated }

            var state = MessageState(discipline: Int(bytes[offset + 6]))
            var cursor = offset + 16
            while cursor < end - 4 {
                guard cursor + 5 <= end - 4 else { throw GRIB2Error.truncated }
                let length = unsigned(bytes, cursor, 4)
                guard length >= 5, cursor + length <= end - 4 else { throw GRIB2Error.truncated }
                if let field = try state.read(Array(bytes[cursor..<cursor + length])) { fields.append(field) }
                cursor += length
            }
            offset = end
        }
        return fields
    }

    // MARK: - Sections

    private struct Product {
        var category = 0, number = 0, forecastHour = 0
        var surfaceType = 0
        var surfaceValue = 0.0
        var ensembleType = 0, perturbationNumber = 0, ensembleSize = 0
        var windowEnd: Date?
        var statistic: Int?
    }

    private struct Packing {
        var count: Int
        var reference: Double
        var binaryScale: Int
        var decimalScale: Int
        var bits: Int
    }

    private struct MessageState {
        let discipline: Int
        var referenceTime: Date?
        var grid: GRIB2Grid?
        var product: Product?
        var packing: Packing?
        var bitmap: [UInt8]?

        mutating func read(_ s: [UInt8]) throws -> GRIB2Field? {
            switch s[4] {
            case 1:
                try require(s, 19)
                referenceTime = date(s, 12)
            case 3:
                grid = try readGrid(s)
            case 4:
                product = try readProduct(s)
            case 5:
                try require(s, 21)
                let template = unsigned(s, 9, 2)
                guard template == 0 else { throw GRIB2Error.unsupported("data packing 5.\(template)") }
                let raw = UInt32(unsigned(s, 11, 4))
                packing = Packing(count: unsigned(s, 5, 4), reference: Double(Float(bitPattern: raw)),
                                  binaryScale: signed(s, 15, 2), decimalScale: signed(s, 17, 2), bits: Int(s[19]))
            case 6:
                try require(s, 6)
                switch s[5] {
                case 255: bitmap = nil
                case 0: bitmap = Array(s[6...])
                default: throw GRIB2Error.unsupported("bitmap indicator \(s[5])")
                }
            case 7:
                return try field(data: Array(s[5...]))
            default:
                break
            }
            return nil
        }

        private func readGrid(_ s: [UInt8]) throws -> GRIB2Grid {
            try require(s, 72)
            let template = unsigned(s, 12, 2)
            guard s[5] == 0, template == 0 else { throw GRIB2Error.unsupported("grid 3.\(template)") }
            let basicAngle = unsigned(s, 38, 4)
            guard basicAngle == 0 else { throw GRIB2Error.unsupported("grid basic angle") }
            let columns = unsigned(s, 30, 4), rows = unsigned(s, 34, 4)
            // 2 million points is above a global 0.25° grid; anything larger is a broken file.
            guard columns > 0, rows > 0, columns <= 10_000, rows <= 10_000, columns * rows <= 2_000_000,
                  columns * rows == unsigned(s, 6, 4) else {
                throw GRIB2Error.unsupported("grid size")
            }
            let scan = s[71]
            guard scan & 0x30 == 0 else { throw GRIB2Error.unsupported("scanning mode \(scan)") }
            let di = Double(unsigned(s, 63, 4)) / 1e6, dj = Double(unsigned(s, 67, 4)) / 1e6
            return GRIB2Grid(columns: columns, rows: rows,
                             firstLatitude: Double(signed(s, 46, 4)) / 1e6,
                             firstLongitude: Double(signed(s, 50, 4)) / 1e6,
                             longitudeStep: scan & 0x80 == 0 ? di : -di,
                             latitudeStep: scan & 0x40 != 0 ? dj : -dj)
        }

        private func readProduct(_ s: [UInt8]) throws -> Product {
            try require(s, 37)
            let template = unsigned(s, 7, 2)
            guard template == 1 || template == 11 else { throw GRIB2Error.unsupported("product 4.\(template)") }
            guard s[17] == 1 else { throw GRIB2Error.unsupported("time unit \(s[17])") }
            var product = Product()
            product.category = Int(s[9])
            product.number = Int(s[10])
            product.forecastHour = unsigned(s, 18, 4)
            product.surfaceType = Int(s[22])
            // All bits set = missing (surfaces without a value).
            // (UInt32: the Apple Watch is built for arm64_32, where `Int` is 32 bits and 0xFFFF_FFFF doesn't fit.)
            let scaled = UInt32(truncatingIfNeeded: unsigned(s, 24, 4))
            product.surfaceValue = scaled == .max ? 0 : Double(signed(s, 24, 4)) / pow(10, Double(signed(s, 23, 1)))
            product.ensembleType = Int(s[34])
            product.perturbationNumber = Int(s[35])
            product.ensembleSize = Int(s[36])
            if template == 11 {
                try require(s, 56)
                guard s[44] == 1 else { throw GRIB2Error.unsupported("multiple time ranges") }
                product.windowEnd = date(s, 37)
                product.statistic = Int(s[49])
            }
            return product
        }

        private func field(data: [UInt8]) throws -> GRIB2Field {
            guard let referenceTime, let grid, let product, let packing else { throw GRIB2Error.truncated }
            let points = grid.columns * grid.rows
            var present = [Bool](repeating: true, count: points)
            if let bitmap {
                guard bitmap.count * 8 >= points else { throw GRIB2Error.truncated }
                for i in 0..<points { present[i] = bitmap[i / 8] & (0x80 >> UInt8(i % 8)) != 0 }
            }
            guard present.filter({ $0 }).count == packing.count else { throw GRIB2Error.truncated }
            guard packing.bits <= 32, data.count * 8 >= packing.count * packing.bits else { throw GRIB2Error.truncated }

            // Y = (R + X · 2^E) / 10^D
            let binary = pow(2, Double(packing.binaryScale))
            let decimal = pow(10, Double(packing.decimalScale))
            var bit = 0
            var values = [Double?](repeating: nil, count: points)
            for i in 0..<points where present[i] {
                var x: UInt64 = 0
                for _ in 0..<packing.bits {
                    x = x << 1 | UInt64((data[bit / 8] >> UInt8(7 - bit % 8)) & 1)
                    bit += 1
                }
                values[i] = (packing.reference + Double(x) * binary) / decimal
            }
            return GRIB2Field(discipline: discipline, category: product.category, number: product.number,
                              referenceTime: referenceTime, forecastHour: product.forecastHour,
                              windowEnd: product.windowEnd, statistic: product.statistic,
                              surfaceType: product.surfaceType, surfaceValue: product.surfaceValue,
                              ensembleType: product.ensembleType, perturbationNumber: product.perturbationNumber,
                              ensembleSize: product.ensembleSize, grid: grid, values: values)
        }
    }

    // MARK: - Bytes

    private static func require(_ section: [UInt8], _ length: Int) throws {
        guard section.count >= length else { throw GRIB2Error.truncated }
    }

    private static func unsigned(_ bytes: [UInt8], _ offset: Int, _ count: Int) -> Int {
        var value: UInt64 = 0
        for i in offset..<offset + count { value = value << 8 | UInt64(bytes[i]) }
        return Int(truncatingIfNeeded: value & 0x7FFF_FFFF_FFFF_FFFF)
    }

    /// GRIB2 uses sign-and-magnitude, not two's complement.
    private static func signed(_ bytes: [UInt8], _ offset: Int, _ count: Int) -> Int {
        let raw = unsigned(bytes, offset, count)
        let sign = 1 << (count * 8 - 1)
        return raw & sign == 0 ? raw : -(raw & (sign - 1))
    }

    /// year(2) month day hour minute second, UTC.
    private static func date(_ bytes: [UInt8], _ offset: Int) -> Date? {
        Calendar.utc.date(from: DateComponents(
            year: unsigned(bytes, offset, 2), month: Int(bytes[offset + 2]), day: Int(bytes[offset + 3]),
            hour: Int(bytes[offset + 4]), minute: Int(bytes[offset + 5]), second: Int(bytes[offset + 6])))
    }
}
